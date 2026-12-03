# Kiến trúc và quy ước Plexo

Tài liệu chung của hệ sinh thái Plexo: kiến trúc tổng thể (phần A) và **mọi quy ước đã thống nhất** khi viết code / triển khai (phần B). Chi tiết riêng của từng repo: [`docs/services/`](services/). Chạy local: [`development.md`](development.md). Triển khai: [`deployment.md`](deployment.md).

> Phần B là nguồn duy nhất của quy ước. Chốt quy ước mới → ghi vào đây (cùng commit với thay đổi).

---

# A. Kiến trúc

## 1. Thành phần

| Repository | Loại | Trách nhiệm | Route (prod) | Tài liệu |
|---|---|---|---|---|
| `Plexo` | Tài liệu / DevOps | Tài liệu chung, docker-compose hạ tầng (`infrastructure/`) và deploy: BE (`service/`), FE (`ui/`) | — | [deployment](deployment.md) |
| `Admin_Service` | BE (Go) | Nguồn sự thật duy nhất về User; đăng ký / đăng nhập / đăng xuất / verify; danh sách ứng dụng mở rộng | `api-plexo.thanhldt.site/admin/v1` | [admin-service](services/admin-service.md) |
| `Caro_Game_Service` | BE (Go) | Game Caro: tham chiếu User, engine trận đấu, bot, hàng chờ / phòng, WebSocket, lịch sử, thống kê | `api-plexo.thanhldt.site/caro-game/v1` | [caro-game-service](services/caro-game-service.md) |
| `Notification_Service` | BE (Go) | Thông báo (chưa có nghiệp vụ) | `api-plexo.thanhldt.site/notification/v1` | [notification-service](services/notification-service.md) |
| `Plexo_UI` | FE (Next.js) | Ứng dụng chính: đăng nhập, đăng ký, danh sách ứng dụng mở rộng | `plexo.thanhldt.site/` | [plexo-ui](services/plexo-ui.md) |
| `Caro_Game_UI` | FE (Next.js) | Giao diện game Caro | `plexo.thanhldt.site/games/caro` | [caro-game-ui](services/caro-game-ui.md) |

`Plexo` public ở tài khoản cá nhân `thanhldt060802`; 5 repo source code private trong GitHub organization `thanhldt-plexo`.

```
              plexo.thanhldt.site (cùng origin)                     api-plexo.thanhldt.site
                ┌───────────────────────────────────────┐      ┌─────────────────────────────────────────────┐
 Người dùng ──▶ │ Traefik                               │      │ Traefik                                     │
                │  /games/caro/* ──▶ Caro_Game_UI :3000 │      │  /admin/*        ──▶ Admin_Service        :8000 │
                │  /*            ──▶ Plexo_UI     :3000 │      │  /caro-game/*    ──▶ Caro_Game_Service    :8000 │
                └───────────────────────────────────────┘      │  /notification/* ──▶ Notification_Service :8000 │
                                                               └─────────────────────────────────────────────┘
       Cookie plexo_session (httpOnly, SameSite=Lax, Domain=thanhldt.site) gửi kèm tới cả FE lẫn API (REST + WebSocket)

   Caro_Game_Service ──(network nội bộ, Bearer token của User)──▶ Admin_Service: verify, lấy thông tin User
   Admin_Service     ──▶ Postgres (plexo_admin)     + Redis (prefix admin:)
   Caro_Game_Service ──▶ Postgres (plexo_caro_game) + Redis (prefix caro:)
```

## 2. Routing

| | Prod (dev: thay `plexo` bằng `plexo-dev`) | Local (chạy trực tiếp, không Traefik) |
|---|---|---|
| Plexo_UI | `plexo.thanhldt.site/` | `http://localhost:3000` |
| Caro_Game_UI | `plexo.thanhldt.site/games/caro` | `http://localhost:3001/games/caro`, nên mở qua `localhost:3000/games/caro` (Plexo_UI chuyển tiếp bằng Next.js `rewrites`) để cùng origin như production |
| Notification_Service | `api-plexo.thanhldt.site/notification` | `http://localhost:8001/notification` |
| Admin_Service | `api-plexo.thanhldt.site/admin` | `http://localhost:8002/admin` |
| Caro_Game_Service | `api-plexo.thanhldt.site/caro-game` | `http://localhost:8003/caro-game` |

