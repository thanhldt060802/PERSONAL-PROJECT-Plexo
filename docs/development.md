# Chạy local

Môi trường local (`STACK_NAME=plexo-local`) chạy trực tiếp từng service (`go run`, `pnpm dev`), không cần Traefik / Cloudflare Tunnel; Postgres và Redis lấy từ `infrastructure/` của repo `Plexo`. Kiến trúc và quy ước: [`architecture.md`](architecture.md).

Workspace là repo `Plexo`; clone các repository source code vào `src/` (đã ignore, mỗi repo giữ git riêng):

```bash
git clone https://github.com/thanhldt060802/PERSONAL-PROJECT-Plexo.git Plexo && cd Plexo
git clone <url repo> src/<Tên_Repo>        # Admin_Service, Caro_Game_Service, Notification_Service, Plexo_UI, Caro_Game_UI
```

Lệnh trong tài liệu này chạy từ gốc repo `Plexo` (trừ khi ghi "trong mỗi repo"). Yêu cầu: Docker, Go 1.26+, Node 22 + pnpm 12.

## 1. Hạ tầng và tài khoản (Postgres + Redis)

Từ thư mục gốc repo `Plexo`, truyền `config.json` của các repo BE có dùng database / Redis:

```bash
bash scripts/setup-stack.sh local src/Admin_Service/config/config.json src/Caro_Game_Service/config/config.json
```

Script (chạy lại được, thứ gì đã có thì giữ nguyên):

- tạo `infrastructure/.env` (`STACK_NAME=plexo-local`, port 5432 / 6379) nếu chưa có;
- tạo `config/config.json` của từng repo từ `config.json.example` nếu chưa có (giá trị `change-me…` được điền secret, Redis dùng chung user `user_plexo`); secret lưu ở `scripts/.secrets/local.env` — file mẫu đổi thì xóa `config.json` rồi chạy lại, secret giữ nguyên;
- bật `postgres` + `redis` (không cần Traefik / cloudflared), tạo user / database Postgres và ACL user Redis theo khối `database` / `redis` của các config.

Luôn truyền đủ `config.json` của các repo BE (secret của repo không được truyền sẽ bị bỏ khỏi file lưu). Thêm repo BE mới có database: thêm đường dẫn `config.json` của nó vào lệnh trên rồi chạy lại. Chi tiết script: [`deployment.md`](deployment.md) (*Thiết lập stack*).

## 2. Backend

Trong mỗi repo BE (`config/config.json` đã có từ bước 1):

```bash
go run ./cmd/server                                # mặc định đọc config/config.json, đổi bằng -config <path>
```

Chạy `Admin_Service` trước: service khác dùng nó để xác thực. Tài khoản dev tạo sẵn khi khởi động: `seed.dev_users` trong `config.json` của `Admin_Service`. Mỗi BE có tài liệu OpenAPI tự sinh tại `<base_path>/docs`.

## 3. Frontend

Trong mỗi repo FE:

```bash
pnpm install
cp .env.example .env
pnpm dev
```

Mở `http://localhost:3000`; game Caro mở qua `http://localhost:3000/games/caro` — `Plexo_UI` chuyển tiếp `/games/caro` sang `Caro_Game_UI` (biến `CARO_GAME_UI_DEV_URL`) để hai app cùng origin như production.

| Thành phần | URL local |
|---|---|
| `Plexo_UI` | http://localhost:3000 |
| `Caro_Game_UI` | http://localhost:3001/games/caro (mở qua `localhost:3000/games/caro`) |
| `Notification_Service` | http://localhost:8001/notification |
| `Admin_Service` | http://localhost:8002/admin |
| `Caro_Game_Service` | http://localhost:8003/caro-game |
| Postgres / Redis | `localhost:5432` / `localhost:6379` (theo `POSTGRES_PORT` / `REDIS_PORT`) |

## 4. Kiểm tra code

- BE: `go build ./... && go vet ./... && go test ./... && golangci-lint run ./...` (và trong `common/`).
- FE: `pnpm typecheck && pnpm lint && pnpm format:check && pnpm build`; `pnpm format` để tự format.

## 5. Quy trình làm việc

- Làm việc trên nhánh `develop` (hoặc nhánh tính năng tách từ `develop`); push `develop` tự deploy lên dev (`plexo-dev.thanhldt.site`) để kiểm thử.
- Phát hành prod: [`deployment.md` → Phát hành](deployment.md#phát-hành).
