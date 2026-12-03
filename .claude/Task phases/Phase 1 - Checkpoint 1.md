# PHASE 1 — Checkpoint 1: Thiết kế

> **Lưu trữ** — ảnh chụp tại thời điểm Phase 1, không cập nhật theo thay đổi sau này (tham chiếu tới `CLAUDE.md` mục 6, `Plexo/README.md`, `Plexo/infrastructure`… là bố cục cũ). Tài liệu hiện hành: `docs/` — kiến trúc và quy ước ở `docs/architecture.md` (quy ước: phần B), chạy local `docs/development.md`, triển khai `docs/deployment.md`; khi mâu thuẫn, `docs/` thắng.

> Tài liệu thiết kế cho `Phase 1.md` — **đã duyệt ngày 2026-11-20**. Đọc kèm `.claude/CLAUDE.md` (mục 6 — các quy ước đã chốt).

---

## 0. Tóm tắt quyết định & điểm lệch so với `Phase 1.md`

Các quyết định đã chốt trong trao đổi (chi tiết ở `CLAUDE.md` mục 6). Những điểm **thay đổi so với spec gốc**:

| Spec `Phase 1.md` | Quyết định | Lý do |
|---|---|---|
| 5.2 — BE cấu hình bằng biến môi trường | BE dùng `config/config.json` + `config.json.example` | Chốt ở A2. FE vẫn dùng `.env`. |
| 4.2 — Truyền đăng nhập giữa hai app khác origin (mã dùng một lần) | Hai FE **cùng origin**, dùng chung cookie `httpOnly` → không cần mã dùng một lần | Routing theo path (mục 6). |
| 3.1 — `/verify`, `/get-user-by-id` | `GET /admin/v1/auth/verify`, `GET /admin/v1/users/{uuid}`, thêm `GET /admin/v1/users?uuids=` | Đặt tên kiểu REST (A5). |
| 8 — "Chạy toàn hệ thống bằng một lệnh" | Chạy trực tiếp từng thành phần theo README; Postgres/Redis từ `Plexo/infrastructure` | Chốt ở A6. |
| 9.5 — Danh sách ứng dụng | Resource `extension-apps` lưu trong DB của `Admin_Service` | Chốt ở C5. |
| — | Thêm **Redis**: phiên đăng nhập (Admin), trạng thái trận / hàng chờ (Caro) | Chốt ở B2, B8. |
| 5.1 — "mọi service hiện tại" | `Notification_Service` refactor theo kiến trúc chung | Chốt ở A3. |

---

## 1. Kiến trúc tổng thể

```
                         plexo.com (cùng origin)                         api.plexo.com
                ┌───────────────────────────────────────┐      ┌──────────────────────────────┐
 Người dùng ──▶ │ Traefik                               │      │ Traefik                      │
                │  /games/caro/* ──▶ Caro_Game_UI :3000 │      │  /admin/*     ──▶ Admin_Service      :8000
                │  /*            ──▶ Plexo_UI     :3000 │      │  /caro-game/* ──▶ Caro_Game_Service  :8000
                └───────────────────────────────────────┘      │  /notification/* ─▶ Notification_Service :8000
                                                               └──────────────────────────────┘
                 Cookie plexo_session (httpOnly, Domain=.plexo.com) gửi kèm tới cả hai domain

   Caro_Game_Service ──(network nội bộ)──▶ Admin_Service  : verify token, lấy User
   Admin_Service     ──▶ Postgres (db: plexo_admin)     + Redis (prefix admin:)
   Caro_Game_Service ──▶ Postgres (db: plexo_caro_game) + Redis (prefix caro:)
```

### 1.1 Port chạy local

Chạy trực tiếp, không qua Traefik:

| Thành phần | URL local |
|---|---|
| `Plexo_UI` | `http://localhost:3000` |
| `Caro_Game_UI` | `http://localhost:3001/games/caro` |
| `Notification_Service` | `http://localhost:8001/notification` |
| `Admin_Service` | `http://localhost:8002/admin` |
| `Caro_Game_Service` | `http://localhost:8003/caro-game` |
| Postgres / Redis | `localhost:5432` / `localhost:6379` (từ `Plexo/infrastructure`) |

- Cookie trên `localhost` **không phân biệt port**, nên cookie do `Admin_Service` (`:8002`) đặt sẽ được gửi tới cả `:3000`, `:3001`, `:8003` → luồng đăng nhập liên ứng dụng hoạt động y như production.
- Ở local, `Plexo_UI` dùng `rewrites` của Next.js (pattern "multi-zones") để chuyển tiếp `/games/caro/*` sang `Caro_Game_UI` (`:3001`) khi biến `CARO_GAME_UI_DEV_URL` được đặt. Nhờ vậy ở local người dùng chỉ thao tác trên `localhost:3000`, giống hệt production. Trên production biến này để trống, Traefik lo routing.

---

## 2. Cấu trúc project Go chung

> Cập nhật 2026-11-20: đổi từ chia theo module nghiệp vụ sang **chia theo tầng** (đã duyệt).

### 2.1 Nguyên tắc

- **Một cây thư mục cho mọi service**, chia theo tầng trong `internal/`: `model/`, `dto/`, `service/`, `repository/`, `api/v1/`. Thành phần nào không dùng thì không có.
- **Hướng phụ thuộc**: `api` → `service` (interface) → `repository` (interface) ← `repository/db` (bun) · `repository/redis` · `repository/es`…
  - `service/i<tên>.go` và `repository/i<tên>.go` khai báo interface; file cùng tên không có tiền tố `i` (hoặc thư mục con theo công nghệ với repository) là triển khai.
  - Mọi phụ thuộc inject qua constructor trong `internal/app/app.go`.
- **Repository generic** trong `common/repository`: interface `Repository[T]` (Create, GetByUUID, Update, DeleteByUUID, List) và `db.Base[T]` triển khai bằng bun. Interface repository cụ thể nhúng `Repository[T]` rồi thêm hàm đặc thù.
- **`common/`**: code hạ tầng dùng chung, **giống hệt nhau ở mọi service**, không import `internal/`. Là module Go riêng `plexo-common`, nối vào service bằng `replace plexo-common => ./common` — khi tách repository common chỉ cần đổi `replace`.
- **`internal/caro/`** (riêng Caro): domain thuần — bàn cờ, luật, bot — không IO, test độc lập.
- **API có phiên bản**: handler trong `api/v1/` đăng ký dưới `<base_path>/v1`; `/health`, `/docs`, `/openapi.json` ở gốc `<base_path>`.