- BE: API nghiệp vụ dưới `/<service>/v1/...`; `/<service>/health`, `/<service>/docs` (OpenAPI tự sinh), `/<service>/openapi.json` không có version.
- FE: mọi ứng dụng cùng origin; ứng dụng chính ở root, game ở `/games/<game-name>` (Next.js `basePath`). Chuyển giữa các ứng dụng FE bằng điều hướng thường (thẻ `<a>`), không dùng router nội bộ.

## 3. Môi trường

Domain `thanhldt.site` dùng chung cho mọi dự án cá nhân: mỗi app / môi trường một cặp host `<app>[-<env>].thanhldt.site` (FE) và `api-<app>[-<env>].thanhldt.site` (BE) — luôn 1 cấp vì chứng chỉ miễn phí (Universal SSL) của Cloudflare chỉ phủ `*.thanhldt.site`. Server không có IP công khai: traffic vào qua **Cloudflare Tunnel** (HTTPS do Cloudflare).

```
 Người dùng ──HTTPS──▶ Cloudflare ──Tunnel plexo-<env>──▶ cloudflared ──▶ Traefik ──▶ container của stack
```

| | prod (`plexo-prod`, `/srv/plexo/prod`) | dev (`plexo-dev`, `/srv/plexo/dev`) | local (`plexo-local`) |
|---|---|---|---|
| FE / API | `plexo.thanhldt.site` / `api-plexo.thanhldt.site` | `plexo-dev.thanhldt.site` / `api-plexo-dev.thanhldt.site` | `localhost:3000` / `localhost:800x` |
| Nguồn | Tag `v*` tạo từ `main` | Nhánh `develop` | Code đang sửa |
| Image | `:vX.Y.Z`, `:latest`, `:<sha>` | `:develop-latest`, `:develop-<sha>` | — (`go run`, `pnpm dev`) |
| Triển khai | Thủ công trên server (`docker compose pull && up -d`) | Tự động: job CI trên self-hosted runner `homelab-server-01` | — |
| Cookie phiên | `plexo_session` | `plexo_dev_session` | `plexo_session` |

- Mỗi môi trường là một **stack** (`STACK_NAME=<app>-<env>`) = một bản clone repo `Plexo` với `.env` riêng: Postgres, Redis, Traefik, cloudflared và các service riêng. Traefik không mở port, chỉ nhận container có label `plexo.stack=<STACK_NAME>`; mọi tên container / network / router có tiền tố stack.
- Cookie phiên do API đặt và phải được gửi tới cả FE lẫn API; hai host khác nhánh subdomain nên cookie có `Domain=thanhldt.site`. Phiên prod và dev không lẫn nhau nhờ **tên cookie riêng**; token của môi trường này cũng bị môi trường kia từ chối (mỗi môi trường một Redis).

## 4. Xác thực và đăng nhập liên ứng dụng

- **Token**: 32 byte ngẫu nhiên (opaque) do `Admin_Service` sinh khi đăng nhập. Redis lưu phiên theo SHA-256 của token (`admin:session:<hash>`).
- **Hết hạn**: không dùng quá `session_idle_ttl` (mặc định 7 ngày, gia hạn mỗi lần verify), hoặc quá `session_max_age` (mặc định 30 ngày) kể từ lúc đăng nhập.
- **Vận chuyển**: cookie `httpOnly` dùng chung cho mọi ứng dụng FE (cùng origin) và gửi kèm tới API (cùng site). Service nhận token từ cookie hoặc `Authorization: Bearer` (Server Component của FE, service gọi service).
- **Verify**: `GET /admin/v1/auth/verify` trả đầy đủ thông tin User. Service khác verify mỗi request (và mỗi nước đi / mỗi 60s với WebSocket) bằng client chung `plexo-common/clients/admin`.
- **Đăng xuất**: xóa phiên trong Redis → mọi ứng dụng mất phiên ngay ở request tiếp theo; WebSocket đang mở bị đóng (mã `4401`) chậm nhất ~60 giây.
- **Chưa có phân quyền**: API ghi dành cho quản trị (`extension-apps`) yêu cầu header `X-Admin-Key` (giá trị trong `config.json`).
- **CSRF / WebSocket hijacking**: `SameSite=Lax` + CORS chỉ cho phép origin cấu hình (kèm credentials); WebSocket kiểm tra header `Origin` trước khi upgrade.

