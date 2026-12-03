# CLAUDE.md — Plexo Workspace

Phạm vi, quy trình và bản đồ tài liệu cho mọi session Claude Code trong workspace Plexo. Thư mục gốc workspace chính là repo `Plexo` (file này: `.claude/CLAUDE.md`). **Đọc toàn bộ trước khi thực hiện bất kỳ thay đổi nào.**

Plexo là dự án cá nhân, đang ở giai đoạn đầu; phạm vi gồm **Backend (BE), Frontend (FE) và DevOps**. Các repository source code nằm trong `src/` của repo `Plexo` (thư mục bị ignore, mỗi repo một git riêng): `src/Admin_Service/`, `src/Caro_Game_Service/`, `src/Notification_Service/`, `src/Plexo_UI/`, `src/Caro_Game_UI/`.

---

## 1. Bản đồ tài liệu (nguồn sự thật)

Mọi kiến thức về dự án nằm trong repo `Plexo` — **đọc tài liệu liên quan trước khi làm**, không suy đoán từ trí nhớ.

| Khi cần | Đọc |
|---|---|
| Kiến trúc tổng thể, routing, môi trường, xác thực, dữ liệu | [`docs/architecture.md`](../docs/architecture.md) — phần A |
| **Quy ước code / hạ tầng** (BE Go, FE Next.js, CI/CD, đặt tên…) | [`docs/architecture.md`](../docs/architecture.md) — phần B (**nguồn duy nhất của quy ước**) |
| Làm việc với một repo cụ thể (mục đích, API, luồng, dữ liệu, cấu hình) | [`docs/services/<repo>.md`](../docs/services/) |
| Chạy local | [`docs/development.md`](../docs/development.md) |
| Server, Cloudflare, GitHub, runner, phát hành, vận hành | [`docs/deployment.md`](../docs/deployment.md) |
| Tồn đọng kỹ thuật, cải tiến, việc vận hành chưa làm (thêm / xóa mục trong cùng thay đổi) | [`docs/backlog.md`](../docs/backlog.md) |
| Spec, quyết định và tổng kết từng phase | [`Task phases/`](Task%20phases/) (`Phase <n>.md`, checkpoint, tổng kết) |
| Giới thiệu dự án | [`README.md`](../README.md) |

Đọc tối thiểu theo loại việc:

- **BE**: `architecture.md` (A + mục 8–13) → `docs/services/<repo>.md` → code liên quan.
- **FE**: `architecture.md` (A + mục 8, 14) → `docs/services/<repo>.md` (cả service BE mà nó gọi) → code liên quan.
- **DevOps**: `architecture.md` (mục 3, 9–11) → `deployment.md` → file trong `infrastructure|service|ui|scripts`.
- **Phase mới**: spec của phase trong `Task phases/` → tổng kết phase trước → các tài liệu trên.

---

## 2. Phạm vi repository

| Repository | Loại | Trạng thái | Vai trò |
|---|---|---|---|
| `Plexo` | Tài liệu / DevOps | Đang dùng | Tài liệu dự án, `.claude/`; docker-compose hạ tầng (Traefik, Cloudflare Tunnel, Postgres, Redis), cấu hình deploy BE / FE, `scripts/setup-stack.sh`. |
| `Notification_Service` | BE (Go) | Đã khởi tạo, chưa có nghiệp vụ | Các tính năng liên quan đến thông báo. |
| `Admin_Service` | BE (Go) | Hoàn thành Phase 1 | User dùng chung, xác thực tập trung (login / logout / verify), resource dùng chung (`extension-apps`). |
| `Caro_Game_Service` | BE (Go) | Hoàn thành Phase 1 | Game Caro: tham chiếu User, trận đấu, bot, matchmaking, realtime, lịch sử, API thống kê. |
| `Plexo_UI` | FE (Next.js) | Hoàn thành Phase 1 | Ứng dụng chính: đăng nhập, đăng ký, đăng xuất, danh sách ứng dụng mở rộng. |
| `Caro_Game_UI` | FE (Next.js) | Hoàn thành Phase 1 | Giao diện game Caro: chơi với bot, chơi online, lịch sử trận. |

- **Không đọc, không sửa** repository nào ngoài bảng trên khi chưa được hỏi ý kiến.
- `Plexo` public (tài khoản cá nhân `thanhldt060802`) — **không đưa secret, mật khẩu, token, dữ liệu cá nhân vào bất kỳ file nào của repo này**, kể cả `.claude/`. 5 repo còn lại private trong organization `thanhldt-plexo`.
- Nhánh: repo source code làm việc trên `develop` (push là tự deploy lên dev); `main` chỉ nhận merge từ `develop` và tag `v*`. Repo `Plexo` làm việc trực tiếp trên `main` (server clone từ `main`). User tự commit / push, trừ khi được yêu cầu.