### 2.2 Cây thư mục mẫu (`Caro_Game_Service`)

```
Caro_Game_Service/
├── cmd/server/main.go           # Entry: đọc config → logger → app.New → app.Run (graceful shutdown)
├── config/config.json.example   # config.json thật không commit
├── common/                      # ── GIỐNG HỆT ở mọi service ──
│   ├── apperror/  auth/  config/  database/  httpserver/  logger/
│   ├── pagination/  redisx/  runner/  ws/
│   └── repository/              # Repository[T] + ErrNotFound / ErrUniqueViolation
│       └── db/                  # Base[T] (bun)
├── internal/
│   ├── app/app.go               # Wiring: repository → service → api
│   ├── config/config.go
│   ├── caro/                    # Domain thuần, không IO: board.go, rule.go, bot/ (+ test)
│   ├── model/                   # player.go, match.go, match_move.go, match_state.go (Redis)
│   ├── dto/                     # player.go, match.go, stats.go, realtime.go (message WS)
│   ├── service/                 # iplayer.go + player.go, imatch.go + match.go, imatchmaking.go + matchmaking.go,
│   │                            # ihistory.go + history.go, istats.go + stats.go, errors.go, *_test.go
│   ├── repository/              # iplayer.go, imatch.go, istats.go, imatch_state.go, iqueue.go
│   │   ├── db/                  #   player.go, match.go, stats.go (Postgres – bun)
│   │   └── redis/               #   match_state.go, queue.go, room.go
│   └── api/v1/                  # v1.go, player.go (/me), match.go (lịch sử), stats.go, realtime.go (WebSocket)
├── migrations/                  # *.up.sql / *.down.sql + migrations.go (embed)
├── .golangci.yml  .gitignore  Dockerfile  go.mod  README.md
```

### 2.3 Các service khác

```
Admin_Service/internal/
├── app/  config/
├── model/        user.go  extension_app.go  session.go
├── dto/          auth.go  user.go  extension_app.go
├── service/      iauth.go auth.go  iuser.go user.go  iextension_app.go extension_app.go  password.go  errors.go  *_test.go
├── repository/   iuser.go  iextension_app.go  isession.go
│   ├── db/       user.go  extension_app.go
│   └── redis/    session.go
└── api/v1/       v1.go  auth.go  user.go  extension_app.go

Notification_Service/internal/   # Chưa có nghiệp vụ → chỉ app/ + config/ (HTTP server + /health)
```

- Trong `Admin_Service`, middleware `common/auth` dùng `Verifier` là chính `service.AuthService` (verify tại chỗ); ở các service khác `Verifier` là client gọi `Admin_Service`.

### 2.4 `config.json` (khung chung)

```json
{
  "app":      { "name": "caro-game-service", "env": "local" },
  "http":     { "port": 8003, "base_path": "/caro-game", "cors_allowed_origins": ["http://localhost:3000", "http://localhost:3001"] },
  "log":      { "level": "info", "format": "json", "file": "" },
  "database": { "dsn": "postgres://caro_game:***@localhost:5432/plexo_caro_game?sslmode=disable", "auto_migrate": true },
  "redis":    { "addr": "localhost:6379", "username": "caro", "password": "***", "db": 0 },
  "auth":     { "cookie_name": "plexo_session", "admin_api_key": "***" },
  "services": { "admin": { "base_url": "http://localhost:8002/admin", "timeout": "3s" } }
}
```

- Mục nào service không dùng thì bỏ (ví dụ `Notification_Service` không có `database`, `redis`).
- Phần riêng: `Admin_Service` có thêm `auth.cookie_domain`, `auth.cookie_secure`, `auth.session_idle_ttl`, `auth.session_max_age`, `seed.dev_users`; `Caro_Game_Service` có thêm `auth.cookie_name`, `services.admin` (`base_url`, `timeout`) và `game` (`board_size`, `win_length`, `block_both_ends`, `turn_timeout`, `state_ttl`; bước 6 thêm `room_ttl`).
- `log.file`: nếu đặt (ví dụ `/app/tmp/console.log`) thì ghi thêm ra file — giữ tương thích với volume `tmp` đang mount trong compose.
- `database.auto_migrate: true` → chạy migration khi khởi động.

### 2.5 Format API

- JSON field (request, response, message WebSocket, query param) và cột DB đều dùng **snake_case** (đã chốt).
- ID: UUID v7 sinh trong Go bằng `uuid.NewV7()` (`github.com/google/uuid`) khi tạo bản ghi; cột `uuid` ở DB không có default.
- Thời gian: RFC 3339, UTC.
- Thành công: trả thẳng resource. Danh sách có phân trang:
  ```json
  { "items": [], "page": 1, "page_size": 20, "total": 0 }
  ```
  Query: `?page=1&page_size=20` (tối đa 100).
- Lỗi (RFC 9457, `Content-Type: application/problem+json`):
  ```json
  {
    "status": 401,
    "title": "Unauthorized",
    "detail": "Invalid username or password",
    "code": "AUTH_INVALID_CREDENTIALS",
    "errors": [{ "location": "body.username", "message": "..." }]
  }
  ```

**Mã lỗi chung** (`common/apperror`):

| Code | HTTP |
|---|---|
| `VALIDATION_FAILED` | 422 |
| `AUTH_UNAUTHENTICATED` | 401 |
| `AUTH_INVALID_ADMIN_KEY` | 403 |
| `NOT_FOUND` | 404 |
| `CONFLICT` | 409 |
| `UPSTREAM_UNAVAILABLE` | 503 (gọi service khác lỗi / timeout) |
| `INTERNAL_ERROR` | 500 |

Mã lỗi nghiệp vụ theo dạng `<MODULE>_<LỖI>`, liệt kê ở mục 5.

### 2.6 Dockerfile chung

