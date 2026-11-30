<h1>Plexo</h1>

Hệ sinh thái ứng dụng cá nhân: một ứng dụng chính (mạng xã hội — đang lên kế hoạch) và các ứng dụng mở rộng (game…), dùng chung tài khoản và đăng nhập.

Repo này chứa tài liệu chung (kiến trúc, hướng dẫn chạy) và cấu hình hạ tầng / deploy: `infrastructure/` (Postgres, Redis, Traefik, Cloudflare Tunnel), `service/` (các service BE), `ui/` (các ứng dụng FE). Repo này public ở tài khoản cá nhân; 5 repo source code private trong GitHub organization **`thanhldt-plexo`**.

## Repository

| Repository | Loại | Vai trò | Route (prod) |
|---|---|---|---|
| `Plexo` | Tài liệu / DevOps | Kiến trúc, hướng dẫn, docker-compose hạ tầng và deploy | — |
| `Admin_Service` | BE (Go) | User dùng chung, xác thực tập trung, resource dùng chung | `api-plexo.thanhldt.site/admin` |
| `Caro_Game_Service` | BE (Go) | Game Caro: trận đấu, bot, matchmaking, lịch sử, thống kê | `api-plexo.thanhldt.site/caro-game` |
| `Notification_Service` | BE (Go) | Thông báo (chưa có nghiệp vụ) | `api-plexo.thanhldt.site/notification` |
| `Plexo_UI` | FE (Next.js) | Ứng dụng chính: đăng nhập, danh sách ứng dụng mở rộng | `plexo.thanhldt.site/` |
| `Caro_Game_UI` | FE (Next.js) | Giao diện game Caro | `plexo.thanhldt.site/games/caro` |

## Môi trường

Domain `thanhldt.site` dùng chung cho mọi dự án cá nhân: mỗi app / môi trường một cặp host `<app>[-<env>].thanhldt.site` (FE) và `api-<app>[-<env>].thanhldt.site` (BE). Host luôn 1 cấp vì chứng chỉ miễn phí của Cloudflare chỉ phủ `*.thanhldt.site`.

| | prod | dev |
|---|---|---|
| FE / API | `plexo.thanhldt.site` / `api-plexo.thanhldt.site` | `plexo-dev.thanhldt.site` / `api-plexo-dev.thanhldt.site` |
| Nguồn | Tag version `v*` tạo từ nhánh `main` | Nhánh `develop` |
| Image | `:v1.0.2`, `:latest`, `:<sha>` | `:develop-latest`, `:develop-<sha>` |
| Deploy | **Thủ công** trên server (pull khi phát hành) | **Tự động** sau mỗi push `develop` (self-hosted runner `homelab-server-01`) |
| Thư mục trên server | `/srv/plexo/prod` | `/srv/plexo/dev` |
| `STACK_NAME` | `plexo-prod` | `plexo-dev` |

Push `main` không build image (chỉ thông báo commit). Pull request vào `main` / `develop` chạy CI (kiểm tra code). Không tạo tag version từ `develop`.

## Kiến trúc

```
 Người dùng ──HTTPS──▶ Cloudflare ──Tunnel──▶ cloudflared ──▶ Traefik ──▶ service / ứng dụng
                                          (mỗi môi trường một tunnel + một Traefik riêng, không mở port)

 <web-domain>  /games/caro/* ──▶ Caro_Game_UI :3000     <api-domain>  /admin/*        ──▶ Admin_Service        :8000
               /*            ──▶ Plexo_UI     :3000                   /caro-game/*    ──▶ Caro_Game_Service    :8000
                                                                      /notification/* ──▶ Notification_Service :8000

        Cookie phiên (httpOnly, domain thanhldt.site, tên theo môi trường) dùng chung cho mọi ứng dụng FE và gửi kèm tới API

 Caro_Game_Service ──(network nội bộ)──▶ Admin_Service : verify token, lấy thông tin User
 Admin_Service     ──▶ Postgres (plexo_admin)     + Redis (prefix admin:)
 Caro_Game_Service ──▶ Postgres (plexo_caro_game) + Redis (prefix caro:)
```

