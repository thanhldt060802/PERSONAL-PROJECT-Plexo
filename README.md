<h1>Plexo</h1>

**Plexo** là hệ sinh thái ứng dụng cá nhân: một ứng dụng chính và các ứng dụng mở rộng (game…) dùng chung **một tài khoản, một lần đăng nhập** — đăng nhập ở Plexo rồi mở bất kỳ ứng dụng nào mà không phải đăng nhập lại.

- 🌐 **Bản chính thức**: [plexo.thanhldt.site](https://plexo.thanhldt.site) · bản thử nghiệm: [plexo-dev.thanhldt.site](https://plexo-dev.thanhldt.site)
- 🎮 **Ứng dụng hiện có**: Cờ Caro — chơi với máy, chơi online (ghép ngẫu nhiên hoặc phòng riêng), realtime, lịch sử và xem lại trận.

## Tính năng

| | |
|---|---|
| **Tài khoản dùng chung** | Đăng ký / đăng nhập một lần cho mọi ứng dụng; phiên an toàn bằng cookie `httpOnly`, đăng xuất ở một nơi là thoát mọi nơi |
| **Ứng dụng mở rộng** | Danh sách ứng dụng quản lý tập trung; mỗi ứng dụng là một app riêng nhưng cùng origin |
| **Cờ Caro** | Bot, chơi online realtime qua WebSocket, đồng hồ lượt phía server, kết nối lại không mất trận, lịch sử + xem lại từng nước, thống kê |
| **Đa ngôn ngữ, giao diện sáng / tối** | Tiếng Việt / English, responsive từ mobile |

## Công nghệ

| Mảng | Công nghệ |
|---|---|
| Backend | Go 1.26 · Huma v2 (OpenAPI tự sinh) · bun (PostgreSQL) · go-redis · WebSocket (`coder/websocket`) · `log/slog` |
| Frontend | Next.js 15 (App Router) · React 19 · TypeScript · Tailwind CSS · TanStack Query · next-intl · Atomic Design |
| Dữ liệu | PostgreSQL 18 (mỗi service một database) · Redis 8 (phiên đăng nhập, trạng thái realtime) |
| Hạ tầng | Docker Compose · Traefik v3 · Cloudflare Tunnel (không mở port, HTTPS do Cloudflare) · server homelab |
| CI/CD | GitHub Actions · Docker Hub · self-hosted runner (tự deploy môi trường dev) · thông báo Telegram |

## Kiến trúc tổng quan

```
 Người dùng ──HTTPS──▶ Cloudflare ──Tunnel──▶ Traefik ─┬─▶ plexo.thanhldt.site       /             Plexo_UI (Next.js)
                                                       │                           /games/caro   Caro_Game_UI (Next.js)
                                                       └─▶ api-plexo.thanhldt.site   /admin        Admin_Service (Go)
                                                                                   /caro-game    Caro_Game_Service (Go)
                                                                                   /notification Notification_Service (Go)
                                                           PostgreSQL + Redis (mỗi service dữ liệu riêng)
```

Microservice nhỏ, mỗi service một repository, dữ liệu riêng và giao tiếp qua API; `Admin_Service` là nguồn sự thật duy nhất về User và xác thực tập trung. Mỗi môi trường (prod / dev) là một stack độc lập trên cùng server.

| Repository | Vai trò |
|---|---|
| `Plexo` (repo này) | Tài liệu, hạ tầng (`infrastructure/`) và cấu hình deploy (`service/` cho BE, `ui/` cho FE) |
| `Admin_Service` | User, đăng nhập / xác thực tập trung, ứng dụng mở rộng |
| `Caro_Game_Service` | Engine game Caro, bot, ghép trận, realtime, lịch sử, thống kê |
| `Notification_Service` | Thông báo (đang phát triển) |
| `Plexo_UI` | Ứng dụng chính: đăng nhập, đăng ký, danh sách ứng dụng |
| `Caro_Game_UI` | Giao diện game Caro |

Repo `Plexo` public; 5 repo source code private trong organization `thanhldt-plexo`. Khi phát triển, repo `Plexo` là thư mục workspace và 5 repo source code được clone vào `src/` của nó (đã ignore) — xem [`docs/development.md`](docs/development.md).

## Tài liệu

| Tài liệu | Nội dung |
|---|---|
| [`docs/architecture.md`](docs/architecture.md) | Kiến trúc chung và mọi quy ước code / hạ tầng |
| [`docs/services/`](docs/services/) | Từng repo: mục đích, tính năng, luồng vận hành, API, dữ liệu |
| [`docs/development.md`](docs/development.md) | Chạy local |
| [`docs/deployment.md`](docs/deployment.md) | Dựng môi trường trên server, phát hành, vận hành |
| [`docs/backlog.md`](docs/backlog.md) | Tồn đọng kỹ thuật, cải tiến và việc vận hành chưa làm |
| [`.claude/`](.claude/) | Hướng dẫn cho AI agent (`CLAUDE.md`) và spec / tổng kết từng phase (`Task phases/`) |