- Build: `golang:1.24-alpine`, `go mod download` (thay `go get .`), `CGO_ENABLED=0 go build ./cmd/server`.
- Runtime: `alpine` (thay `golang` image → nhẹ hơn), giữ `tzdata` + `TZ=Asia/Ho_Chi_Minh`, `EXPOSE 8000`, thư mục `/app/config` và `/app/tmp`.
- CI (`release.yaml`): đổi `go get .` → `go mod download`, thêm bước `golangci-lint`.

---

## 3. Dữ liệu

### 3.1 Lựa chọn

- **PostgreSQL 18**: quan hệ rõ ràng (user, trận, nước đi), truy vấn thống kê bằng SQL.
- **Redis 8**: phiên đăng nhập (TTL tự nhiên), trạng thái trận đang chơi, hàng chờ, phòng chờ.
  - Bật AOF để restart Redis không làm mất phiên đăng nhập / trận đang chơi.

### 3.2 Bố trí trong `Plexo/infrastructure`

- Thêm `plexo-postgres` và `plexo-redis` vào `infrastructure/docker-compose.yaml`, mở port cho local.
- `infrastructure/postgres/init/*.sql`: tạo database + user cho từng service (file thật chứa mật khẩu → không commit; commit file `.example`).
- `infrastructure/redis/users.acl`: ACL user cho từng service (không commit; commit `.example`):
  ```
  user admin on >*** ~admin:* +@all -@dangerous
  user caro  on >*** ~caro:*  +@all -@dangerous
  ```

| Service | Postgres database / user | Redis user / prefix |
|---|---|---|
| `Admin_Service` | `plexo_admin` / `admin` | `admin` / `admin:` |
| `Caro_Game_Service` | `plexo_caro_game` / `caro_game` | `caro` / `caro:` |

### 3.3 Schema `Admin_Service` (`plexo_admin`)

```sql
CREATE TABLE users (
  uuid          uuid PRIMARY KEY,
  username      varchar(32)  NOT NULL UNIQUE,     -- lưu chữ thường, [a-z0-9_], 3–32 ký tự
  display_name  varchar(64)  NOT NULL,
  password_hash text         NOT NULL,            -- bcrypt
  created_at    timestamptz  NOT NULL DEFAULT now(),
  updated_at    timestamptz  NOT NULL DEFAULT now()
);

CREATE TABLE extension_apps (
  uuid        uuid PRIMARY KEY,
  code        varchar(64)  NOT NULL UNIQUE,       -- ví dụ "caro"
  name        jsonb        NOT NULL,              -- {"vi": "Cờ Caro", "en": "Caro"}
  description jsonb        NOT NULL DEFAULT '{}', -- {"vi": "...", "en": "..."}
  path        varchar(255) NOT NULL,              -- đường dẫn trên domain FE, ví dụ "/games/caro"
  icon_url    text,
  sort_order  integer      NOT NULL DEFAULT 0,
  is_active   boolean      NOT NULL DEFAULT true,
  created_at  timestamptz  NOT NULL DEFAULT now(),
  updated_at  timestamptz  NOT NULL DEFAULT now()
);
```

- Migration seed: ứng dụng `caro` (`path = /games/caro`).
- Seed dev: danh sách User trong config `seed.dev_users` (mặc định `player1`, `player2` để thử chơi online), tạo khi khởi động nếu chưa có; để trống ở production.

**Redis (`admin:`)**

| Key | Kiểu | Nội dung | TTL |
|---|---|---|---|
| `admin:session:<sha256(token)>` | string (JSON) | `{user_uuid, created_at, user_agent, ip}` | min(`session_idle_ttl` — mặc định 7 ngày, gia hạn khi verify; thời gian còn lại tới `session_max_age` — mặc định 30 ngày) |
| `admin:user_sessions:<user_uuid>` | set | các `sha256(token)` của user | theo phiên dài nhất |

- Lưu **hash** của token làm key → lộ dữ liệu Redis không lộ token.
- `user_sessions` phục vụ "đăng xuất mọi thiết bị" sau này.

### 3.4 Schema `Caro_Game_Service` (`plexo_caro_game`)

```sql
CREATE TABLE players (
  uuid       uuid PRIMARY KEY,
  user_uuid  uuid        NOT NULL UNIQUE,         -- tham chiếu Admin_Service
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE matches (
  uuid          uuid PRIMARY KEY,
  mode          varchar(8)  NOT NULL CHECK (mode IN ('pvp', 'bot')),
  board_size    smallint    NOT NULL,
  win_length    smallint    NOT NULL,
  player_x_uuid uuid REFERENCES players(uuid),    -- NULL nếu là bot
  player_o_uuid uuid REFERENCES players(uuid),    -- NULL nếu là bot
  bot_level     varchar(16),                      -- NULL nếu pvp
  result        varchar(8)  NOT NULL CHECK (result IN ('x_win', 'o_win', 'draw')),
  end_reason    varchar(16) NOT NULL CHECK (end_reason IN ('five_in_row', 'timeout', 'resign', 'board_full')),
  winning_line  jsonb,                            -- [{"x":1,"y":2}, ...]
  move_count    integer     NOT NULL,
  started_at    timestamptz NOT NULL,
  ended_at      timestamptz NOT NULL
);
CREATE INDEX ON matches (player_x_uuid, ended_at DESC);
CREATE INDEX ON matches (player_o_uuid, ended_at DESC);
CREATE INDEX ON matches (ended_at);

CREATE TABLE match_moves (
  match_uuid uuid        NOT NULL REFERENCES matches(uuid) ON DELETE CASCADE,
  seq        integer     NOT NULL,                -- 1, 2, 3...
  x          smallint    NOT NULL,
  y          smallint    NOT NULL,
  symbol     char(1)     NOT NULL CHECK (symbol IN ('X', 'O')),
  played_at  timestamptz NOT NULL,
  PRIMARY KEY (match_uuid, seq)
);
```

**Redis (`caro:`)** — chỉ dữ liệu của trận **đang chơi**; Postgres chỉ ghi khi trận kết thúc.

