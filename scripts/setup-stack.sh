#!/usr/bin/env bash
# Thiết lập một stack Plexo: tạo file cấu hình (không commit) và tài khoản Postgres / Redis.
# Chạy lại bao nhiêu lần cũng được: thứ gì đã có thì giữ nguyên, chưa có thì tạo.
#
#   bash scripts/setup-stack.sh dev|prod                  # server: bản clone /srv/plexo/<env>
#   bash scripts/setup-stack.sh local <config.json>...    # máy dev: config.json của từng repo BE
#
# File mẫu *.example là nguồn sự thật: config chỉ được tạo từ file mẫu, không thêm / bớt gì.
# 1. Cấu hình: infrastructure/.env, service/.env, ui/.env và config.json của từng service
#    (từ config.json.<env>.example; local: từ <config.json>.example). Mọi giá trị "change-me…"
#    được điền từ file lưu scripts/.secrets/<env>.env (không commit), chưa có thì sinh ngẫu nhiên.
#    File lưu đồng bộ với file mẫu: lấy giá trị từ config đang có, bỏ giá trị không còn trong file mẫu
#    → muốn cập nhật config theo file mẫu mới: xóa config.json rồi chạy lại, mật khẩu cũ giữ nguyên.
#    Khóa trong file lưu: database.password → postgres.<username>, redis.password → redis.<username>
#    (service cùng username dùng chung), còn lại → <service>.<đường dẫn JSON>.
# 2. Tài khoản (bật postgres + redis của stack nếu chưa chạy), lấy từ config.json:
#    - khối "database": user + database Postgres (owner là user đó);
#    - khối "redis":    ACL user trong infrastructure/redis/users.acl (thêm user → restart redis).
#    Tài khoản đã có không bị đổi mật khẩu, không bao giờ bị xóa; cuối cùng thử đăng nhập bằng mật khẩu trong config.
#
# Chi tiết: docs/deployment.md — mục "Server: một bản clone repo Plexo cho mỗi môi trường".
set -euo pipefail

ENV=${1:-}
[ $# -gt 0 ] && shift
case "$ENV" in
  dev|prod) ;;
  local) [ $# -gt 0 ] || { echo "local: truyền đường dẫn config.json của từng repo BE" >&2; exit 1; } ;;
  *) echo "Cách dùng: bash scripts/setup-stack.sh dev|prod  |  bash scripts/setup-stack.sh local <config.json>..." >&2; exit 1 ;;
esac

# Đường dẫn config local tính theo thư mục đang đứng, trước khi chuyển về gốc bản clone
CONFIGS=()
for c in "$@"; do CONFIGS+=("$(cd "$(dirname "$c")" && pwd)/$(basename "$c")"); done
cd "$(dirname "$0")/.."

command -v python3 >/dev/null || { echo "Cần cài python3" >&2; exit 1; }
command -v docker >/dev/null || { echo "Cần cài docker" >&2; exit 1; }

# ── 1. Cấu hình ─────────────────────────────────────────────────────────────
# In ra stdout danh sách tài khoản ("pg <user> <db> <pw>", "rd <user> <pw>") và secret mới sinh ("new <khóa> <giá trị>").