---

## 3. Tạo repository mới

Không tự ý tạo repository / service mới. Quy trình:

1. **Đề xuất** — lý do, vai trò, loại (BE / FE / DevOps / …), tên và vị trí trong kiến trúc.
2. **Chờ xác nhận** về kiến trúc và tên.
3. **Tạo repo** theo đúng nội dung đã xác nhận.
4. **Cập nhật**: bảng ở **mục 2** file này; `docs/architecture.md` (thành phần, routing, dữ liệu); thêm `docs/services/<repo>.md`; hạ tầng nếu cần (`service/` hoặc `ui/` compose, `config.json.<env>.example` có khối `database` / `redis` rồi chạy lại `scripts/setup-stack.sh` — xem `deployment.md`).

---

## 4. Quy trình làm việc bắt buộc

Thực hiện theo thứ tự. **Không bắt đầu code trước khi hoàn thành bước 1–3.**

1. **Nắm yêu cầu** — diễn đạt lại bằng lời của mình. Mơ hồ hoặc nhiều cách hiểu → hỏi trước.
2. **Xác định phạm vi** — repository, module, file bị ảnh hưởng; thuộc mảng nào (BE / FE / DevOps).
3. **Review hiện trạng** — đọc tài liệu theo **mục 1** và code liên quan. Repo mới chưa có code: đối chiếu quy ước ở `docs/architecture.md` phần B.
4. **Đề xuất kế hoạch** — ngắn gọn: thay đổi gì, ở đâu, theo pattern nào. Chờ xác nhận với thay đổi lớn hoặc khó hoàn tác.
5. **Triển khai** — đúng kế hoạch đã thống nhất.
6. **Tự kiểm tra** — chạy build / lint / test hiện có (lệnh trong `architecture.md` mục 13, 14); review lại diff; **cập nhật tài liệu bị ảnh hưởng trong cùng thay đổi**.

---

## 5. Tiêu chuẩn code

Mục tiêu: code **gọn gàng, đồng nhất, dễ maintain**, không chỉ chạy được.

- **Tuân theo pattern và quy ước đã có** (`architecture.md` phần B). Không tự đưa vào thư viện, framework hay kiến trúc mới khi chưa được đồng ý.
- **Quy ước mới phải được xác nhận** (stack, cấu trúc thư mục, format API, xử lý lỗi, logging, đặt tên…); sau khi chốt thì ghi vào `docs/architecture.md` phần B — không ghi quy ước vào file này.
- **Tái sử dụng** thay vì viết trùng lặp.
- **Thay đổi tối thiểu**: chỉ sửa những gì cần cho yêu cầu. Thấy chỗ nên refactor → ghi chú và đề xuất riêng.
- **Không hardcode** cấu hình (host, port, credential, đường dẫn) — dùng config / env.
- **Không commit secret** (key, token, mật khẩu, file `.env` / `config.json` thật). Chỉ commit file mẫu `*.example`.

### Lưu ý riêng cho DevOps

Thay đổi hạ tầng thường khó hoàn tác, nên thận trọng hơn:

- **Luôn hỏi trước** khi chạy lệnh có thể làm thay đổi hoặc mất dữ liệu: xóa resource, `docker system prune`, drop / reset database, đổi user / quyền, deploy, thay đổi DNS, firewall, quyền truy cập.
- Ưu tiên chạy dạng xem trước (dry-run, `plan`, `diff`) và trình bày kết quả trước khi áp dụng.
- Nêu rõ môi trường bị tác động (local / dev / prod).

---

## 6. Khi nào phải dừng lại và hỏi

- Yêu cầu mơ hồ hoặc mâu thuẫn với tài liệu / code hiện tại.
- Cần tạo repository / service mới (mục 3).
- Cần chọn stack, thư viện hoặc thiết lập quy ước mới.
- Thay đổi schema DB, contract API, hoặc format message giữa các service.
- Thao tác DevOps có nguy cơ khó hoàn tác (mục 5).

---

## 7. Báo cáo khi hoàn thành

- Tóm tắt thay đổi theo từng repository; liệt kê file đã sửa / thêm.
- Ảnh hưởng tới service khác (nếu có) và các bước khi chạy / deploy (migration, biến môi trường mới, lệnh cần chạy trên server, restart…).
- Tài liệu đã cập nhật (`docs/…`, file này).
- Điểm tồn đọng hoặc đề xuất cải tiến (việc chưa làm ngay → ghi vào `docs/backlog.md`).