| Key | Kiểu | Nội dung | TTL |
|---|---|---|---|
| `caro:match:<match_uuid>` | string (JSON) | `{mode, players, moves[], turn, turn_deadline, version, status}` | 2 giờ |
| `caro:matches:active` | set | các `match_uuid` đang chơi (khôi phục timer khi restart) | — |
| `caro:user_match:<user_uuid>` | string | `match_uuid` đang chơi của user | 2 giờ |
| `caro:queue` | sorted set | `user_uuid`, score = thời điểm vào hàng chờ | — |
| `caro:queue_entry:<user_uuid>` | string (JSON) | `{user_uuid, display_name, joined_at}` | — |
| `caro:room:<code>` | string (JSON) | `{code, host_user_uuid, host_display_name, created_at, expires_at}` | `room_ttl` (5 phút) |
| `caro:user_room:<user_uuid>` | string | mã phòng User đang làm chủ | `room_ttl` |

---

## 4. Xác thực & các luồng nghiệp vụ

### 4.1 Thiết kế token / phiên

- Token: 32 byte ngẫu nhiên (`crypto/rand`), mã hóa base64url. Không chứa thông tin, chỉ là khóa tra phiên trong Redis.
- Cookie do `Admin_Service` đặt khi login:
  - Tên `plexo_session`, `HttpOnly`, `SameSite=Lax`, `Path=/`.
  - `Secure` và `Domain=.plexo.com` trên production (từ config); để trống ở local (cookie gắn với `localhost`).
- Service nhận token từ **cookie** hoặc header **`Authorization: Bearer <token>`** (dùng khi service gọi service, khi FE render phía server, hoặc Postman).
- Chống CSRF: `SameSite=Lax` + CORS chỉ cho phép đúng các origin trong config (kèm `credentials`) + API ghi chỉ nhận `application/json`.
- `returnTo` khi chuyển hướng đăng nhập chỉ chấp nhận **đường dẫn tương đối** (bắt đầu bằng `/`, không bắt đầu bằng `//`) → chống open redirect.

### 4.2 Luồng 1 — Đăng nhập tại `Plexo_UI`

```mermaid
sequenceDiagram
  actor U as Người dùng
  participant P as Plexo_UI
  participant A as Admin_Service
  participant DB as Postgres (admin)
  participant R as Redis
  U->>P: Mở /login, nhập username + password
  P->>A: POST /admin/v1/auth/login {username, password} (credentials: include)
  A->>DB: Tìm user theo username
  A->>A: So sánh bcrypt
  A->>R: SET admin:session:<sha256(token)> EX session_ttl
  A-->>P: 200 User + Set-Cookie: plexo_session=<token>
  P->>U: Chuyển tới returnTo (nếu hợp lệ) hoặc /
```

### 4.3 Luồng 2 & 4 — Từ `Plexo_UI` sang Caro, lần đầu vào game

```mermaid
sequenceDiagram
  actor U as Người dùng
  participant P as Plexo_UI
  participant C as Caro_Game_UI
  participant G as Caro_Game_Service
  participant A as Admin_Service
  participant GDB as Postgres (caro)
  U->>P: Bấm "Caro" trong danh sách ứng dụng (path /games/caro)
  P->>C: Điều hướng cùng origin, cookie tự gửi kèm
  C->>G: [Server Component] GET /caro-game/v1/me (Authorization: Bearer token lấy từ cookie)
  G->>A: GET /admin/v1/auth/verify (Bearer token)
  A-->>G: 200 User (đầy đủ)
  G->>GDB: INSERT INTO players(user_uuid) ON CONFLICT DO NOTHING
  G-->>C: 200 {user, player, stats}
  C-->>U: Hiển thị sảnh game ở trạng thái đã đăng nhập
```

### 4.4 Luồng 3 — Vào `Caro_Game_UI` khi chưa đăng nhập

```mermaid
sequenceDiagram
  actor U as Người dùng
  participant C as Caro_Game_UI
  participant G as Caro_Game_Service
  participant P as Plexo_UI
  U->>C: GET /games/caro/history
  C->>G: [Server Component] GET /caro-game/v1/me
  G-->>C: 401 AUTH_UNAUTHENTICATED
  C-->>U: Redirect {PLEXO_UI_URL}/login?returnTo=/games/caro/history
  U->>P: Đăng nhập (Luồng 1)
  P-->>U: Redirect /games/caro/history
  U->>C: GET /games/caro/history (đã có cookie) → Luồng 2
```

### 4.5 Luồng 5 — Chơi online

```mermaid
sequenceDiagram
  actor X as Người chơi 1
  actor O as Người chơi 2
  participant G as Caro_Game_Service
  participant A as Admin_Service
  participant R as Redis
  participant GDB as Postgres (caro)
  X->>G: WebSocket /caro-game/v1/ws (cookie)
  G->>A: verify
  G-->>X: session.ready {active_match_uuid: null}
  X->>G: queue.join
  G->>R: ZADD caro:queue
  O->>G: WebSocket + queue.join
  G->>R: Lấy 2 người đầu hàng chờ, tạo caro:match:<id>
  G-->>X: match.started {you: "X"}
  G-->>O: match.started {you: "O"}
  loop Đến khi có kết quả
    X->>G: match.move {match_uuid, seq, x, y}
    G->>R: Kiểm tra lượt / ô / seq, ghi nước đi, đặt deadline lượt mới
    G-->>X: match.moved
    G-->>O: match.moved
  end
  G->>GDB: INSERT matches + match_moves (1 transaction)
  G->>R: Xóa trạng thái trận
  G-->>X: match.ended {result, reason, winning_line}
  G-->>O: match.ended
```

- **Phòng bằng mã**: `room.create` → `room.created {code}` (6 ký tự); người thứ hai `room.join {code}` → tạo trận như trên.
- Người đi trước (`X`) chọn ngẫu nhiên ở chế độ online.
- Nếu ghi Postgres lỗi: giữ trạng thái trong Redis với cờ `persist_pending`, thử lại nền; vẫn gửi `match.ended` cho người chơi.

### 4.6 Luồng 6 — Chơi với bot

```mermaid
sequenceDiagram
  actor X as Người chơi
  participant G as Caro_Game_Service
  participant B as Bot (trong service)
  participant R as Redis
  participant GDB as Postgres (caro)
  X->>G: bot.start {level: "normal"}
  G->>R: Tạo caro:match:<id> (người chơi là X, đi trước)
  G-->>X: match.started {you: "X"}
  loop Đến khi có kết quả
    X->>G: match.move
    G-->>X: match.moved (nước người chơi)
    G->>B: NextMove(board, "O")
    G-->>X: match.moved (nước bot)
  end
  G->>GDB: Lưu trận
  G-->>X: match.ended
```