```mermaid
sequenceDiagram
  actor U as Người dùng
  participant P as Plexo_UI
  participant C as Caro_Game_UI
  participant A as Admin_Service
  participant G as Caro_Game_Service
  Note over U,G: 1. Mở game khi chưa đăng nhập
  U->>C: GET /games/caro/history
  C-->>U: middleware: chưa có cookie → /login?returnTo=/games/caro/history
  U->>P: Nhập tài khoản
  P->>A: POST /admin/v1/auth/login
  A-->>P: 200 User + Set-Cookie plexo_session
  P-->>U: Chuyển tới returnTo (chỉ chấp nhận đường dẫn tương đối)
  Note over U,G: 2. Vào game với phiên sẵn có
  U->>C: GET /games/caro/history (cookie tự gửi kèm)
  C->>G: [Server] GET /caro-game/v1/me (Bearer token)
  G->>A: GET /admin/v1/auth/verify (Bearer token)
  A-->>G: 200 User
  G-->>C: 200 {user, player, stats} (lần đầu: tạo Player tham chiếu User)
  C-->>U: Trang game ở trạng thái đã đăng nhập
```

## 5. Dữ liệu

Mỗi stack một instance Postgres và một instance Redis, dùng chung cho các service của stack đó; mỗi service một database + user Postgres riêng; Redis dùng chung một ACL user cho cả stack (`user_plexo`), mỗi service một prefix key riêng. Không service nào đọc dữ liệu của service khác: trao đổi qua API.

| Service | Postgres (database / user: bảng) | Redis (ACL user / prefix: nội dung) |
|---|---|---|
| Admin_Service | `plexo_admin` / `user_plexo_admin`: `users`, `extension_apps` | `user_plexo` / `admin:`: phiên đăng nhập |
| Caro_Game_Service | `plexo_caro_game` / `user_plexo_caro_game`: `players` (tham chiếu `user_uuid`), `matches`, `match_moves` | `user_plexo` / `caro:`: trận đang chơi, hàng chờ, phòng |

- ID: UUID v7 sinh trong Go. Migration SQL nằm trong repo của service, tự chạy khi khởi động.
- Dữ liệu tạm của nghiệp vụ realtime (trận đang chơi) chỉ nằm trong Redis; kết thúc mới ghi Postgres. Chi tiết bảng / key: tài liệu của từng service.

## 6. Realtime

- WebSocket do service game phục vụ (ví dụ `wss://api-plexo.thanhldt.site/caro-game/v1/ws`); một kết nối mỗi tab trình duyệt.
- Message JSON `{type, id, payload}` (client → server) / `{type, reply_to, payload}` (server → client).
- Client tự kết nối lại (1s → 10s) rồi đồng bộ trạng thái; đồng hồ lượt chạy phía server.

## 7. Giới hạn hiện tại

- `Caro_Game_Service` chạy **một instance**: khóa trận, hẹn giờ lượt và kết nối WebSocket nằm trong bộ nhớ của instance. Muốn chạy nhiều instance cần khóa / pub-sub qua Redis.
- Biến `NEXT_PUBLIC_*` của FE được gắn vào bundle lúc build, nên image FE gắn với một môi trường: CI build riêng cho dev (`develop`) và prod (tag `v*`), không dùng lại image dev cho prod.
- Chưa có phân quyền; API thống kê chỉ yêu cầu đăng nhập.

Hướng xử lý và các tồn đọng khác: [`backlog.md`](backlog.md).

---

# B. Quy ước

## 8. Chung

