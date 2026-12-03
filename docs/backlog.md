# Backlog

Việc đã biết nhưng chưa làm: tồn đọng kỹ thuật, cải tiến, việc vận hành chưa chốt. Không chứa spec tính năng của phase (spec nằm ở [`.claude/Task phases/`](../.claude/Task%20phases/)).

- Thêm mục khi phát hiện việc cần làm mà chưa làm ngay; ghi rõ vùng ảnh hưởng và lý do.
- Làm xong → xóa mục khỏi file này trong cùng thay đổi; nếu là quyết định / quy ước mới thì ghi vào [`architecture.md`](architecture.md).

## Vận hành / DevOps

| Việc | Lý do / ghi chú |
|---|---|
| Bước gửi Telegram trong workflow: `continue-on-error: true` + `curl --retry 3 --retry-all-errors` | Runner `homelab-server-01` thỉnh thoảng lỗi `curl (35)` khi gọi Telegram (mạng ISP), làm job báo đỏ dù build / deploy đã xong — phải re-run tay. Áp dụng cho workflow của 5 repo source code. |
| Thêm swap (khoảng 2 GB) cho server | Server chưa có swap; thêm để tránh OOM khi chạy song song hai stack (dev + prod) và lúc deploy. |
| Dọn container cũ `plexo-postgres` / `plexo-redis` trên máy dev | Còn từ trước khi đặt tên theo `STACK_NAME`; mount theo đường dẫn workspace cũ nên không chạy được nữa. |

## Kỹ thuật (tồn đọng từ Phase 1)

| Việc | Vùng | Lý do / ghi chú |
|---|---|---|
| Chạy nhiều instance `Caro_Game_Service` | `Caro_Game_Service` | Khóa trận, hẹn giờ lượt, WebSocket nằm trong bộ nhớ instance. Hướng: khóa lạc quan theo `version` + pub/sub Redis. |
| Job thử lại định kỳ khi lưu trận vào Postgres lỗi | `Caro_Game_Service` | Hiện chỉ thử lại khi khởi động lại service. |
| `match.state` mang trạng thái kết nối của đối thủ | `Caro_Game_Service`, `Caro_Game_UI` | Tải lại trang khi đối thủ offline không thấy thông báo; tải lại trang làm đối thủ thấy thông báo mất kết nối chớp nhanh. |
| Dọn khóa theo trận trong bộ nhớ sau khi trận kết thúc | `Caro_Game_Service` | Nhỏ nhưng tăng dần theo số trận. |
| Đồng hồ lượt phía client theo độ lệch giờ server | `Caro_Game_UI` | Đang tính theo giờ máy người chơi → lệch giờ máy thì lệch vài giây hiển thị. |
| Phân quyền / quản lý API key | `Admin_Service` | API thống kê chỉ yêu cầu đăng nhập; API quản trị dùng một `X-Admin-Key` chung. |
| Package UI dùng chung | `Plexo_UI`, `Caro_Game_UI` | Component trùng giữa hai FE; cân nhắc khi có thêm ứng dụng. |
| Tách `common/` thành repository chung | 3 repo BE | Đang copy thủ công giữa các service (phải giữ giống hệt, kiểm tra bằng `diff -r`). |