### 4.7 Luồng 7 — Đăng xuất

```mermaid
sequenceDiagram
  actor U as Người dùng
  participant P as Plexo_UI / Caro_Game_UI
  participant A as Admin_Service
  participant R as Redis
  participant G as Caro_Game_Service
  U->>P: Bấm Đăng xuất
  P->>A: POST /admin/v1/auth/logout (cookie)
  A->>R: DEL admin:session:<hash>, SREM user_sessions
  A-->>P: 204 + Set-Cookie xóa plexo_session
  P->>P: Đóng WebSocket (nếu có), xóa cache react-query
  P-->>U: Chuyển về /login
  Note over G: Request REST tiếp theo ở mọi app → verify thất bại → 401
  Note over G: WS đang mở ở tab khác: verify lại mỗi nước đi và mỗi 60s → gửi error AUTH_UNAUTHENTICATED rồi đóng (4401)
```

- **Giới hạn**: một tab khác đang mở WebSocket có thể còn kết nối tối đa ~60 giây trước khi bị đóng (nhưng không đi được nước nào vì mỗi nước đều verify).

---

## 5. Danh sách API

API nghiệp vụ nằm dưới `/<prefix>/v1`. Mọi service có thêm `GET /<prefix>/health` (không cần xác thực) và tài liệu OpenAPI tự sinh tại `GET /<prefix>/docs`, `GET /<prefix>/openapi.json`.

Cột **Auth**: `—` không yêu cầu · `Session` cookie hoặc Bearer · `AdminKey` header `X-Admin-Key`.

### 5.1 `Admin_Service` (`/admin`)

| Method | Path | Auth | Request | Response |
|---|---|---|---|---|
| POST | `/admin/v1/auth/register` | — | `{username, display_name, password}` | `201 User` |
| POST | `/admin/v1/auth/login` | — | `{username, password}` | `200 User` + Set-Cookie |
| POST | `/admin/v1/auth/logout` | Session | — | `204` + xóa cookie |
| GET | `/admin/v1/auth/verify` | Session | — | `200 User` |
| GET | `/admin/v1/users/{uuid}` | Session | — | `200 User` |
| GET | `/admin/v1/users?uuids=a,b,c` | Session | tối đa 100 uuid | `200 {items: User[]}` |
| GET | `/admin/v1/extension-apps` | Session | — | `200 {items: ExtensionApp[]}` (chỉ `is_active`, theo `sort_order`) |
| GET | `/admin/v1/extension-apps/manage` | AdminKey | `?page&page_size` | `200 Paginated<ExtensionApp>` (kể cả inactive) |
| POST | `/admin/v1/extension-apps` | AdminKey | `ExtensionAppInput` | `201 ExtensionApp` |
| PATCH | `/admin/v1/extension-apps/{uuid}` | AdminKey | `Partial<ExtensionAppInput>` | `200 ExtensionApp` |
| DELETE | `/admin/v1/extension-apps/{uuid}` | AdminKey | — | `204` |

Validate: `username` 3–32 ký tự `[a-z0-9_]` (chuyển về chữ thường); `display_name` 1–64; `password` 8–72 byte (giới hạn của bcrypt).

```ts
type User = { uuid: string; username: string; display_name: string; created_at: string; updated_at: string };

type LocalizedText = { vi: string; en: string };
type ExtensionApp = {
  uuid: string; code: string; name: LocalizedText; description: LocalizedText;
  path: string; icon_url: string | null; sort_order: number; is_active: boolean;
};
type ExtensionAppInput = Omit<ExtensionApp, "uuid">;
```

Mã lỗi: `AUTH_INVALID_CREDENTIALS` (401), `USER_USERNAME_TAKEN` (409), `USER_NOT_FOUND` (404), `EXTENSION_APP_NOT_FOUND` (404), `EXTENSION_APP_CODE_TAKEN` (409).

### 5.2 `Caro_Game_Service` (`/caro-game`)

| Method | Path | Auth | Request | Response |
|---|---|---|---|---|
| GET | `/caro-game/v1/me` | Session | — | `200 Me` (đảm bảo bản ghi `players`) |
| GET | `/caro-game/v1/matches` | Session | `?page&page_size&mode=pvp\|bot` | `200 Paginated<MatchSummary>` (trận của chính mình) |
| GET | `/caro-game/v1/matches/{uuid}` | Session | — | `200 MatchDetail` (chỉ người tham gia; người khác nhận 404) |
| GET | `/caro-game/v1/ws` | Session | WebSocket upgrade | Xem mục 6 |
| GET | `/caro-game/v1/stats/overview` | Session | — | `200 StatsOverview` |
| GET | `/caro-game/v1/stats/matches/daily` | Session | `?from=YYYY-MM-DD&to=YYYY-MM-DD&tz=<IANA>` (mặc định 7 ngày gần nhất theo `tz`, `tz` mặc định UTC; tối đa 90 ngày) | `200 {from, to, tz, items: {date, pvp, bot}[]}` |

```ts
type PlayerStats = { total: number; wins: number; losses: number; draws: number };
type Me = { user: User; player: { uuid: string; user_uuid: string; created_at: string }; stats: PlayerStats };

type Opponent = { user_uuid: string; display_name: string } | { bot: true; level: string };
type MatchSummary = {
  uuid: string; mode: "pvp" | "bot"; my_symbol: "X" | "O";
  outcome: "win" | "loss" | "draw"; end_reason: "five_in_row" | "timeout" | "resign" | "board_full";
  opponent: Opponent; move_count: number; started_at: string; ended_at: string;
};
type Move = { seq: number; x: number; y: number; symbol: "X" | "O"; played_at: string };
type MatchDetail = MatchSummary & {
  board_size: number; win_length: number; result: "x_win" | "o_win" | "draw";
  moves: Move[]; winning_line: { x: number; y: number }[] | null;
};

type StatsOverview = {
  total_players: number; total_matches: number;
  matches_by_mode: { pvp: number; bot: number };
  results: { x_win: number; o_win: number; draw: number };
  active_matches: number; queue_size: number;
};
```