- **Cấu hình** không hardcode (host, port, credential, đường dẫn): BE `config/config.json` (không commit) + `config/config.json.example`; FE `.env` (không commit) + `.env.example`; repo `Plexo` chỉ commit file `*.example`.
- **Không commit secret** (key, token, mật khẩu, `.env` thật).
- **Đường dẫn trong tài liệu**: ở `docs/services/<repo>.md` và các quy ước BE / FE, đường dẫn file tính từ **gốc repo đó** (ví dụ `src/lib/api-client.ts` của `Plexo_UI` nằm ở `src/Plexo_UI/src/lib/api-client.ts` trong workspace). Ở `development.md`, `deployment.md`, đường dẫn tính từ gốc repo `Plexo`, nơi `src/` là thư mục chứa các repo source code.
- **Tên field JSON**: snake_case cho request, response, message WebSocket và query param (đồng nhất với cột DB).
- **Kết nối Postgres / Redis** khai báo theo từng trường trong `config.json`, không dùng chuỗi DSN: `database` gồm `host`, `port`, `username`, `password`, `name`, `ssl_mode` (`disable` trong stack — Postgres chỉ ở network nội bộ; `require` / `verify-full` khi dùng database bên ngoài), `auto_migrate`; `redis` gồm `addr`, `username`, `password`, `db`. `plexo-common/database` tự ghép DSN (escape mật khẩu).
- **Tên tài khoản**: Postgres user `user_plexo_<service>` và database `plexo_<service>` theo tên service bỏ hậu tố `_Service` (snake_case), ví dụ `user_plexo_admin` / `plexo_admin`. Redis dùng chung ACL user `user_plexo`; prefix key ngắn theo service (`admin:`, `caro:`).

## 9. Routing, môi trường và hạ tầng

- Mọi service / ứng dụng chạy sau **Traefik**, không expose port ra ngoài.
- **Host**: FE `<app>[-<env>].thanhldt.site`, BE `api-<app>[-<env>].thanhldt.site` (1 cấp). Plexo prod: `plexo` + `api-plexo`; dev: `plexo-dev` + `api-plexo-dev`.
- **Cookie phiên**: `cookie_domain` của Admin_Service = `thanhldt.site`; **tên cookie riêng theo app / môi trường** (`plexo_session` prod, `plexo_dev_session` dev) — khớp `auth.cookie_name` của mọi BE và `SESSION_COOKIE_NAME` của FE.
- **BE**: port **8000** trong container; route `<api-domain>/<service-name>/v1/...` với `<service-name>` = tên repo kebab-case bỏ `_Service` (`/admin`, `/caro-game`, `/notification`); `/health`, `/docs`, `/openapi.json` ở gốc `/<service-name>`. Service gọi nhau qua network nội bộ, không đi qua domain public.
- **FE**: port **3000** trong container; cùng origin, ứng dụng chính ở root, game ở `/games/<game-name>` (Next.js `basePath`).
- **Repo `Plexo`**: `infrastructure/` (Postgres, Redis, Traefik, cloudflared — Traefik / cloudflared thuộc profile `server`), `service/` (compose + config BE), `ui/` (compose FE) — mỗi thư mục một compose project (`<STACK_NAME>-infrastructure|service|ui`), chung network `<STACK_NAME>`.
- **Triển khai**: mỗi môi trường một bản clone repo `Plexo` (`/srv/plexo/prod`, `/srv/plexo/dev`), cấu hình và tài khoản Postgres / Redis tạo bằng `scripts/setup-stack.sh dev|prod` (chạy lại được: đã có thì giữ, thiếu thì tạo); mọi tên theo `STACK_NAME=<app>-<env>`.
- **Local**: chạy trực tiếp từng service (`go run`, `pnpm dev`), Postgres / Redis từ `infrastructure/` của repo `Plexo` (`STACK_NAME=plexo-local`). Port: `Plexo_UI` 3000, `Caro_Game_UI` 3001, `Notification_Service` 8001, `Admin_Service` 8002, `Caro_Game_Service` 8003. `Plexo_UI` chuyển tiếp `/games/*` sang app game (`rewrites`, biến `*_DEV_URL`).

## 10. GitHub và CI/CD

- Không dùng GitHub Environments (private repo trên GitHub Free không có): secrets (`DOCKERHUB_*`, `TELEGRAM_*`) và variables đặt ở **từng repo**; variable theo môi trường có tiền tố `DEV_` / `PROD_`.
- `.github/workflows/release.yaml`, cùng một khuôn ở mọi repo source code:
  - Pull request vào `main` / `develop` → chỉ CI (build, lint, test).
  - Push `develop` → CI + image `:develop-latest`, `:develop-<sha>` (variables `DEV_*`) + CD lên dev bằng self-hosted runner `[self-hosted, homelab-server-01]`: `docker compose pull/up <service>` trong `${DEV_DEPLOY_DIR}/<COMPOSE_DIR>` (`DEV_DEPLOY_DIR=/srv/plexo/dev`; `COMPOSE_DIR` = `service` với BE, `ui` với FE).
  - Push tag `v*` (chỉ tạo từ `main`) → CI + image `:<tag>`, `:latest`, `:<sha>` (variables `PROD_*`). **Không CD prod**: trên server tự `docker compose pull && up -d`.
  - Push `main` → không build image (chỉ `notification.yaml` báo commit). Không tạo tag từ `develop`.
  - FE nhận `NEXT_PUBLIC_*` qua build-arg từ Variables `DEV_NEXT_PUBLIC_*` / `PROD_NEXT_PUBLIC_*` (Dockerfile báo lỗi nếu thiếu).
