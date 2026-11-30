#!/usr/bin/env bash
# Tạo file cấu hình (không commit) cho một stack Plexo trên server từ các file *.example:
# sinh mật khẩu ngẫu nhiên, điền đồng bộ vào infrastructure/, service/ (BE) và ui/ (FE). Chỉ chạy một lần cho mỗi bản clone.
#
#   bash scripts/setup-stack.sh dev|prod
#
# Chi tiết: README.md — mục "Server: một bản clone repo Plexo cho mỗi môi trường".
set -euo pipefail

ENV=${1:-}
case "$ENV" in
  prod) WEB=plexo.thanhldt.site;     API=api-plexo.thanhldt.site;     COOKIE=plexo_session;     PG_PORT=5432; RD_PORT=6379; TAG=latest ;;
  dev)  WEB=plexo-dev.thanhldt.site; API=api-plexo-dev.thanhldt.site; COOKIE=plexo_dev_session; PG_PORT=5433; RD_PORT=6380; TAG=develop-latest ;;
  *) echo "Cách dùng: bash scripts/setup-stack.sh dev|prod" >&2; exit 1 ;;
esac
STACK=plexo-$ENV

# Chạy từ thư mục gốc bản clone, dù gọi script từ đâu
cd "$(dirname "$0")/.."

command -v openssl >/dev/null || { echo "Cần cài openssl" >&2; exit 1; }

OUTPUTS=(
  infrastructure/.env
  infrastructure/postgres/init/01-create-databases.sql
  infrastructure/redis/users.acl
  service/.env
  service/admin_service/config/config.json
  service/caro_game_service/config/config.json
  service/notification_service/config/config.json
  ui/.env
)
for f in "${OUTPUTS[@]}"; do
  [ -e "$f" ] && { echo "Đã có $f — dừng để không ghi đè cấu hình / mật khẩu hiện tại" >&2; exit 1; }
done

# Mật khẩu dạng hex: dùng thẳng trong DSN Postgres, ACL Redis và JSON không cần escape
gen() { openssl rand -hex 24; }
PG_ROOT=$(gen); PG_ADMIN=$(gen); PG_CARO=$(gen); RD_ADMIN=$(gen); RD_CARO=$(gen); ADMIN_KEY=$(gen)
DEV_PW=$(openssl rand -hex 8)

read -rsp "Cloudflare tunnel token của $STACK (để trống nếu chưa có): " TUNNEL; echo

# ── infrastructure/ ──
sed -e "s|^STACK_NAME=.*|STACK_NAME=$STACK|" \
    -e "s|^POSTGRES_PORT=.*|POSTGRES_PORT=$PG_PORT|" \
    -e "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$PG_ROOT|" \
    -e "s|^REDIS_PORT=.*|REDIS_PORT=$RD_PORT|" \
    -e "s|^CLOUDFLARE_TUNNEL_TOKEN=.*|CLOUDFLARE_TUNNEL_TOKEN=$TUNNEL|" \
    infrastructure/.env.example > infrastructure/.env
sed -e "/CREATE USER admin /s|change-me|$PG_ADMIN|" \
    -e "/CREATE USER caro_game /s|change-me|$PG_CARO|" \
    infrastructure/postgres/init/01-create-databases.sql.example > infrastructure/postgres/init/01-create-databases.sql
sed -e "/^user admin /s|>change-me|>$RD_ADMIN|" \
    -e "/^user caro /s|>change-me|>$RD_CARO|" \
    infrastructure/redis/users.acl.example > infrastructure/redis/users.acl

# ── service/ (BE) ──
sed -e "s|^STACK_NAME=.*|STACK_NAME=$STACK|" \
    -e "s|^IMAGE_TAG=.*|IMAGE_TAG=$TAG|" \
    -e "s|^API_DOMAIN=.*|API_DOMAIN=$API|" \
    service/.env.example > service/.env

C=service/admin_service/config
sed -e "s|admin:change-me@|admin:$PG_ADMIN@|" \
    -e "s|\"password\": \"change-me\"|\"password\": \"$RD_ADMIN\"|" \
    -e "s|change-me-admin-key|$ADMIN_KEY|" \
    -e "s|change-me-123|$DEV_PW|" \
    "$C/config.json.$ENV.example" > "$C/config.json"

C=service/caro_game_service/config
sed -e "s|caro_game:change-me@|caro_game:$PG_CARO@|" \
    -e "s|\"password\": \"change-me\"|\"password\": \"$RD_CARO\"|" \
    "$C/config.json.$ENV.example" > "$C/config.json"

C=service/notification_service/config
cp "$C/config.json.$ENV.example" "$C/config.json"

# ── ui/ (FE) ──
sed -e "s|^STACK_NAME=.*|STACK_NAME=$STACK|" \
    -e "s|^IMAGE_TAG=.*|IMAGE_TAG=$TAG|" \
    -e "s|^WEB_DOMAIN=.*|WEB_DOMAIN=$WEB|" \
    -e "s|^SESSION_COOKIE_NAME=.*|SESSION_COOKIE_NAME=$COOKIE|" \
    ui/.env.example > ui/.env

chmod 600 infrastructure/.env service/.env ui/.env

if grep -l "change-me" "${OUTPUTS[@]}"; then
  echo "Các file trên còn mật khẩu mẫu change-me — kiểm tra lại file *.example" >&2; exit 1
fi

echo
echo "Đã tạo cấu hình cho $STACK ($WEB / $API)."
echo "  admin_api_key (header X-Admin-Key): $ADMIN_KEY"
if [ "$ENV" = dev ]; then echo "  Tài khoản dev player1 / player2, mật khẩu: $DEV_PW"; fi
if [ -z "$TUNNEL" ]; then echo "  Chưa có tunnel token: điền CLOUDFLARE_TUNNEL_TOKEN trong infrastructure/.env trước khi chạy hạ tầng."; fi
echo "Tiếp theo: cd infrastructure && docker compose --profile server up -d"