- Thông tin đối thủ trong lịch sử: lấy danh sách `user_uuid` của trang hiện tại → gọi **1 lần** `GET /admin/v1/users?uuids=` → ghép vào kết quả.
- API thống kê chỉ trả **số liệu tổng hợp**, không trả dữ liệu cá nhân. Lỗi: `STATS_INVALID_RANGE`, `STATS_INVALID_TIMEZONE` (bổ sung ở bước 7, cùng tham số `tz`).

Mã lỗi: `MATCH_NOT_FOUND`, `MATCH_NOT_YOUR_TURN`, `MATCH_CELL_OCCUPIED`, `MATCH_OUT_OF_BOUNDS`, `MATCH_STALE_STATE`, `MATCH_ALREADY_ENDED`, `PLAYER_ALREADY_IN_MATCH`, `PLAYER_ALREADY_IN_QUEUE`, `ROOM_NOT_FOUND`, `ROOM_SELF_JOIN`.

### 5.3 `Notification_Service` (`/notification`)

Chỉ có `GET /notification/health`.

---

## 6. Giao thức realtime (WebSocket)

### 6.1 Kết nối & xác thực

- Endpoint: `GET /caro-game/v1/ws` (local: `ws://localhost:8003/caro-game/v1/ws`; production: `wss://api.plexo.com/caro-game/v1/ws`).
- Trình duyệt tự gửi cookie khi mở WebSocket (cùng site). Server **trước khi upgrade**:
  1. Kiểm tra header `Origin` nằm trong `cors_allowed_origins` (chống Cross-Site WebSocket Hijacking).
  2. Verify token với `Admin_Service`. Lỗi → trả HTTP 401, không upgrade.
- Sau khi kết nối: verify lại **mỗi nước đi** và **mỗi 60 giây**. Thất bại → gửi `error {code: "AUTH_UNAUTHENTICATED"}` rồi đóng với close code `4401`.
- Server gửi WebSocket ping mỗi 20 giây; không nhận pong trong 10 giây → coi là mất kết nối.
- Một user có thể mở nhiều tab: mọi kết nối của user đều nhận sự kiện của trận. Mỗi user chỉ có **một trận đang chơi** tại một thời điểm.

### 6.2 Format message

Mọi message là JSON text frame:

```jsonc
// Client → Server
{ "type": "match.move", "id": "c-17", "payload": { "match_uuid": "…", "seq": 5, "x": 7, "y": 8 } }

// Server → Client
{ "type": "match.moved", "reply_to": "c-17", "payload": { … } }   // reply_to có khi là phản hồi cho message của client
{ "type": "error", "reply_to": "c-17", "payload": { "code": "MATCH_NOT_YOUR_TURN", "message": "…" } }
```

**Client → Server**

| Type | Payload | Ghi chú |
|---|---|---|
| `queue.join` | `{}` | Vào hàng chờ ghép ngẫu nhiên |
| `queue.leave` | `{}` | |
| `room.create` | `{}` | Tạo phòng, nhận mã |
| `room.join` | `{code}` | |
| `room.leave` | `{}` | Hủy phòng đang chờ |
| `bot.start` | `{level}` | Phase 1 chỉ có `normal`; mức không hỗ trợ → `BOT_UNKNOWN_LEVEL` |
| `match.move` | `{match_uuid, seq, x, y}` | `seq` = số thứ tự nước đi mong đợi |
| `match.resign` | `{match_uuid}` | Đầu hàng |
| `match.sync` | `{match_uuid}` | Xin lại toàn bộ trạng thái |

**Server → Client**

| Type | Payload |
|---|---|
| `session.ready` | `{active_match_uuid \| null}` — gửi ngay sau khi kết nối |
| `queue.joined` / `queue.left` | `{}` |
| `room.created` | `{code, expires_at}` |
| `room.left` | `{code}` — phòng đã hủy (bổ sung ở bước 6) |
| `match.started` | `{match_uuid, mode, board_size, win_length, you: "X"\|"O", players: {X, O}, turn: "X", turn_deadline}` |
| `match.state` | Toàn bộ trạng thái: `match.started` + `moves[]` + `status` |
| `match.moved` | `{match_uuid, seq, x, y, symbol, next_turn, turn_deadline}` |
| `match.ended` | `{match_uuid, result, reason, winning_line}` |
| `opponent.disconnected` | `{match_uuid}` |
| `opponent.reconnected` | `{match_uuid}` |
| `error` | `{code, message}` |

### 6.3 Mất kết nối / kết nối lại

- **Client**: tự kết nối lại với backoff 1s → 2s → 4s → … tối đa 10s. Sau khi có `session.ready` với `active_match_uuid` → gửi `match.sync` → nhận `match.state` và vẽ lại bàn cờ.
- **Server**:
  - Mất kết nối khi đang trong trận: báo `opponent.disconnected` cho đối thủ; **đồng hồ lượt vẫn chạy**. Hết 30 giây ở lượt của người mất kết nối → thua do `timeout`.
  - Mất kết nối khi đang trong hàng chờ: bị xóa khỏi hàng chờ. Phòng chờ: hết hạn sau 5 phút hoặc khi chủ phòng hủy.
- **Chống trùng / lệch trạng thái**: server chỉ nhận `match.move` có `seq` đúng bằng số nước tiếp theo; sai → `error MATCH_STALE_STATE`, client gửi `match.sync`.
- **Restart service**: trận đang chơi nằm trong Redis; khi khởi động, service đọc `caro:matches:active` và đặt lại timer theo `turn_deadline`.

### 6.4 Luật & bot

- Bàn 15×15. Thắng khi có **≥ 5 quân liên tiếp** (ngang, dọc, chéo). Hòa khi đầy bàn. Luật chặn hai đầu: có trong code, **tắt** ở phase 1.
- Mỗi lượt 30 giây (`game.turn_timeout`), áp dụng cả khi chơi với bot (chỉ tính lượt người chơi).
- Bot `normal`: chấm điểm các ô trống gần quân đã đặt (bán kính 2) theo pattern tấn công / phòng thủ (năm, bốn mở, bốn bị chặn, ba mở…), chọn ô điểm cao nhất. Nước đầu tiên ở giữa bàn.
- Test bắt buộc: thắng theo 4 hướng, overline, sát biên, hòa; bot tự thắng khi có 4 mở, chặn khi đối thủ có 4, không đi vào ô đã có quân.