- Image Docker Hub: `<DOCKERHUB_USERNAME>/personal-project-plexo-<repo snake_case>` (ví dụ `personal-project-plexo-admin_service`).

## 11. Dữ liệu

- **PostgreSQL**: một instance mỗi stack; **mỗi service một database + user riêng** (user là owner, chỉ có quyền trên database của mình).
- **Redis**: một instance mỗi stack; **một ACL user dùng chung** (`user_plexo`, quyền `~* &* +@all -@dangerous`) — service đặc biệt có thể khai báo `redis.username` riêng. Mỗi service **bắt buộc dùng prefix key riêng** (`<prefix>:`); Redis không chặn truy cập chéo nên đây là quy ước trong code.
- **Khai báo tài khoản**: khối `database` / `redis` trong `config.json.<env>.example` của service là nguồn sự thật; `scripts/setup-stack.sh` đọc các khối này để tạo user / database Postgres và ACL user Redis (`infrastructure/redis/users.acl`, không commit). Không có file SQL / ACL mẫu riêng.
- **Secret trong file mẫu**: ghi `change-me` (không bao giờ ghi giá trị thật); `setup-stack.sh` điền và lưu ở `scripts/.secrets/<env>.env` (không commit) để tạo lại config mà giữ nguyên secret.
- Không service nào đọc database / key của service khác — trao đổi qua API.
- Migration bằng code (`bun/migrate`), nằm trong repo của service.

## 12. Xác thực

- Token **opaque tự generate**; payload phiên lưu trong Redis của `Admin_Service` (key theo hash của token, hết hạn bằng TTL).
- Token nằm trong **cookie `httpOnly` dùng chung** giữa các ứng dụng FE.
- Service nhận token từ `Authorization: Bearer <token>` hoặc cookie. Middleware chung `plexo-common/auth`: `RequireSession(cfg, verifier)` cho API cần đăng nhập, `RequireAdminKey(cfg)` cho API quản trị; lấy User / token trong handler bằng `auth.UserFrom(ctx)` / `auth.TokenFrom(ctx)`.
- Chưa có phân quyền: API ghi dành cho quản trị yêu cầu header **`X-Admin-Key`** (giá trị trong `config.json` của service). Sau này thay bằng tính năng quản lý API key riêng.

## 13. Backend (Go)

**Nền tảng**

- **Go 1.26** — đồng nhất giữa `go.mod` (directive `go 1.26.x`, cả service lẫn `common/`), `Dockerfile` (`golang:1.26-alpine`) và CI (`actions/setup-go`, `go-version: "1.26.x"`). Khi Go ra bản mới, giữ BE ở một trong hai bản Go còn được hỗ trợ.
- **Module name**: tên repo dạng kebab-case (`Notification_Service` → `notification-service`).
- **API**: Huma v2 (adapter `humago`, `ServeMux` chuẩn), đường dẫn kiểu REST. Thành công trả thẳng resource; danh sách phân trang `{"items", "page", "page_size", "total"}`; lỗi RFC 9457 (`application/problem+json`) kèm field `code` (`<NGHIỆP_VỤ>_<LỖI>`), lỗi 5xx không trả chi tiết nội bộ.
- **ORM**: bun. **Logging**: `log/slog` (JSON, mỗi request có `X-Request-ID`).
- **ID**: UUID v7 sinh trong Go bằng `uuid.NewV7()` khi tạo bản ghi; cột `uuid` (khóa chính) không có default.
- **Thư viện đã duyệt**: `github.com/coder/websocket`, `github.com/redis/go-redis/v9`, `golang.org/x/crypto/bcrypt`, `github.com/google/uuid` (cùng các thư viện nền đang dùng trong `common/`). Thêm thư viện khác phải hỏi trước.
- **Lint / test**: `golangci-lint`; test dùng package `testing` chuẩn.
- **Version thư viện**: `go get -u ./...` + `go mod tidy` (làm ở `common/` trước rồi đồng bộ); directive `go` chỉ trong 1.26.x — thư viện nào đòi Go mới hơn thì giữ bản cũ.
- **Migration**: cặp `migrations/<yyyyMMddHHmmss>_<tên>.up.sql` / `.down.sql`, tự chạy khi khởi động nếu `database.auto_migrate = true`.
- **Docker**: build `golang:1.26-alpine`, runtime `alpine:3.23`; config mount vào `/app/config`, log vào `/app/tmp`.