STEP1=$(python3 - "$ENV" "${CONFIGS[@]}" <<'PY'
import json, os, secrets, sys
from pathlib import Path

env, configs = sys.argv[1], [Path(c) for c in sys.argv[2:]]
STACKS = {
    "prod":  dict(web="plexo.thanhldt.site",     api="api-plexo.thanhldt.site",     cookie="plexo_session",     pg=5432, rd=6379, tag="latest"),
    "dev":   dict(web="plexo-dev.thanhldt.site", api="api-plexo-dev.thanhldt.site", cookie="plexo_dev_session", pg=5433, rd=6380, tag="develop-latest"),
    "local": dict(pg=5432, rd=6379),
}
st, stack = STACKS[env], f"plexo-{env}"
PLACEHOLDER = "change-me"
STORE = Path(f"scripts/.secrets/{env}.env")

def log(msg): print(msg, file=sys.stderr)
def fail(msg): log(msg); sys.exit(1)

def write_private(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f: f.write(text)
    os.chmod(path, 0o600)

def read_env(path):
    out = {}
    for line in path.read_text().splitlines():
        if "=" in line and not line.lstrip().startswith("#"):
            k, v = line.split("=", 1); out[k.strip()] = v
    return out

old = read_env(STORE) if STORE.exists() else {}
store, used, imported, generated = {}, set(), {}, []

def take(key, value, source):
    # Giá trị lấy từ file đang có: thắng file lưu; hai file khác giá trị cho cùng khóa → lỗi
    used.add(key)
    if key in imported and imported[key][0] != value:
        fail(f"{key} khác nhau giữa {imported[key][1]} và {source} — sửa cho khớp rồi chạy lại")
    imported[key] = (value, source); store[key] = value

def value_for(key, nbytes, ask=None):
    used.add(key)
    if key not in store:
        if key in old: store[key] = old[key]
        else:
            store[key] = ask() if ask else secrets.token_hex(nbytes)
            if store[key] and not ask: generated.append(key)
    return store[key]

# ── .env ──
def render_env(example, out, values):
    lines = []
    for line in Path(example).read_text().splitlines():
        k = line.split("=", 1)[0]
        lines.append(f"{k}={values[k]}" if "=" in line and not line.startswith("#") and k in values else line)
    write_private(Path(out), "\n".join(lines) + "\n"); log(f"+ {out}")

INFRA_SECRETS = ["POSTGRES_PASSWORD"] + (["CLOUDFLARE_TUNNEL_TOKEN"] if env != "local" else [])
infra = Path("infrastructure/.env")
if infra.exists():
    cur = read_env(infra)
    for k in INFRA_SECRETS:
        if cur.get(k) and cur[k] != "?": take(f"infrastructure.{k}", cur[k], infra)

def ask_tunnel():
    try:
        with open("/dev/tty", "r+") as tty:
            import getpass
            return getpass.getpass(f"Cloudflare tunnel token của {stack} (để trống nếu chưa có): ", stream=tty).strip()
    except OSError:
        return ""

pg_pw = value_for("infrastructure.POSTGRES_PASSWORD", 24)
tunnel = ""
if env != "local":
    # Chỉ hỏi token khi tạo mới .env; .env đã có mà token trống thì nhắc ở cuối
    tunnel = value_for("infrastructure.CLOUDFLARE_TUNNEL_TOKEN", 0, ask_tunnel if not infra.exists() else lambda: "")
    if not tunnel: used.discard("infrastructure.CLOUDFLARE_TUNNEL_TOKEN"); store.pop("infrastructure.CLOUDFLARE_TUNNEL_TOKEN", None)
if not infra.exists():
    render_env("infrastructure/.env.example", infra, dict(STACK_NAME=stack, POSTGRES_PORT=st["pg"], REDIS_PORT=st["rd"],
               POSTGRES_PASSWORD=pg_pw, CLOUDFLARE_TUNNEL_TOKEN=tunnel))
if env != "local":
    if read_env(infra).get("CLOUDFLARE_TUNNEL_TOKEN", "") in ("", "?"): print("notunnel")
    if not Path("service/.env").exists():
        render_env("service/.env.example", "service/.env", dict(STACK_NAME=stack, IMAGE_TAG=st["tag"], API_DOMAIN=st["api"]))
    if not Path("ui/.env").exists():
        render_env("ui/.env.example", "ui/.env", dict(STACK_NAME=stack, IMAGE_TAG=st["tag"], WEB_DOMAIN=st["web"], SESSION_COOKIE_NAME=st["cookie"]))
    configs = sorted(p.parent / "config.json" for p in Path("service").glob(f"*/config/config.json.{env}.example"))

# ── config.json ──
def placeholders(node, path=()):
    if isinstance(node, dict):
        for k, v in node.items(): yield from placeholders(v, path + (k,))
    elif isinstance(node, list):
        for i, v in enumerate(node): yield from placeholders(v, path + (i,))
    elif isinstance(node, str) and node.startswith(PLACEHOLDER):
        yield path

def keys(node, prefix=""):
    # Đường dẫn các khóa của object lồng nhau (bỏ qua phần tử mảng) — so cấu trúc config với file mẫu
    if isinstance(node, dict):
        for k, v in node.items():
            yield prefix + k
            yield from keys(v, prefix + k + ".")

def get(node, path):
    for p in path:
        try: node = node[p]
        except (KeyError, IndexError, TypeError): return None
    return node

def set_(node, path, value):
    for p in path[:-1]: node = node[p]
    node[path[-1]] = value

def key_of(svc, tpl, path):
    # Mật khẩu tài khoản gắn theo username (dùng chung giữa các service), còn lại theo service + đường dẫn
    if path == ("database", "password"): return f"postgres.{get(tpl, ('database', 'username'))}"
    if path == ("redis", "password"): return f"redis.{get(tpl, ('redis', 'username'))}"
    return f"{svc}." + ".".join(map(str, path))

items = []
for c in configs:
    ex = Path(f"{c}.{env}.example" if env != "local" else f"{c}.example")
    if not ex.exists():
        fail(f"Không có file mẫu {ex}")
    tpl = json.loads(ex.read_text())
    svc = c.parent.parent.name
    items.append((c, ex, tpl, svc))
    if c.exists():
        cur = json.loads(c.read_text())
        if diff := sorted(set(keys(tpl)) ^ set(keys(cur))):
            log(f"! {c} khác cấu trúc file mẫu ({', '.join(diff[:5])}{'…' if len(diff) > 5 else ''}) — xóa file rồi chạy lại để tạo theo file mẫu")
        for path in placeholders(tpl):
            v = get(cur, path)
            if isinstance(v, str) and v and not v.startswith(PLACEHOLDER): take(key_of(svc, tpl, path), v, c)

for c, ex, tpl, svc in items:
    for path in placeholders(tpl):
        v = value_for(key_of(svc, tpl, path), 8 if path[0] == "seed" else 24)
        if not c.exists(): set_(tpl, path, v)
    if not c.exists():
        write_private(c, json.dumps(tpl, indent=4, ensure_ascii=False) + "\n"); log(f"+ {c}")
    cfg = json.loads(c.read_text())
    if PLACEHOLDER in json.dumps(cfg): fail(f"{c} còn giá trị {PLACEHOLDER} — điền giá trị thật hoặc xóa file rồi chạy lại")
    db, rd = cfg.get("database") or {}, cfg.get("redis") or {}
    if db.get("username"): print("pg", db["username"], db["name"], db["password"], sep="\t")
    if rd.get("username"): print("rd", rd["username"], rd["password"], sep="\t")

# ── file lưu: chỉ giữ khóa còn trong file mẫu ──
for k in sorted(set(old) - used): log(f"- {STORE}: bỏ {k} (không còn trong file mẫu)")
for k in sorted(set(store) - set(old)): log(f"+ {STORE}: {k}")
write_private(STORE, f"# Do scripts/setup-stack.sh quản lý — secret của stack {stack}. KHÔNG commit; sao lưu cùng dữ liệu stack.\n"
              + "".join(f"{k}={store[k]}\n" for k in sorted(store) if k in used))
STORE.parent.chmod(0o700)
for k in generated:
    if not k.startswith(("postgres.", "redis.", "infrastructure.")): print("new", k, store[k], sep="\t")
PY
)

# ── 2. Tài khoản Postgres / Redis ───────────────────────────────────────────

set -a; . infrastructure/.env; set +a
PG_CONTAINER=$STACK_NAME-postgres
RD_CONTAINER=$STACK_NAME-redis

# Gom tài khoản từ mọi config (bước 1 đã bảo đảm cùng username thì cùng mật khẩu)
declare -A PG_PW PG_DB RD_PW
NEW=() TUNNEL_EMPTY=""
while IFS=$'\t' read -r kind a b c; do
  case "$kind" in
    pg) PG_PW[$a]=$c; PG_DB[$b]=$a ;;
    rd) RD_PW[$a]=$b ;;
    new) NEW+=("$a: $b") ;;
    notunnel) TUNNEL_EMPTY=1 ;;
  esac
