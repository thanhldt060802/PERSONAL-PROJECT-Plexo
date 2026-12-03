# Triển khai

Hướng dẫn dựng môi trường trên server (domain, Cloudflare, GitHub, runner, server), phát hành và vận hành. Kiến trúc môi trường: [`architecture.md` → Môi trường](architecture.md#3-môi-trường).

| | prod | dev |
|---|---|---|
| FE / API | `plexo.thanhldt.site` / `api-plexo.thanhldt.site` | `plexo-dev.thanhldt.site` / `api-plexo-dev.thanhldt.site` |
| Nguồn | Tag version `v*` tạo từ nhánh `main` | Nhánh `develop` |
| Image | `:v1.0.2`, `:latest`, `:<sha>` | `:develop-latest`, `:develop-<sha>` |
| Deploy | **Thủ công** trên server (pull khi phát hành) | **Tự động** sau mỗi push `develop` (self-hosted runner `homelab-server-01`) |
| Thư mục trên server | `/srv/plexo/prod` | `/srv/plexo/dev` |
| `STACK_NAME` | `plexo-prod` | `plexo-dev` |

Push `main` không build image (chỉ thông báo commit). Pull request vào `main` / `develop` chạy CI (kiểm tra code). Không tạo tag version từ `develop`.

## Thiết lập lần đầu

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

Repo `Plexo` (tài liệu + deploy) **public** ở tài khoản cá nhân `thanhldt060802`; 5 repo source code **private** trong organization `thanhldt-plexo`. Workflow không dùng GitHub Environments (private repo trên GitHub Free không cấu hình được); giá trị theo môi trường phân biệt bằng tiền tố `DEV_` / `PROD_`.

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

Runner `homelab-server-01` đăng ký ở **cấp organization** (Settings → Actions → Runners), có **custom label `homelab-server-01`** (workflow chọn bằng `runs-on: [self-hosted, homelab-server-01]`) và runner group cho phép các repo Plexo dùng.

- Cài thành service systemd để tự chạy khi boot: trong thư mục runner `sudo ./svc.sh install <user-runner> && sudo ./svc.sh start` (kiểm tra: `systemctl list-units 'actions.runner.*'`).
- User chạy runner phải dùng được Docker (`sudo usermod -aG docker <user>`) và có quyền đọc / ghi `/srv/plexo/dev`. Nếu repository Docker Hub để private: `docker login` một lần trên server bằng user đó.

### 5. Server: một bản clone repo `Plexo` cho mỗi môi trường

Thư mục `/srv/plexo` thuộc user chạy runner; clone **bằng chính user đó** (không `sudo`) để job deploy ghi được vào bản clone:

```bash
sudo mkdir -p /srv/plexo && sudo chown -R <user-runner> /srv/plexo
git clone https://github.com/thanhldt060802/PERSONAL-PROJECT-Plexo.git /srv/plexo/dev
git clone https://github.com/thanhldt060802/PERSONAL-PROJECT-Plexo.git /srv/plexo/prod
```

**Thiết lập stack bằng `scripts/setup-stack.sh`** — tạo cấu hình và tài khoản Postgres / Redis. **Chạy lại bao nhiêu lần cũng được**: thứ gì đã có thì giữ nguyên, chưa có thì tạo. **File mẫu `*.example` là nguồn sự thật**: config chỉ được tạo từ file mẫu, script không tự thêm / bớt khóa nào. Cần `python3` (có sẵn trên Ubuntu).

```bash
cd /srv/plexo/dev
bash scripts/setup-stack.sh dev          # prod: cd /srv/plexo/prod && bash scripts/setup-stack.sh prod
```

**1. Cấu hình** (chỉ tạo file chưa có; lần đầu script hỏi token tunnel `plexo-dev` / `plexo-prod`, không hiện khi gõ, để trống nếu chưa có):

| File | Nội dung điền |
|---|---|
| `infrastructure/.env` | `STACK_NAME`, port Postgres / Redis, mật khẩu `postgres`, `CLOUDFLARE_TUNNEL_TOKEN` |
| `service/.env` | `STACK_NAME`, `IMAGE_TAG`, `API_DOMAIN` |
| `service/<service>/config/config.json` | Từ `config.json.<env>.example` của **mọi** service; mọi giá trị `change-me…` được điền secret (xem dưới) |
| `ui/.env` | `STACK_NAME`, `IMAGE_TAG`, `WEB_DOMAIN`, `SESSION_COOKIE_NAME` |

**2. Tài khoản** — script bật `postgres` + `redis` của stack (nếu chưa chạy) rồi, theo `config.json` của các service:

- Khối `database` → tạo user Postgres (mật khẩu trong config) và database (owner là user đó, `REVOKE ALL FROM PUBLIC`) nếu chưa có.
- Khối `redis` → thêm ACL user còn thiếu vào `infrastructure/redis/users.acl` (do script quản lý, không commit; có `user default off`), rồi restart redis để nạp. Mặc định mọi service dùng chung `user_plexo`; service cần tài khoản riêng chỉ việc khai báo `redis.username` khác trong file mẫu.
- Tài khoản đã có không bị đổi mật khẩu, và script **không bao giờ xóa** user / database / ACL user (bỏ tài khoản thì tự xóa tay). Cuối cùng script thử đăng nhập superuser `postgres` và từng tài khoản bằng mật khẩu trong `.env` / config, báo lỗi nếu không khớp.

**3. File lưu secret `scripts/.secrets/<env>.env`** (quyền `600`, không commit) — mọi secret của stack, để tạo lại config mà không đổi mật khẩu:

| Giá trị | Khóa trong file lưu |
|---|---|
| `database.password` | `postgres.<username>` |
| `redis.password` | `redis.<username>` — service cùng username dùng chung mật khẩu |
| `change-me…` khác (`auth.admin_api_key`, `seed.dev_users.<i>.password`…) | `<service>.<đường dẫn JSON>` |
| `POSTGRES_PASSWORD`, `CLOUDFLARE_TUNNEL_TOKEN` của `infrastructure/.env` | `infrastructure.<biến>` |

- Mỗi lần chạy: lấy secret từ `.env` / config **đang có** (thắng giá trị trong file lưu; hai config khác mật khẩu cho cùng khóa → lỗi), điền vào file còn thiếu (chưa có trong file lưu thì sinh ngẫu nhiên, mật khẩu `seed` ngắn cho dễ gõ), rồi **bỏ khóa không còn trong file mẫu**.
- **Cập nhật config theo file mẫu mới** (thêm / bớt khối): xóa `config.json` của service, chạy lại script, restart service — secret cũ giữ nguyên, secret mới được sinh và in ra. Config đang có khác cấu trúc file mẫu thì script cảnh báo `! … khác cấu trúc file mẫu`. Sửa tay trong `config.json` (ngoài secret) sẽ mất khi tạo lại — sửa ở file mẫu.
- **Sao lưu file lưu cùng dữ liệu stack**: mất cả file lưu lẫn `.env` / config thì không khôi phục được mật khẩu của tài khoản đã có.

Giá trị theo môi trường:

| | `dev` | `prod` |
|---|---|---|
| `STACK_NAME` | `plexo-dev` | `plexo-prod` |
| FE / API | `plexo-dev.thanhldt.site` / `api-plexo-dev.thanhldt.site` | `plexo.thanhldt.site` / `api-plexo.thanhldt.site` |
| Cookie phiên | `plexo_dev_session` | `plexo_session` |
| Postgres / Redis (127.0.0.1) | `5433` / `6380` | `5432` / `6379` |
| `IMAGE_TAG` | `develop-latest` | `latest` |
| Tài khoản seed | `player1`, `player2` | Không có |

- Secret sinh ngẫu nhiên (hex), chỉ nằm trong các file trên; script in các secret mới không phải mật khẩu tài khoản (ví dụ `admin_api_key` — header `X-Admin-Key`, mật khẩu `player1` / `player2`); tra lại bất cứ lúc nào trong `scripts/.secrets/<env>.env`.
- **Thêm service mới** (có database / Redis): thêm `service/<service>/config/config.json.<env>.example` (khối `database` theo quy ước `plexo_<service>` / `user_plexo_<service>`, `redis.username = user_plexo`) và khối compose trong `service/`, rồi chạy lại `bash scripts/setup-stack.sh <env>` → có config, user và database mới; sau đó deploy service.
- Muốn tạo lại từ đầu cho stack chưa có dữ liệu: dừng hạ tầng, xóa các file trên cùng `scripts/.secrets/<env>.env`, `infrastructure/redis/users.acl`, `infrastructure/postgres/data`, `infrastructure/redis/data`, rồi chạy lại script.
- Đổi token tunnel về sau: sửa `CLOUDFLARE_TUNNEL_TOKEN` trong `infrastructure/.env`, chạy lại script (cập nhật file lưu) rồi `docker compose --profile server up -d`.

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

   CI build image `:v1.0.2`, `:latest`, `:<sha>` với cấu hình prod; Telegram báo image sẵn sàng. Chờ build xong rồi mới pull trên server.
4. Trên server prod (`IMAGE_TAG=latest`, hoặc ghim `v1.0.2` trong `service/.env` / `ui/.env`), BE trước rồi FE:

   ```bash
   cd /srv/plexo/prod/service && docker compose pull && docker compose up -d
   cd /srv/plexo/prod/ui && docker compose pull && docker compose up -d
   ```

   Chỉ phát hành một repo: `docker compose pull <service> && docker compose up -d <service>` trong thư mục tương ứng.

**Rollback**: đặt `IMAGE_TAG` trong `service/.env` / `ui/.env` về phiên bản trước (ví dụ `v1.0.1`, hoặc `develop-<sha>` ở dev) rồi `docker compose pull && docker compose up -d`.

## Vận hành

- Ba compose project mỗi stack: `infrastructure/` (`<STACK_NAME>-infrastructure`), `service/` (`<STACK_NAME>-service`, BE), `ui/` (`<STACK_NAME>-ui`, FE) — cùng network `<STACK_NAME>`; chạy theo thứ tự infrastructure → service → ui. Xem theo project: `docker compose ls`, `docker compose -p <project> ps -a`.
- Mọi container đặt `restart: unless-stopped`: reboot server thì Docker (bật `systemctl enable docker`) tự chạy lại; service BE có thể khởi động lại vài lần tới khi Postgres sẵn sàng.
- Log: `docker compose logs -f <tên>` trong `service/` hoặc `ui/`; file log BE trong `service/<service>/tmp/`.
- Dừng / gỡ hạ tầng của stack phải kèm profile: `docker compose --profile server down` (thiếu profile thì Traefik / cloudflared không bị gỡ).
- Dữ liệu Postgres / Redis của stack nằm trong `infrastructure/postgres/data`, `infrastructure/redis/data` của bản clone đó; secret của stack nằm trong `scripts/.secrets/<env>.env` — sao lưu cùng nhau.
- Cập nhật cấu hình compose: `git pull` trong bản clone rồi `docker compose up -d` lại.
- Kiểm tra nhanh: `https://api-<app>[-<env>].thanhldt.site/<service>/health` của từng BE.
