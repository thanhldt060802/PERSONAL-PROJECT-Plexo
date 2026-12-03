# Caro_Game_UI

**FE (Next.js)** · route `plexo.thanhldt.site/games/caro` (`basePath`) · local `http://localhost:3001/games/caro` (mở qua `localhost:3000/games/caro`)

Quy ước chung: [`architecture.md` → Frontend](../architecture.md#14-frontend-nextjs). Giao thức realtime: [`caro-game-service.md`](caro-game-service.md#websocket-caro-gamev1ws).

## Mục đích

Giao diện game Caro: chơi với bot, chơi online, xem lịch sử và xem lại trận. Ứng dụng mở rộng của Plexo — đăng nhập qua `Plexo_UI`, dùng chung cookie phiên (cùng origin).

## Trang và tính năng

Đường dẫn đã gồm `basePath` `/games/caro`.

| Route | Mô tả |
|---|---|
| `/games/caro` | Sảnh: chơi với máy, chơi online (tìm trận ngẫu nhiên, tạo phòng / vào phòng bằng mã), tiếp tục trận đang dở, thống kê cá nhân |
| `/games/caro/play/[matchUuid]` | Màn chơi: bàn cờ, đồng hồ lượt, đầu hàng, hộp thoại kết quả (ván mới / xem lại / về sảnh) |
| `/games/caro/history` | Lịch sử trận (lọc theo chế độ, phân trang) |
| `/games/caro/history/[matchUuid]` | Xem lại trận từng nước (về đầu / lùi / tiến / tới cuối / thanh trượt) |

| Feature | Nội dung |
|---|---|
| `session` | `getMe()` (Server Component, `GET /me` — tạo Player lần đầu), đăng xuất, kết nối realtime theo phiên, thanh điều hướng |
| `lobby` | `useBotMatch`, `useMatchmaking` (hàng chờ, phòng; hộp thoại chờ có mã phòng + thời gian còn lại; form mã phòng), `useActiveMatch` |
| `match` | `useMatch` — trạng thái trận qua WebSocket (đồng bộ khi mở / kết nối lại, nước đi, kết thúc, đối thủ mất kết nối), màn chơi, hộp thoại kết quả |
| `history` | Danh sách trận, chi tiết + xem lại (`useReplay`) |
| `preferences` | Ngôn ngữ / giao diện (dùng chung cookie với Plexo_UI) |

## Luồng vận hành

- **Đăng nhập**: chưa có cookie → `middleware.ts` chuyển sang `{NEXT_PUBLIC_PLEXO_UI_URL}/login?returnTo=/games/caro/...`. Phiên hết hạn khi đang chơi (REST 401 hoặc WebSocket đóng mã `4401`) → chuyển sang đăng nhập.
- **Realtime**: một kết nối WebSocket mỗi tab (`RealtimeProvider` trong `(game)/layout.tsx`); mất kết nối → tự kết nối lại (1s, 2s, 4s… tối đa 10s) rồi `match.sync`.
- Link nội bộ dùng `next/link` / router (tự gắn `basePath`); link sang Plexo_UI dùng thẻ `<a>` (`src/lib/plexo-urls.ts`).

## Cấu hình (`.env`)

| Biến | Ý nghĩa |
|---|---|
| `NEXT_PUBLIC_CARO_GAME_API_URL`, `NEXT_PUBLIC_CARO_GAME_WS_URL` | REST / WebSocket của `Caro_Game_Service` (gắn lúc build) |
| `NEXT_PUBLIC_ADMIN_API_URL` | Đăng xuất qua `Admin_Service` |
| `NEXT_PUBLIC_PLEXO_UI_URL` | Trang đăng nhập / trang chủ Plexo |
| `CARO_GAME_API_INTERNAL_URL` | URL nội bộ cho Server Component trên server |
| `SESSION_COOKIE_NAME` | Tên cookie phiên của môi trường (đọc lúc chạy, trong `middleware.ts`) |