**Nguyên tắc**

- Mỗi môi trường là một **stack** độc lập (`STACK_NAME=<app>-<env>`): Postgres, Redis, Traefik, Cloudflare Tunnel và các service riêng; mọi tên container / network / router đều có tiền tố stack nên không đụng môi trường hay app khác trên cùng server.
- BE chạy port 8000 trong container, route theo tên service và phiên bản API (`/<service>/v1/...`); FE chạy port 3000, cùng origin, phân biệt bằng path (ứng dụng chính ở root, game ở `/games/<game-name>`).
- **Mỗi service một database + user riêng**, **một ACL user + prefix key riêng** trên Redis. Không service nào đọc dữ liệu của service khác — trao đổi qua API.
- `Admin_Service` là nguồn sự thật duy nhất về User. Service khác chỉ lưu tham chiếu `user_uuid`.
- BE (Go 1.26): chia theo tầng (`model / dto / service / repository / api/v1`), Huma v2, bun, `log/slog`, cấu hình `config/config.json`, lỗi RFC 9457 + `code`, JSON snake_case. Code hạ tầng dùng chung nằm trong thư mục `common/` giống hệt ở mọi service.
- FE: Next.js 15, React 19, Tailwind CSS 3, react-query, next-intl (vi / en), Atomic Design. Cấu hình `.env`; biến `NEXT_PUBLIC_*` gắn vào image lúc build (CI lấy từ Variables `DEV_*` / `PROD_*`).

Chi tiết: [`docs/architecture.md`](docs/architecture.md). API và giao thức của từng service: README của repo tương ứng.

## Chạy local

Clone các repository cạnh nhau trong cùng một thư mục workspace. Yêu cầu: Docker, Go 1.26+, Node 22 + pnpm.

**1. Hạ tầng (Postgres + Redis)** — trong `Plexo/infrastructure`:

```bash
cp .env.example .env    # STACK_NAME=plexo-local, điền POSTGRES_PASSWORD, bỏ trống CLOUDFLARE_TUNNEL_TOKEN
cp postgres/init/01-create-databases.sql.example postgres/init/01-create-databases.sql   # đổi mật khẩu từng service
cp redis/users.acl.example redis/users.acl                                              # đổi mật khẩu từng service
docker compose up -d postgres redis    # local không cần Traefik / cloudflared (profile server)
```

> File init của Postgres chỉ chạy khi thư mục `postgres/data` còn trống (lần khởi tạo đầu tiên).

**2. Backend** — trong mỗi repo BE: `cp config/config.json.example config/config.json` (mật khẩu khớp bước 1), rồi `go run ./cmd/server`. Chạy `Admin_Service` trước: `Caro_Game_Service` dùng nó để xác thực.

**3. Frontend** — trong mỗi repo FE: `pnpm install`, `cp .env.example .env`, `pnpm dev`. Mở `http://localhost:3000`; game Caro mở qua `http://localhost:3000/games/caro` (cùng origin với Plexo_UI). Tài khoản dev seed sẵn: `seed.dev_users` trong `config.json` của `Admin_Service`.

| Thành phần | URL local |
|---|---|
| `Plexo_UI` | http://localhost:3000 (chuyển tiếp `/games/caro` sang `Caro_Game_UI`) |
| `Caro_Game_UI` | http://localhost:3001/games/caro |
| `Notification_Service` | http://localhost:8001/notification |
| `Admin_Service` | http://localhost:8002/admin |
| `Caro_Game_Service` | http://localhost:8003/caro-game |
| Postgres / Redis | `localhost:5432` / `localhost:6379` (theo `POSTGRES_PORT` / `REDIS_PORT`) |