**Code dùng chung `common/`**

- Thư mục `common/` ở gốc mỗi service là module Go riêng `plexo-common`, nối bằng `replace plexo-common => ./common` trong `go.mod`; **nội dung giống hệt ở mọi service**, không import `internal/`. Sửa ở một service thì copy sang **tất cả** service và kiểm tra bằng `diff -r`. Sau này tách thành repository common chỉ cần đổi `replace`.
- Gồm: `apperror` (lỗi RFC 9457), `auth` (token, `RequireSession`, `RequireAdminKey`), `clients/admin` (gọi Admin_Service, cũng là `Verifier`), `config` (viper), `database` (bun + migration), `httpserver` (Huma, middleware request id / log / recover / CORS, `/health`, `/docs`, `HandleRaw`), `logger`, `pagination`, `redisx`, `repository` (`Repository[T]`, `ErrNotFound`, `ErrUniqueViolation`) + `repository/db` (`Base[T]`), `runner`, `ws` (`OriginPatterns`).

**Cấu trúc service — chia theo tầng**

```
cmd/server/            # Entry: đọc config → logger → app.New → app.Run (tắt graceful khi SIGINT/SIGTERM)
config/                # config.json.example
common/                # plexo-common (giống hệt mọi service)
internal/app/          # Wiring: repository → service → api (inject qua constructor, phụ thuộc interface)
internal/config/       # Struct config của service
internal/model/        # Model (bun, payload Redis…)
internal/dto/          # Input / output Huma + hàm chuyển model → response
internal/service/      # Nghiệp vụ: i<tên>.go (interface) + <tên>.go (triển khai) + errors.go (lỗi nghiệp vụ) + *_test.go
internal/repository/   # i<tên>.go (interface) + db/ (Postgres – bun) · redis/ · es/ … (mỗi công nghệ một thư mục)
internal/api/v1/       # Handler API v1 (thêm v2/ song song khi cần)
internal/<domain>/     # (tùy chọn) logic thuần không IO của domain, ví dụ internal/caro/ (luật, bot) + test riêng
migrations/            # SQL, bun/migrate
```

- **Hướng phụ thuộc**: `api` → `service` (interface) → `repository` (interface) ← `repository/db|redis|…`. `service` không import bun / Redis. Handler không chứa nghiệp vụ.
- **Inject qua constructor** (`NewXxxService(repo …) XxxService`), mọi thứ nối trong `internal/app/app.go`.
- **Repository generic**: interface nhúng `plexo-common/repository.Repository[T]` (Create, GetByUUID, Update, DeleteByUUID, List) rồi thêm hàm đặc thù; triển khai bun nhúng `plexo-common/repository/db.Base[T]`. Repository trả `ErrNotFound` / `ErrUniqueViolation`; service đổi sang lỗi nghiệp vụ trong `service/errors.go`.
- **Test nghiệp vụ** ở `service/*_test.go` với fake repository / fake service (không cần database).
- Gọi `Admin_Service` từ service khác qua `plexo-common/clients/admin`, truyền token của User đang đăng nhập.
- Endpoint không qua Huma (WebSocket) đăng ký bằng `httpserver.Server.HandleRaw`; kiểm tra `Origin` bằng `plexo-common/ws.OriginPatterns`.

**Kiểm tra code** (trước khi báo xong):

```bash
go build ./... && go vet ./... && go test ./... && golangci-lint run ./...
cd common && go vet ./... && go test ./... && golangci-lint run --config ../.golangci.yml ./...
```

## 14. Frontend (Next.js)

**Công nghệ** (không thêm thư viện ngoài danh sách khi chưa hỏi):