### 6.5 Xử lý đồng thời

- Phase 1 chạy **một instance**: mỗi trận có mutex trong bộ nhớ để xử lý nước đi tuần tự; trạng thái trận có `version` để sau này chuyển sang khóa lạc quan trong Redis khi chạy nhiều instance.

---

## 7. Frontend

### 7.1 Chung cho hai ứng dụng

- **API client** (`src/lib/api-client.ts`): fetch wrapper
  - Phía trình duyệt: `credentials: "include"`.
  - Phía server (Server Component): đọc cookie qua `next/headers`, gửi `Authorization: Bearer`.
  - Phân tích lỗi `application/problem+json` → ném `ApiError {status, code, detail, errors}`.
  - Gặp `401` ở phía trình duyệt → chuyển hướng đăng nhập kèm `returnTo`.
- **i18n**: `messages/vi.json`, `messages/en.json`; locale lưu ở cookie `NEXT_LOCALE` (mặc định `vi`). Hai app cùng origin nên **dùng chung lựa chọn ngôn ngữ**.
- **Dark mode**: `next-themes` (class strategy). Cũng dùng chung giữa hai app (cùng origin → cùng `localStorage`).
- **Component dùng chung** (atoms…) bị lặp ở hai repo trong phase 1 (spec không cho tạo thư mục `shared/`). Đã chấp nhận; có thể tách thành package UI chung sau này.
- **Biến `NEXT_PUBLIC_*`** được gắn vào lúc build → image Docker gắn với một môi trường. Chấp nhận ở phase 1 (chỉ chạy local); ghi chú để xử lý khi deploy.
- Mỗi feature có thể có thêm `schemas.ts` (schema `yup` cho form) ngoài `api.ts`, `queries.ts`, `types.ts`.

### 7.2 `Plexo_UI`

**Route**

| Route | Group | Mô tả |
|---|---|---|
| `/login` | `(public)` | Đăng nhập; nhận `?returnTo=` |
| `/register` | `(public)` | Đăng ký |
| `/` | `(dashboard)` | Danh sách ứng dụng mở rộng |

- `(public)/layout.tsx`: đã đăng nhập → chuyển về `/` (hoặc `returnTo`).
- `(dashboard)/layout.tsx`: verify phiên phía server; chưa đăng nhập → `/login?returnTo=…`.

**Cây thư mục**

```
Plexo_UI/
├── messages/            vi.json  en.json
├── public/
├── src/
│   ├── app/
│   │   ├── layout.tsx               # <html>, Providers
│   │   ├── Providers.tsx            # ThemeProvider, NextIntlClientProvider, QueryClientProvider
│   │   ├── error.tsx  not-found.tsx
│   │   ├── (public)/
│   │   │   ├── layout.tsx
│   │   │   ├── login/page.tsx
│   │   │   └── register/page.tsx
│   │   └── (dashboard)/
│   │       ├── layout.tsx
│   │       └── page.tsx
│   ├── components/
│   │   ├── atoms/        index.ts …
│   │   ├── molecules/    index.ts …
│   │   ├── organisms/    index.ts …
│   │   └── templates/    index.ts …
│   ├── features/
│   │   ├── auth/            api.ts  queries.ts  types.ts  schemas.ts
│   │   │   └── components/  LoginForm.tsx  RegisterForm.tsx  UserMenuContainer.tsx
│   │   ├── extension-apps/  api.ts  queries.ts  types.ts
│   │   │   └── components/  ExtensionAppGrid.tsx
│   │   └── preferences/     api.ts (đặt cookie locale)
│   │       └── components/  ThemeSwitcher.tsx  LocaleSwitcher.tsx
│   ├── hooks/               useReturnTo.ts
│   ├── lib/                 api-client.ts  env.ts  cn.ts  constants.ts  return-to.ts  query-client.ts
│   │   └── i18n/            config.ts  request.ts
│   └── types/               api.ts (ApiError, Problem, Paginated)
├── next.config.ts           # output standalone, plugin next-intl, rewrites /games/caro khi có CARO_GAME_UI_DEV_URL
├── eslint.config.mjs  prettier.config.mjs  tailwind.config.ts  postcss.config.mjs  tsconfig.json
├── .env.example  Dockerfile  README.md
```

**Component theo tầng**

| Tầng | Component |
|---|---|
| atoms | `Button`, `Input`, `Label`, `Spinner`, `Avatar`, `Heading`, `Text`, `Logo`, `Card` |
| molecules | `FormField` (Label + Input + lỗi), `PasswordField`, `SegmentedControl`, `AppCard` (icon + tên + mô tả + link), `LoadingState`, `EmptyState`, `ErrorState` |
| organisms | `Header` (logo + slot bên phải), `UserMenu` (avatar, tên, nút đăng xuất, chỗ cho chọn theme/ngôn ngữ), `AuthCard`, `AppGrid` |
| templates | `AuthTemplate` (card căn giữa), `DashboardTemplate` (header + nội dung) |

**`.env.example`**

```
NEXT_PUBLIC_ADMIN_API_URL=http://localhost:8002/admin
ADMIN_API_INTERNAL_URL=http://localhost:8002/admin   # dùng khi render phía server
CARO_GAME_UI_DEV_URL=http://localhost:3001           # chỉ dùng ở local (rewrites)
```

### 7.3 `Caro_Game_UI` (`basePath: /games/caro`)

**Route** (đường dẫn đầy đủ có tiền tố `/games/caro`)

| Route | Group | Mô tả |
|---|---|---|
| `/` | `(game)` | Sảnh: chơi với bot, tìm trận, tạo / nhập mã phòng, thống kê cá nhân |
| `/play/[matchUuid]` | `(game)` | Bàn cờ đang chơi |
| `/history` | `(game)` | Lịch sử trận (phân trang, lọc theo chế độ) |
| `/history/[matchUuid]` | `(game)` | Xem lại trận từng nước |

- `(game)/layout.tsx`: gọi `GET /caro-game/v1/me` phía server; `401` → chuyển sang `{NEXT_PUBLIC_PLEXO_UI_URL}/login?returnTo=/games/caro/…`.
- Một kết nối WebSocket cho mỗi tab, quản lý trong `RealtimeProvider` (`src/app/Providers.tsx`).