Mỗi BE có tài liệu OpenAPI tự sinh tại `<base_path>/docs`.

## Thiết lập lần đầu (domain, Cloudflare, GitHub, server)

### 1. Domain → Cloudflare

Domain `thanhldt.site` mua ở TENTEN (vẫn đăng ký ở TENTEN); chỉ phần DNS chuyển sang Cloudflare để dùng Cloudflare Tunnel (server không cần IP công khai / mở port, HTTPS do Cloudflare cấp). Làm **một lần cho cả domain**, trước mọi bước tạo tunnel.

**a. Thêm domain vào Cloudflare**

1. Cloudflare dashboard → **Domains → Overview → Add domain** → **Connect a domain** (không chọn *Transfer a domain* — chuyển nơi đăng ký, có phí; trang *Domains → Registrations* chỉ dành cho domain mua tại Cloudflare nên trống là đúng).
2. Nhập `thanhldt.site`; phần *AI search / training / agents* để mặc định (chỉ ảnh hưởng bot, đổi sau được); *Import DNS records*: **Automatic** → **Continue** → gói **Free**.
3. *Review your DNS records*: Cloudflare quét bản ghi đang có ở TENTEN. Domain không dùng cho gì khác nên không có bản ghi, bỏ qua các gợi ý thêm MX / `www` / bản ghi gốc, **không thêm bản ghi tay** (bản ghi của Plexo do tunnel tự tạo) → **Continue to activation**.
4. Cloudflare cấp **2 nameserver** riêng cho tài khoản, hiện tại là `nola.ns.cloudflare.com` và `tim.ns.cloudflare.com` (xem lại ở *Domains → thanhldt.site → DNS → Records*, phần *Cloudflare Nameservers*). Mục *Make sure DNSSEC is off*: kiểm tra `dig +short DS thanhldt.site` — không trả gì là DNSSEC đang tắt.

**b. Đổi nameserver ở TENTEN**

1. `id.tenten.vn` → danh sách tên miền → biểu tượng bánh răng (*Thao tác*) của `thanhldt.site` → **Cài đặt NS** (không phải *Cài đặt DNS* — mục đó sửa bản ghi trên máy chủ DNS của TENTEN).
2. Trong hộp *Cập nhật thông tin nameserver*: NS1 = `nola.ns.cloudflare.com`, NS2 = `tim.ns.cloudflare.com`, **xóa trống NS3** (thay cho `ns-a1/a2/a3.tenten.vn`) → **Cập nhật**. Không bấm các nút *Cập nhật* màu xanh ở danh sách phía trên (chúng đặt NS về TENTEN / dịch vụ khác). Nếu TENTEN chặn vì tài khoản chưa **eKYC** thì xác thực trước.
3. Kiểm tra registry `.site` đã nhận NS mới (thường vài phút đến vài giờ):
   ```bash
   dig NS thanhldt.site @ns01.trs-dns.com +norecurse +noall +authority
   ```
4. Cloudflare → *Domains → thanhldt.site → Overview* → **Check nameservers now**; chờ trạng thái **Active** (Cloudflare gửi email). Khi zone còn *Pending*, Cloudflare chưa proxy nên host của tunnel chưa truy cập được dù đã có bản ghi.

**c. Cấu hình SSL**: Cloudflare → **SSL/TLS** → chế độ **Full** (hoặc Flexible — tunnel đã mã hóa đoạn Cloudflare ↔ server) và bật **Always Use HTTPS**.

> Máy trong LAN vẫn phân giải sai sau khi domain đã Active (ví dụ ra IP lạ / IPv6 `fd..`) là do cache DNS cũ: `resolvectl flush-caches`, hoặc chờ cache router hết hạn. Kiểm tra DNS công khai: `dig +short plexo-dev.thanhldt.site @1.1.1.1` (phải ra IP Cloudflare).

### 2. Cloudflare Tunnel (mỗi môi trường một tunnel)

