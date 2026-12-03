# Plexo_UI

**FE (Next.js)** · route `plexo.thanhldt.site/` (root) · local `http://localhost:3000`

Quy ước chung (Atomic Design, API client, i18n…): [`architecture.md` → Frontend](../architecture.md#14-frontend-nextjs).

## Mục đích

Ứng dụng chính của hệ sinh thái và **cửa đăng nhập duy nhất**: đăng nhập / đăng ký / đăng xuất, rồi đưa người dùng tới các ứng dụng mở rộng (game…). Các ứng dụng mở rộng không có trang đăng nhập riêng mà chuyển về đây kèm `returnTo`.

## Trang và tính năng

| Route | Group | Mô tả |
|---|---|---|
| `/login` | `(public)` | Đăng nhập; nhận `?returnTo=` (chỉ đường dẫn tương đối, chống open redirect). Đã đăng nhập → chuyển thẳng tới `returnTo` |
| `/register` | `(public)` | Đăng ký, xong tự đăng nhập |
| `/` | `(dashboard)` | Danh sách ứng dụng mở rộng (từ `Admin_Service`). Chưa đăng nhập → `/login` |

| Feature | Nội dung |
|---|---|
| `auth` | Đăng nhập / đăng ký / đăng xuất (react-query mutation), form Formik + yup, `getCurrentUser()` cho Server Component (`server.ts`) |
| `extension-apps` | Danh sách ứng dụng mở rộng, trạng thái loading / empty / error |
| `preferences` | Ngôn ngữ (server action ghi cookie `NEXT_LOCALE`) và giao diện sáng / tối — dùng chung cookie với các ứng dụng khác |

## Luồng vận hành

- Phiên là cookie `httpOnly` do `Admin_Service` đặt. Trình duyệt gọi API với `credentials: "include"`; Server Component đọc cookie (`SESSION_COOKIE_NAME`) rồi gửi `Authorization: Bearer`.
- Gặp `401` khi đang dùng (phiên hết hạn) → `/login?returnTo=<trang hiện tại>` (`src/lib/query-client.ts`).
- Mở ứng dụng mở rộng bằng thẻ `<a>` theo `path` của `extension_apps` (app Next.js khác, cùng origin).
- **Local**: `CARO_GAME_UI_DEV_URL` bật `rewrites` chuyển tiếp `/games/caro` sang `Caro_Game_UI` (port 3001) để cùng origin như production; trên server để trống, Traefik định tuyến.

## Cấu hình (`.env`)

| Biến | Ý nghĩa |
|---|---|
| `NEXT_PUBLIC_ADMIN_API_URL` | URL API `Admin_Service` (gắn vào bundle lúc build — CI lấy từ `DEV_` / `PROD_` variables) |
| `ADMIN_API_INTERNAL_URL` | URL nội bộ cho Server Component trên server (`http://admin_service:8000/admin/v1`) |
| `SESSION_COOKIE_NAME` | Tên cookie phiên của môi trường (đọc lúc chạy) |
| `CARO_GAME_UI_DEV_URL` | Chỉ local |
