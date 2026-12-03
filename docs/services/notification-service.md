# Notification_Service

**BE (Go)** · module `notification-service` · route `api-plexo.thanhldt.site/notification` (local `http://localhost:8001/notification`) · OpenAPI `/notification/docs`

Quy ước chung: [`architecture.md` → B](../architecture.md#b-quy-ước).

## Mục đích

Dành cho các tính năng liên quan đến thông báo của hệ sinh thái. **Chưa có nghiệp vụ**: hiện chỉ có HTTP server, `/notification/health`, `/notification/docs`; không dùng database / Redis.

## Khi bắt đầu thêm nghiệp vụ

- Đề xuất tính năng và thiết kế (API, dữ liệu) trước, theo quy trình trong `.claude/CLAUDE.md`.
- Cần lưu trữ: thêm khối `database` (`plexo_notification` / `user_plexo_notification`) và `redis` (`user_plexo`, prefix riêng, ví dụ `notification:`) vào `config.json.example` của repo và `Plexo/service/notification_service/config/config.json.<env>.example`, rồi chạy lại `scripts/setup-stack.sh` — xem [`deployment.md`](../deployment.md) (*Thêm service mới*).
- Theo đúng cấu trúc tầng (`model / dto / service / repository / api/v1`) như các service khác.