**Cây thư mục**

```
Caro_Game_UI/
├── messages/            vi.json  en.json
├── src/
│   ├── app/
│   │   ├── layout.tsx  Providers.tsx  error.tsx  not-found.tsx
│   │   └── (game)/
│   │       ├── layout.tsx
│   │       ├── page.tsx
│   │       ├── play/[matchUuid]/page.tsx
│   │       └── history/
│   │           ├── page.tsx
│   │           └── [matchUuid]/page.tsx
│   ├── components/      atoms/  molecules/  organisms/  templates/   (mỗi tầng có index.ts)
│   ├── features/
│   │   ├── session/         api.ts  queries.ts  types.ts              # /me
│   │   │   └── components/  UserMenuContainer.tsx
│   │   ├── lobby/           types.ts  schemas.ts (mã phòng)
│   │   │   ├── hooks/       useMatchmaking.ts                          # queue / room / bot qua WS
│   │   │   └── components/  LobbyView.tsx  JoinRoomForm.tsx  WaitingDialog.tsx
│   │   ├── match/           types.ts
│   │   │   ├── hooks/       useMatch.ts  useTurnCountdown.ts
│   │   │   └── components/  MatchView.tsx  MatchResultDialog.tsx
│   │   ├── history/         api.ts  queries.ts  types.ts
│   │   │   ├── hooks/       useReplay.ts
│   │   │   └── components/  HistoryList.tsx  ReplayView.tsx
│   │   └── preferences/     (giống Plexo_UI)
│   ├── hooks/               useMediaQuery.ts
│   ├── lib/                 api-client.ts  env.ts  cn.ts  constants.ts  query-client.ts
│   │   ├── i18n/
│   │   └── realtime/        socket.ts (WS client: envelope, backoff, gửi / nhận theo type)  RealtimeProvider.tsx
│   └── types/               api.ts  realtime.ts (kiểu message WS)
├── next.config.ts           # basePath /games/caro, output standalone, next-intl
└── …
```

**Component theo tầng**

| Tầng | Component |
|---|---|
| atoms | `Button`, `Input`, `Label`, `Spinner`, `Avatar`, `Badge`, `Heading`, `Text`, `Logo`, `Mark` (X / O), `BoardCell`, `ProgressBar` |
| molecules | `FormField`, `PlayerTag` (avatar + tên + Mark), `TurnTimer` (ProgressBar + số giây), `CopyableCode`, `StatTile`, `ModeCard`, `Pagination`, `LoadingState`, `EmptyState`, `ErrorState` |
| organisms | `Header`, `Board` (lưới 15×15 responsive; props: ô, nước cuối, đường thắng, disabled, onCellClick), `MatchSidebar` (2 PlayerTag, TurnTimer, nút đầu hàng), `ModeSelector`, `StatsSummary`, `MatchHistoryList`, `ReplayControls`, `Modal` |
| templates | `GameTemplate` (header + nội dung), `MatchTemplate` (bàn cờ + sidebar; trên mobile sidebar xuống dưới) |

**`.env.example`**

```
NEXT_PUBLIC_CARO_GAME_API_URL=http://localhost:8003/caro-game
NEXT_PUBLIC_CARO_GAME_WS_URL=ws://localhost:8003/caro-game/v1/ws
NEXT_PUBLIC_ADMIN_API_URL=http://localhost:8002/admin     # logout
NEXT_PUBLIC_PLEXO_UI_URL=http://localhost:3000             # chuyển hướng đăng nhập
CARO_GAME_API_INTERNAL_URL=http://localhost:8003/caro-game # dùng khi render phía server
```

---

## 8. Câu hỏi mở (mục 9 của spec) — phương án chốt

| # | Câu hỏi | Phương án |
|---|---|---|
| 1 | Tạo tài khoản | API + trang đăng ký (username, tên hiển thị, mật khẩu). Seed 2 user cho dev. |
| 2 | Luật Caro | 15×15, ≥ 5 liên tiếp thắng, không áp dụng chặn hai đầu (có sẵn trong code, tắt). Hòa khi đầy bàn. |
| 3 | Bot | 1 mức (`normal`), heuristic; interface `Bot` cho phép thêm mức. |
| 4 | Chơi online | Hàng chờ ngẫu nhiên + phòng bằng mã. 30 giây / lượt, hết giờ thua. Có đầu hàng. |
| 5 | Danh sách ứng dụng | Resource `extension-apps` trong `Admin_Service`; đọc cần đăng nhập, ghi cần `X-Admin-Key`. |
| 6 | Bảo vệ API thống kê | Cần đăng nhập, chỉ số liệu tổng hợp; gom trong module `stats` (`/caro-game/v1/stats/*`) để sau gắn phân quyền. |
| 7 | Logout | Có hiệu lực ngay ở mọi app (phiên server-side + cookie chung). Giới hạn với WS đang mở: mục 4.7. |

---

## 9. Thay đổi ở repository hiện có (thực hiện ở bước 1)

- **`Plexo`**
  - `infrastructure/`: thêm Postgres + Redis (kèm file init / ACL dạng `.example`); tách `TRAEFIK_DOMAIN` thành domain FE và domain API.
  - `service/`: thêm 4 service mới vào `docker-compose.yaml` (theo pattern hiện có, Caro_Game_UI có router ưu tiên cao hơn Plexo_UI cho `/games/caro`); **không chạy deploy**.
  - `README.md`: kiến trúc, hướng dẫn chạy local từng thành phần.
- **`Notification_Service`**: refactor theo mục 2 (cấu trúc, `common/`, slog, `/health`), Dockerfile + CI theo mục 2.6.
- **`.claude/CLAUDE.md`**: thêm 4 repository vào bảng mục 2; bổ sung quy ước được duyệt từ tài liệu này vào mục 6.

---

## 10. Trạng thái duyệt

Đã duyệt toàn bộ ngày 2026-11-20, với các điều chỉnh:

- JSON field dùng **snake_case** (mục 2.5).
- ID sinh trong Go bằng `uuid.NewV7()` (mục 2.5, 3.3, 3.4).
- Component trùng nhau giữa hai repo FE được chấp nhận (mục 7.1).