done <<< "$STEP1"

# Redis: thêm ACL user còn thiếu (file do script quản lý, không commit)
ACL=infrastructure/redis/users.acl
ACL_CHANGED=""
[ -d "$ACL" ] && rmdir "$ACL" 2>/dev/null # thư mục rỗng do docker tạo khi file chưa có
if [ ! -e "$ACL" ]; then
  printf '# Do scripts/setup-stack.sh tạo — mỗi dòng một ACL user lấy từ khối "redis" của config.json\nuser default off\n' > "$ACL"
  chmod 644 "$ACL"
  ACL_CHANGED=1
fi
for u in "${!RD_PW[@]}"; do
  grep -q "^user $u " "$ACL" && continue
  echo "user $u on >${RD_PW[$u]} ~* &* +@all -@dangerous" >> "$ACL"
  echo "+ Redis ACL user $u"
  ACL_CHANGED=1
done

(cd infrastructure && docker compose up -d postgres redis >/dev/null 2>&1) || { echo "Không bật được postgres / redis của $STACK_NAME" >&2; exit 1; }
if [ -n "$ACL_CHANGED" ]; then (cd infrastructure && docker compose restart redis >/dev/null 2>&1); fi

# Chờ Postgres nhận kết nối TCP (lúc khởi tạo lần đầu server tạm chỉ nghe socket)
for _ in $(seq 60); do
  docker exec "$PG_CONTAINER" pg_isready -q -h 127.0.0.1 -U "$POSTGRES_USER" 2>/dev/null && break
  sleep 1
