# Caro_Game_Service

**BE (Go)** · module `caro-game-service` · route `api-plexo.thanhldt.site/caro-game` (local `http://localhost:8003/caro-game`) · OpenAPI `/caro-game/docs`

Quy ước chung: [`architecture.md` → B](../architecture.md#b-quy-ước). Tài liệu này chỉ nêu phần riêng của repo.

## Mục đích

Toàn bộ nghiệp vụ game Caro: người chơi (tham chiếu User của `Admin_Service`), engine trận đấu, bot, ghép trận online (hàng chờ / phòng), realtime qua WebSocket, lịch sử trận và thống kê.

## Tính năng

- Chơi với bot (người chơi cầm X, đi trước).
- Chơi online: hàng chờ ghép ngẫu nhiên, hoặc tạo phòng có mã 6 ký tự để mời bạn.
- Đồng hồ lượt phía server (hết giờ → thua), đầu hàng, kết nối lại không mất trận (kể cả khi restart service).
- Lịch sử trận đã kết thúc, xem lại từng nước; thống kê cá nhân và thống kê tổng quan / theo ngày.

## API

Mọi API cần đăng nhập (cookie phiên hoặc Bearer, verify qua `Admin_Service`).

| Method | Path | Mô tả |
|---|---|---|
| GET | `/caro-game/v1/me` | User đang đăng nhập + Player + thống kê thắng / thua / hòa. Lần đầu vào game tạo Player tham chiếu User |
| GET | `/caro-game/v1/matches?page&page_size&mode=pvp\|bot` | Lịch sử trận đã kết thúc của mình (mới nhất trước) |
| GET | `/caro-game/v1/matches/{uuid}` | Chi tiết trận kèm toàn bộ nước đi; chỉ người tham gia xem được |
| GET | `/caro-game/v1/stats/overview` | Số người chơi, số trận (theo chế độ, kết quả), trận đang chơi, số người trong hàng chờ |
| GET | `/caro-game/v1/stats/matches/daily?from&to&tz` | Số trận kết thúc theo ngày và chế độ (mặc định 7 ngày, tối đa 90; `tz` múi giờ IANA, mặc định UTC; ngày trống trả 0) |
| GET | `/caro-game/v1/ws` | WebSocket chơi game (giao thức bên dưới) |

API thống kê chỉ trả số liệu tổng hợp, không có dữ liệu cá nhân; khi có phân quyền chỉ cần đổi middleware của `StatsHandler`. Mã lỗi: `STATS_INVALID_RANGE`, `STATS_INVALID_TIMEZONE`.

### WebSocket `/caro-game/v1/ws`

- **Xác thực trước khi upgrade**: token như REST; `Origin` phải nằm trong `http.cors_allowed_origins`. Lỗi → HTTP 401 / 403, không upgrade.
- **Message**: `{"type", "id", "payload"}` (client → server, `id` tùy chọn) và `{"type", "reply_to", "payload"}` (server → client).

| Client → Server | Payload |
|---|---|
| `bot.start` | `{"level": "normal"}` — tự rời hàng chờ / hủy phòng nếu có |
| `queue.join` / `queue.leave` | — Vào / rời hàng chờ; có người đang chờ thì ghép ngay |
| `room.create` | — Tạo phòng (hoặc trả về phòng đang có) → `room.created` |
| `room.join` | `{"code"}` — không phân biệt hoa thường |
| `room.leave` | — Hủy phòng của mình → `room.left` |
| `match.move` | `{"match_uuid", "seq", "x", "y"}` — `seq` = số nước đã đi + 1 |
| `match.resign` | `{"match_uuid"}` |
| `match.sync` | `{"match_uuid"}` → nhận `match.state` |

| Server → Client | Payload |
|---|---|
| `session.ready` | `{"active_match_uuid"}` — ngay sau khi kết nối; khác null thì gửi `match.sync` |
| `match.started` / `match.state` | Toàn bộ trạng thái: `match_uuid, mode, board_size, win_length, you, players, moves, turn, turn_deadline, status, result, end_reason, winning_line` |
| `match.moved` | `{"match_uuid", "seq", "x", "y", "symbol", "next_turn", "turn_deadline"}` (với bot: 2 message) |
| `match.ended` | `{"match_uuid", "result", "reason", "winning_line"}` |
| `queue.joined` / `queue.left` | `{}` |
| `room.created` / `room.left` | `{"code", "expires_at"}` / `{"code"}` — mã bỏ ký tự dễ nhầm (0/O, 1/I/L) |
| `opponent.disconnected` / `opponent.reconnected` | `{"match_uuid"}` |
| `error` | `{"code", "message"}` — mã như REST (`MATCH_NOT_YOUR_TURN`, `MATCH_STALE_STATE`…) |

## Luồng vận hành

- **Ghép trận**: mỗi User chỉ ở một nơi — vào hàng chờ thì hủy phòng của mình và ngược lại; đang có trận thì không vào hàng chờ / phòng (`PLAYER_ALREADY_IN_MATCH`). Ghép xong cả hai nhận `match.started`, quân X (đi trước) chọn ngẫu nhiên. Đóng kết nối cuối cùng → tự rời hàng chờ và hủy phòng. Lỗi: `ROOM_NOT_FOUND`, `ROOM_SELF_JOIN`.
- **Lượt đi**: server kiểm tra lượt + `seq` (chống gửi trùng / trạng thái cũ), áp luật, đặt hẹn giờ lượt `game.turn_timeout` (lượt bot không tính giờ). Hết giờ → thua (`reason: timeout`).
- **Kết thúc**: ghi trận + nước đi vào Postgres trong một transaction rồi xóa khỏi Redis. Lưu lỗi → giữ trạng thái và thử lại khi service khởi động.
- **Kết nối lại / restart**: trạng thái trận nằm trong Redis; khi khởi động service khôi phục trận đang chơi và đặt lại hẹn giờ lượt.
- **Phiên đăng nhập**: verify lại mỗi nước đi và mỗi 60s; phiên hết hạn → `error AUTH_UNAUTHENTICATED` rồi đóng kết nối mã `4401`. Server ping mỗi 20s.
- **Luật** (`game` trong `config.json`): bàn `board_size` (15), thắng khi ≥ `win_length` (5) quân liên tiếp, `block_both_ends` (chặn hai đầu, mặc định tắt), hòa khi kín bàn.

## Dữ liệu

Postgres `plexo_caro_game` (user `user_plexo_caro_game`):

| Bảng | Cột chính |
|---|---|
| `players` | `uuid`, `user_uuid` (unique, tham chiếu User của Admin_Service), `created_at` |
| `matches` | `uuid`, `mode` (`pvp` / `bot`), `board_size`, `win_length`, `player_x_uuid`, `player_o_uuid`, `bot_level`, `result` (`x_win` / `o_win` / `draw`), `end_reason` (`five_in_row` / `timeout` / `resign` / `board_full`), `winning_line`, `move_count`, `started_at`, `ended_at` |
| `match_moves` | `match_uuid`, `seq`, `x`, `y`, `symbol`, `played_at` |

Redis (ACL user dùng chung `user_plexo`, prefix `caro:`) — chỉ dữ liệu đang diễn ra:

| Key | Nội dung |
|---|---|
| `caro:match:<uuid>`, `caro:matches:active` | Trạng thái trận đang chơi (hết hạn sau `game.state_ttl`), tập trận đang chơi |
| `caro:user_match:<user_uuid>` | Trận đang chơi của User |
| `caro:queue`, `caro:queue_entry:<user_uuid>` | Hàng chờ (sorted set theo thời điểm vào) và thông tin người chờ |
| `caro:room:<code>`, `caro:user_room:<user_uuid>` | Phòng chờ (hết hạn sau `game.room_ttl`, mặc định 5 phút) |

## Cấu hình chính (`config.json`)

| Khóa | Ý nghĩa |
|---|---|
| `database.*`, `redis.*` | Kết nối Postgres / Redis bằng user riêng của service (cùng dạng với Admin_Service) |
| `auth.cookie_name` | Khớp cookie phiên của môi trường |
| `services.admin.base_url`, `timeout` | Gọi `Admin_Service` qua network nội bộ (`http://admin_service:8000/admin/v1` trên server) |
| `game.*` | `board_size`, `win_length`, `block_both_ends`, `turn_timeout` (30s), `state_ttl` (2h), `room_ttl` (5m) |

## Cấu trúc riêng

```
internal/caro/         Domain thuần, không IO: board.go, rule.go (luật thắng), bot/ (bot heuristic) + test
internal/model/        player.go, match.go (Postgres), match_state.go (Redis), matchmaking.go (hàng chờ, phòng), stats.go
internal/dto/          player.go, match.go, stats.go (REST), realtime.go (message WebSocket)
internal/service/      player, match (engine trận đấu), matchmaking, history, stats, scheduler.go (hẹn giờ lượt), errors.go
internal/repository/   iplayer, imatch, imatch_state, iqueue, iroom, istats · db/ (player, match, stats) · redis/ (match_state, queue, room)
internal/api/v1/       player.go (/me), match.go, stats.go, realtime.go + realtime_hub.go (WebSocket)
```

- Chạy **một instance** (khóa trận, hẹn giờ, kết nối WebSocket trong bộ nhớ) — xem [Giới hạn hiện tại](../architecture.md#7-giới-hạn-hiện-tại).