- Next.js 15 (App Router, thư mục `src/`, `output: "standalone"`), React 19, TypeScript strict.
- Tailwind CSS 3 + `tailwind-merge` + `clsx`, icon `lucide-react`, `next-themes` (dark mode).
- `@tanstack/react-query` v5; `formik` + `yup`; `next-intl` (`vi`, `en`; locale lưu ở cookie `NEXT_LOCALE`, **không** gắn vào URL, mặc định `vi`).
- Realtime: API `WebSocket` có sẵn của trình duyệt.
- **pnpm 12**: version dependency theo khoảng (`^`), tôn trọng `minimumReleaseAge` mặc định (không thêm ngoại lệ); script build của dependency phải được duyệt trong `pnpm-workspace.yaml` (`allowBuilds`). ESLint 9 (flat config) + Prettier (`prettier-plugin-tailwindcss`).

**Kiến trúc: Atomic Design**

```
messages/               # vi.json, en.json — mọi text trên UI
src/
  app/                  # Route (App Router) theo route group: (public), (dashboard), (game)…; page.tsx thật mỏng
    layout.tsx  Providers.tsx   # Provider gốc (ThemeProvider, QueryClientProvider…)
  components/           # UI dùng chung: atoms/ molecules/ organisms/ templates/ (mỗi tầng có index.ts)
  features/<tinh-nang>/ # api.ts  queries.ts  types.ts  schemas.ts (yup)  server.ts (chỉ phía server)  hooks/  components/
  lib/                  # API client, utils (cn), constants, i18n, query client, realtime/
  hooks/                # Hook dùng chung
  types/                # Type dùng chung
  middleware.ts         # (ứng dụng mở rộng) chưa có cookie → đăng nhập ở Plexo_UI
```

| Tầng | Nội dung |
|---|---|
| `atoms/` | Phần tử nhỏ nhất: Button, Input, Label, Spinner… |
| `molecules/` | Ghép từ atoms, một chức năng nhỏ: FormField, Pagination… |
| `organisms/` | Khối UI hoàn chỉnh: Header, Modal, danh sách… |
| `templates/` | Bố cục trang, nhận dữ liệu qua props |

- Tầng dưới **không import** tầng trên; component trong `components/` **chỉ nhận props** (không gọi API, không import `features/` / `app/`) — ESLint kiểm tra tự động (`no-restricted-imports` trong `eslint.config.mjs`).
- Không tạo thư mục component song song (`components/ui`, `components/common`, `shared/`…). Component riêng của một tính năng nằm trong `features/<tinh-nang>/components/`.
- Mỗi loại phần dùng chung chỉ có **một** nơi: `src/lib/`, `src/hooks/`, `src/types/`.
- Component trùng nhau giữa các repo FE được chấp nhận (chưa có package UI chung).

**Quy ước code**

- File component PascalCase, mỗi component một file; hook `useXxx`. Chỉ `"use client"` khi thật sự cần; ưu tiên Server Component.
- Không hardcode text (dùng `next-intl`); form schema `yup` có message là key i18n trong `validation`.
- Gọi API qua `apiRequest` (`src/lib/api-client.ts`): trình duyệt dùng cookie (`credentials: "include"`), server truyền `token`; lỗi ném `ApiError` có `code` — dịch qua `useErrorMessage` (key trong `errors`).
- Điều hướng sang app FE khác dùng thẻ `<a>` / `window.location`, không dùng `next/link`; `returnTo` luôn qua `safeReturnTo` (chỉ đường dẫn tương đối).
- Ứng dụng mở rộng không có trang đăng nhập riêng: `middleware.ts` (chưa có cookie) và layout (phiên hết hạn) chuyển sang `Plexo_UI` `/login?returnTo=<basePath + đường dẫn hiện tại>`.
- Đếm ngược theo mốc thời gian server gửi dùng chung `src/hooks/useCountdown`.
- Realtime qua `src/lib/realtime` (`GameSocket` tự kết nối lại + `RealtimeProvider`, một kết nối mỗi tab); logic nghiệp vụ ở hook trong `features/<tính năng>/hooks`.
- Responsive từ mobile; mọi màn hình có trạng thái loading / empty / error.

**Kiểm tra code** (trước khi báo xong):

```bash
pnpm typecheck && pnpm lint && pnpm format:check && pnpm build
```