Cloudflare dashboard **Networking → Tunnels → Create Tunnel**, đặt tên `plexo-dev` / `plexo-prod`. Ở bước cài connector chọn **Docker**, chỉ **lấy token** (chuỗi `eyJ...` sau `--token`, không chạy lệnh `docker run`) đưa vào `CLOUDFLARE_TUNNEL_TOKEN` của `infrastructure/.env` (bước 5) — container `cloudflared` của stack chạy nó. Nút *Continue* chỉ bật khi tunnel đã kết nối (chạy hạ tầng của stack trước, hoặc *Cancel* rồi quay lại sau). Sau đó mở tunnel → **Routes → Add route → Published application** (Cloudflare tự tạo bản ghi DNS); Service URL phải có scheme:

| Tunnel | Hostname | Service |
|---|---|---|
| `plexo-dev` | `plexo-dev.thanhldt.site` | `http://traefik:80` |
| `plexo-dev` | `api-plexo-dev.thanhldt.site` | `http://traefik:80` |
| `plexo-prod` | `plexo.thanhldt.site` | `http://traefik:80` |
| `plexo-prod` | `api-plexo.thanhldt.site` | `http://traefik:80` |

`traefik` là tên service trong network của stack — cloudflared của stack nào chỉ thấy Traefik của stack đó. WebSocket (`wss://`) đi qua tunnel không cần cấu hình thêm.

- Domain phải đã được thêm vào Cloudflare (bước 1) **trước khi** thêm route: route tạo khi chưa có domain vẫn lưu được nhưng không có bản ghi DNS — xóa route rồi thêm lại; khi thêm đúng, Cloudflare báo *DNS record created* (CNAME `<host>` → `<tunnel-id>.cfargotunnel.com`, Proxied).
- Kiểm tra: `https://plexo-dev.thanhldt.site` và `https://api-plexo-dev.thanhldt.site` trả **404 page not found** (của Traefik, khi chưa deploy service) là tunnel đã thông.

### 3. GitHub: secrets và variables

Repo `Plexo` (tài liệu + deploy) **public** ở tài khoản cá nhân `thanhldt060802` để giới thiệu dự án; 5 repo source code **private** trong organization `thanhldt-plexo`. Workflow không dùng GitHub Environments (private repo trên GitHub Free không cấu hình được); giá trị theo môi trường phân biệt bằng tiền tố `DEV_` / `PROD_`.

Đặt tại **Settings → Secrets and variables → Actions** của từng repo source code (tab *Secrets* / *Variables*). Organization dùng gói Team trở lên thì có thể đặt một lần ở cấp organization — GitHub Free không cho private repo đọc secrets / variables cấp organization.

| Loại | Tên | Giá trị | Repo |
|---|---|---|---|
| Secret | `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN` | Tài khoản + access token Docker Hub (quyền Read & Write) | 5 repo |
| Secret | `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID` | Bot Telegram nhận thông báo | 5 repo |
| Variable | `DEV_DEPLOY_DIR` | `/srv/plexo/dev` | 5 repo |
| Variable | `DEV_NEXT_PUBLIC_ADMIN_API_URL` | `https://api-plexo-dev.thanhldt.site/admin/v1` | `Plexo_UI`, `Caro_Game_UI` |
| Variable | `PROD_NEXT_PUBLIC_ADMIN_API_URL` | `https://api-plexo.thanhldt.site/admin/v1` | `Plexo_UI`, `Caro_Game_UI` |
| Variable | `DEV_NEXT_PUBLIC_CARO_GAME_API_URL` | `https://api-plexo-dev.thanhldt.site/caro-game/v1` | `Caro_Game_UI` |
| Variable | `PROD_NEXT_PUBLIC_CARO_GAME_API_URL` | `https://api-plexo.thanhldt.site/caro-game/v1` | `Caro_Game_UI` |
| Variable | `DEV_NEXT_PUBLIC_CARO_GAME_WS_URL` | `wss://api-plexo-dev.thanhldt.site/caro-game/v1/ws` | `Caro_Game_UI` |
| Variable | `PROD_NEXT_PUBLIC_CARO_GAME_WS_URL` | `wss://api-plexo.thanhldt.site/caro-game/v1/ws` | `Caro_Game_UI` |
| Variable | `DEV_NEXT_PUBLIC_PLEXO_UI_URL` | `https://plexo-dev.thanhldt.site` | `Caro_Game_UI` |
| Variable | `PROD_NEXT_PUBLIC_PLEXO_UI_URL` | `https://plexo.thanhldt.site` | `Caro_Game_UI` |