done
docker exec "$PG_CONTAINER" pg_isready -q -h 127.0.0.1 -U "$POSTGRES_USER" || { echo "Postgres của $STACK_NAME chưa sẵn sàng" >&2; exit 1; }

# Postgres: tạo user / database còn thiếu
for d in "${!PG_DB[@]}"; do
  u=${PG_DB[$d]}
  docker exec -i "$PG_CONTAINER" psql -U "$POSTGRES_USER" -d postgres -qAt -v ON_ERROR_STOP=1 \
    -v u="$u" -v pw="${PG_PW[$u]}" -v db="$d" <<'SQL'
SELECT NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'u') AS need_role \gset
\if :need_role
  CREATE ROLE :"u" LOGIN PASSWORD :'pw';
  \echo + Postgres user :u
\endif
SELECT NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = :'db') AS need_db \gset
\if :need_db
  CREATE DATABASE :"db" OWNER :"u";
  REVOKE ALL ON DATABASE :"db" FROM PUBLIC;
  \echo + Postgres database :db (owner :u)
\endif
SQL
done

# Kiểm tra đăng nhập bằng đúng mật khẩu trong config. Đi qua IP mạng của container như service thật:
# image Postgres tin (trust) kết nối 127.0.0.1 nên thử qua localhost không kiểm tra mật khẩu.
FAIL=""
PG_IP=$(docker exec "$PG_CONTAINER" sh -c 'hostname -i' | awk '{print $1}')
docker exec -e PGPASSWORD="$POSTGRES_PASSWORD" "$PG_CONTAINER" psql -h "$PG_IP" -U "$POSTGRES_USER" -d postgres -qAtc 'SELECT 1' >/dev/null 2>&1 \
  || { echo "! Postgres: không đăng nhập được superuser $POSTGRES_USER bằng POSTGRES_PASSWORD trong infrastructure/.env" >&2; FAIL=1; }
for d in "${!PG_DB[@]}"; do
  u=${PG_DB[$d]}
  docker exec -e PGPASSWORD="${PG_PW[$u]}" "$PG_CONTAINER" psql -h "$PG_IP" -U "$u" -d "$d" -qAtc 'SELECT 1' >/dev/null 2>&1 \
    || { echo "! Postgres: không đăng nhập được $u / $d bằng mật khẩu trong config" >&2; FAIL=1; }
done
# Redis vừa restart: chờ server trả lời (user default đã tắt nên câu trả lời là NOAUTH)
for _ in $(seq 30); do
  docker exec "$RD_CONTAINER" redis-cli ping 2>&1 | grep -q -E "NOAUTH|PONG" && break
  sleep 1
done
for u in "${!RD_PW[@]}"; do
  [ "$(docker exec "$RD_CONTAINER" redis-cli --no-auth-warning --user "$u" --pass "${RD_PW[$u]}" ping 2>/dev/null)" = PONG ] \
    || { echo "! Redis: không đăng nhập được $u bằng mật khẩu trong config" >&2; FAIL=1; }
done
[ -n "$FAIL" ] && { echo "Tài khoản đã có nhưng mật khẩu khác config / .env — sửa file cho khớp (xem scripts/.secrets/$ENV.env hoặc bản sao lưu) hoặc đổi mật khẩu tài khoản" >&2; exit 1; }

echo
echo "Stack $STACK_NAME sẵn sàng: ${#PG_DB[@]} database Postgres, ${#RD_PW[@]} ACL user Redis. Secret lưu ở scripts/.secrets/$ENV.env."
for n in "${NEW[@]}"; do echo "  Secret mới — $n"; done
[ -n "$TUNNEL_EMPTY" ] && echo "  Chưa có tunnel token: điền CLOUDFLARE_TUNNEL_TOKEN trong infrastructure/.env rồi chạy lại script."
if [ "$ENV" = local ]; then
  echo "Tiếp theo: chạy từng service (go run ./cmd/server, pnpm dev)."
else
  echo "Tiếp theo: cd infrastructure && docker compose --profile server up -d, rồi service/ và ui/ (docker compose up -d)."
fi
exit 0