- Build develop dùng biến `DEV_*`, build tag `v*` dùng `PROD_*`. Thiếu biến `NEXT_PUBLIC_*` nào thì bước build image FE báo lỗi (không build ra image thiếu URL).
- **Docker Hub**: repository `personal-project-plexo-<service>` cho 5 service (`notification_service`, `admin_service`, `caro_game_service`, `plexo_ui`, `caro_game_ui`).
- **Nhánh**: tạo `develop` từ `main` ở 5 repo source code sau khi server dev đã sẵn sàng (push `develop` là deploy ngay).

### 4. Self-hosted runner

Runner `homelab-server-01` đăng ký ở **cấp organization** (Settings → Actions → Runners), có **custom label `homelab-server-01`** (workflow chọn bằng `runs-on: [self-hosted, homelab-server-01]`) và runner group cho phép các repo Plexo dùng. User chạy runner phải dùng được Docker (`sudo usermod -aG docker <user>`) và có quyền đọc / ghi `/srv/plexo/dev`. Nếu repository Docker Hub để private: `docker login` một lần trên server bằng user đó.

### 5. Server: một bản clone repo `Plexo` cho mỗi môi trường

Thư mục `/srv/plexo` thuộc user chạy runner; clone **bằng chính user đó** (không `sudo`) để job deploy ghi được vào bản clone:

```bash
sudo mkdir -p /srv/plexo && sudo chown -R <user-runner> /srv/plexo
git clone https://github.com/thanhldt060802/PERSONAL-PROJECT-Plexo.git /srv/plexo/dev
git clone https://github.com/thanhldt060802/PERSONAL-PROJECT-Plexo.git /srv/plexo/prod
```

**Tạo cấu hình bằng `scripts/setup-stack.sh`** (một lần cho mỗi bản clone):

```bash
cd /srv/plexo/dev
bash scripts/setup-stack.sh dev          # prod: cd /srv/plexo/prod && bash scripts/setup-stack.sh prod
```

Script hỏi token của tunnel (`plexo-dev` / `plexo-prod`, không hiện khi gõ; để trống nếu chưa có), rồi tạo từ các file `*.example`:

| File | Nội dung điền |
|---|---|
| `infrastructure/.env` | `STACK_NAME`, port Postgres / Redis, mật khẩu `postgres`, `CLOUDFLARE_TUNNEL_TOKEN` |
| `infrastructure/postgres/init/01-create-databases.sql` | Mật khẩu user Postgres `admin`, `caro_game` |
| `infrastructure/redis/users.acl` | Mật khẩu ACL Redis `admin`, `caro` |
| `service/.env` | `STACK_NAME`, `IMAGE_TAG`, `API_DOMAIN` |
| `service/<service>/config/config.json` | Từ `config.json.<env>.example`, mật khẩu khớp các file trên, `admin_api_key`, mật khẩu tài khoản dev |
| `ui/.env` | `STACK_NAME`, `IMAGE_TAG`, `WEB_DOMAIN`, `SESSION_COOKIE_NAME` |

Giá trị theo môi trường:

| | `dev` | `prod` |
|---|---|---|
| `STACK_NAME` | `plexo-dev` | `plexo-prod` |
| FE / API | `plexo-dev.thanhldt.site` / `api-plexo-dev.thanhldt.site` | `plexo.thanhldt.site` / `api-plexo.thanhldt.site` |
| Cookie phiên | `plexo_dev_session` | `plexo_session` |
| Postgres / Redis (127.0.0.1) | `5433` / `6380` | `5432` / `6379` |
| `IMAGE_TAG` | `develop-latest` | `latest` |
| Tài khoản seed | `player1`, `player2` | Không có |

- Mật khẩu sinh ngẫu nhiên (hex) và chỉ nằm trong các file trên; cuối cùng script in `admin_api_key` (header `X-Admin-Key`) và mật khẩu tài khoản dev — lưu lại.
- Script **dừng nếu một trong các file đã tồn tại**, không ghi đè mật khẩu đang dùng. Muốn tạo lại từ đầu cho stack chưa có dữ liệu: xóa các file trên (và `infrastructure/postgres/data`, `infrastructure/redis/data` — mật khẩu Postgres chỉ áp dụng lúc khởi tạo lần đầu).
- Đổi token tunnel về sau: sửa `CLOUDFLARE_TUNNEL_TOKEN` trong `infrastructure/.env` rồi `docker compose --profile server up -d`.

**Chạy hạ tầng của stack** (Postgres, Redis, Traefik, cloudflared):

```bash
cd infrastructure && docker compose --profile server up -d
```

Tunnel trên Cloudflare chuyển sang **Healthy**. Service do CI deploy: stack dev tự cập nhật sau mỗi push `develop`; stack prod chạy `docker compose pull && docker compose up -d` trong `service/` rồi `ui/` sau khi đã có tag version (xem *Phát hành*).

## Phát hành

1. Làm việc trên `develop`: mỗi push tự build image `:develop-latest` / `:develop-<sha>` và deploy lên dev (Telegram báo kết quả) → kiểm thử trên `plexo-dev.thanhldt.site`.
2. Pull request `develop` → `main` ở các repo thay đổi; CI chạy trên PR.
3. Merge rồi tạo tag version trên `main`:

   ```bash
   git checkout main && git pull
   git tag v1.0.2 && git push origin v1.0.2
   ```

   CI build image `:v1.0.2`, `:latest`, `:<sha>` với cấu hình prod; Telegram báo image sẵn sàng.
4. Trên server prod (`IMAGE_TAG=latest`, hoặc ghim `v1.0.2` trong `service/.env` / `ui/.env`), BE trước rồi FE:

   ```bash
   cd /srv/plexo/prod/service && docker compose pull && docker compose up -d
   cd /srv/plexo/prod/ui && docker compose pull && docker compose up -d
   ```

   Chỉ phát hành một repo: `docker compose pull <service> && docker compose up -d <service>` trong thư mục tương ứng.

**Rollback**: đặt `IMAGE_TAG` trong `service/.env` / `ui/.env` về phiên bản trước (ví dụ `v1.0.1`, hoặc `develop-<sha>` ở dev) rồi `docker compose pull && docker compose up -d`.

## Vận hành

- Ba compose project mỗi stack: `infrastructure/` (`<STACK_NAME>-infrastructure`), `service/` (`<STACK_NAME>-service`, BE), `ui/` (`<STACK_NAME>-ui`, FE) — cùng network `<STACK_NAME>`; chạy theo thứ tự infrastructure → service → ui.
- Log: `docker compose logs -f <tên>` trong `service/` hoặc `ui/`; file log BE trong `service/<service>/tmp/`.
- Dừng / gỡ hạ tầng của stack phải kèm profile: `docker compose --profile server down` (thiếu profile thì Traefik / cloudflared không bị gỡ).
- Dữ liệu Postgres / Redis của stack nằm trong `infrastructure/postgres/data`, `infrastructure/redis/data` của bản clone đó.
- Cập nhật cấu hình compose: `git pull` trong bản clone rồi `docker compose up -d` lại.
