# PHASE 1 — Nền tảng hệ sinh thái Plexo & Game Caro

> **Lưu trữ** — ảnh chụp tại thời điểm Phase 1, không cập nhật theo thay đổi sau này (tham chiếu tới `CLAUDE.md` mục 6, `Plexo/README.md`, `Plexo/infrastructure`… là bố cục cũ). Tài liệu hiện hành: `docs/` — kiến trúc và quy ước ở `docs/architecture.md` (quy ước: phần B), chạy local `docs/development.md`, triển khai `docs/deployment.md`; khi mâu thuẫn, `docs/` thắng.

> Đặc tả task cho Claude Code. Đọc kèm `.claude/CLAUDE.md` của workspace Plexo. Khi hai tài liệu mâu thuẫn, **dừng lại và hỏi**.

---

## 0. Mục tiêu

Ứng dụng chính của Plexo **chưa được lên kế hoạch** ở phase này. Phase 1 dựng phần nền tối thiểu của hệ sinh thái và một ứng dụng mở rộng đầu tiên là **game Caro**:

1. Một service quản lý **User dùng chung** và **xác thực tập trung** cho mọi ứng dụng trong hệ sinh thái.
2. Một service riêng cho **game Caro**: chơi online với người, chơi với bot, lịch sử trận đấu, API thống kê.
3. Giao diện **ứng dụng chính** ở mức tối thiểu: đăng nhập, đăng xuất, danh sách ứng dụng mở rộng.
4. Giao diện **game Caro**, đăng nhập thông qua ứng dụng chính.

---

## 1. Repository tạo mới

| Repository | Loại | Vai trò |
|---|---|---|
| `Admin_Service` | BE (Go) | Quản lý User dùng chung, xác thực (login / logout / verify), và các resource dùng chung phát sinh sau này. |
| `Caro_Game_Service` | BE (Go) | Quản lý phiên chơi, tham chiếu User, lịch sử trận, bot, matchmaking, API thống kê. |
| `Plexo_UI` | FE (Next.js) | Giao diện ứng dụng chính. Phase 1 gồm: login, logout, danh sách ứng dụng mở rộng (hiện chỉ có Caro). |
| `Caro_Game_UI` | FE (Next.js) | Giao diện game Caro. |

Sau khi tên và kiến trúc được duyệt ở **Checkpoint 1** (mục 7), cập nhật bảng repository trong `.claude/CLAUDE.md` theo quy trình ở mục 3 của file đó.

---

## 2. Kiến trúc tổng thể

```
                 ┌──────────────┐   login/logout   ┌─────────────────┐
   Người dùng ─▶ │  Plexo_UI    │ ───────────────▶ │  Admin_Service  │
                 └──────┬───────┘                  │  (User + Auth)  │
                        │ chuyển sang app          └────────▲────────┘
                        │ kèm thông tin đăng nhập           │ /verify
                        ▼                                   │ /get-user-by-id
                 ┌──────────────┐  REST + realtime ┌────────┴────────┐
                 │ Caro_Game_UI │ ───────────────▶ │Caro_Game_Service│
                 └──────────────┘                  └─────────────────┘
```

**Nguyên tắc:**
- **Mỗi service một database độc lập.** Không service nào đọc trực tiếp database của service khác. Mọi trao đổi dữ liệu đi qua API.
- `Admin_Service` là **nguồn sự thật duy nhất** về thông tin User.
- Các service khác chỉ lưu **tham chiếu** (`user_uuid`) cùng dữ liệu nghiệp vụ của riêng mình.

---

## 3. Yêu cầu chi tiết

### 3.1 `Admin_Service`

**User**
- Quản lý User dùng chung cho toàn hệ sinh thái. User đăng nhập ở một ứng dụng thì khi chuyển sang ứng dụng khác không phải tạo lại tài khoản hay đăng nhập lại.
- API lấy User theo ID (`/get-user-by-id`) để các service khác gọi khi cần.

**Authentication** (phase này **chưa có authorization** / phân quyền)
- `login`: xác thực thông tin đăng nhập, trả về token.
- `logout`: vô hiệu hóa phiên đăng nhập.
- `verify`: nhận token, kiểm tra hợp lệ và trả về **đầy đủ thông tin User**.
- Token phải verify được khi người dùng ở các ứng dụng khác nhau.

**Mở rộng sau này:** cấu trúc code phải dễ thêm các resource dùng chung khác.

### 3.2 `Caro_Game_Service`

**Tham chiếu User**
- Lần đầu một User đã đăng nhập vào game Caro, service tạo một bản ghi tham chiếu (`user_uuid` từ `Admin_Service`) trong database của mình.
- Mọi dữ liệu game của User (trận đấu, kết quả, thống kê) gắn với tham chiếu này để dễ truy vết và báo cáo.

**Lấy thông tin User (cross-service)**
- Cần thông tin đầy đủ của User đang đăng nhập (để hiển thị trên UI) → gọi `/verify` của `Admin_Service` bằng token của request.
- Cần thông tin của User khác (ví dụ đối thủ, User trong lịch sử trận) → lấy `user_uuid` rồi gọi `/get-user-by-id` của `Admin_Service`.

**Gameplay**
- Quản lý phiên chơi (session / trận đấu).
- **Chơi online**: ghép cặp hai người chơi, đồng bộ nước đi theo thời gian thực.
- **Chơi với bot**: bot chạy phía server.
- **Lịch sử trận đấu**: lưu đủ dữ liệu để xem lại.

**Giao thức realtime:** Claude Code đề xuất ở Checkpoint 1.
- Lưu ý: trình duyệt **không mở được kết nối TCP/UDP thô**. Với client web, lựa chọn thực tế là WebSocket (hoặc SSE + HTTP).
- Đề xuất cần nêu: giao thức, format message, cách xử lý mất kết nối / kết nối lại, cách server xác thực kết nối realtime.

**API thống kê / giám sát**
- Expose API xem thông tin và thống kê (số trận, số người chơi, kết quả…), phục vụ giao diện Admin giám sát sau này.
- Phase này **không làm** giao diện Admin.

### 3.3 `Plexo_UI`

- **Login**, **Logout**.
- **Danh sách ứng dụng mở rộng**: phase này chỉ có game Caro. Bấm vào thì chuyển sang `Caro_Game_UI` ở trạng thái đã đăng nhập.
- Chat, bạn bè, bài viết, video, gán ứng dụng… là tính năng tương lai, **không làm** ở phase này.

### 3.4 `Caro_Game_UI`

- Giao diện chơi Caro: **chơi với bot**, **chơi online ghép với người**, **lịch sử trận đấu**.
- Truy cập khi **chưa đăng nhập** → chuyển hướng sang `Plexo_UI` để đăng nhập → quay lại `Caro_Game_UI` ở trạng thái đã đăng nhập và được liên kết User (mục 3.2).

---

## 4. Luồng nghiệp vụ chính

Claude Code mô tả chi tiết các luồng này (kèm sơ đồ tuần tự) ở Checkpoint 1.

1. **Đăng nhập tại `Plexo_UI`** → `Admin_Service` trả token → `Plexo_UI` lưu phiên.
2. **Chuyển từ `Plexo_UI` sang `Caro_Game_UI`** → `Caro_Game_UI` nhận được trạng thái đăng nhập.
   - Nêu rõ cách truyền thông tin đăng nhập giữa hai ứng dụng (khác origin / port). **Không truyền token dài hạn qua query string.** Ví dụ, có thể dùng mã dùng một lần rồi đổi lấy token.
3. **Truy cập `Caro_Game_UI` khi chưa đăng nhập** → chuyển sang `Plexo_UI` kèm địa chỉ quay lại → đăng nhập → quay về.
4. **Lần đầu vào game** → `Caro_Game_Service` tạo tham chiếu User.
5. **Chơi online**: ghép cặp → tạo trận → trao đổi nước đi → kết thúc trận → lưu lịch sử.
6. **Chơi với bot**: tạo trận → người đi → bot đi → kết thúc trận → lưu lịch sử.
7. **Logout** → phiên vô hiệu ở mọi ứng dụng (hoặc nêu rõ giới hạn nếu không làm được ở phase này).

---

## 5. Tiêu chuẩn Backend (Go)

### 5.1 Kiến trúc chung cho mọi service

Claude Code **tự đề xuất** cấu trúc project Go (ở Checkpoint 1) theo các yêu cầu:

- **Một kiến trúc chung** áp dụng cho mọi service hiện tại và sau này.
- **Các thành phần là tùy chọn**: service nào không expose API thì không có tầng handler HTTP; service chỉ chạy worker consume message thì chỉ có tầng worker; và ngược lại.
- Phân tầng rõ ràng: entry point, cấu hình, transport (HTTP / realtime / worker), nghiệp vụ, truy cập dữ liệu, client gọi service khác.
- Nêu rõ cách chia sẻ code chung giữa các service (thư viện chung hay mỗi service tự chứa) và lý do chọn.
- Recommend sử dụng Huma API với các service cần expose API, bun cho ORM.

### 5.2 Quy ước

- Cấu hình lấy từ biến môi trường, có file `.env.example`. Không hardcode.
- Format response API, mã lỗi và cách xử lý lỗi thống nhất giữa các service.
- Logging có cấu trúc.
- Database migration được quản lý bằng code.
- Có test cho phần nghiệp vụ quan trọng: xác thực, luật thắng / thua Caro, bot.
- Mỗi service có `Dockerfile`.

### 5.3 Chạy local (DevOps)

- Có cách chạy toàn bộ hệ thống ở local (ví dụ `docker-compose`): 4 repo + các database.
- Tuân thủ các lưu ý DevOps trong `.claude/CLAUDE.md`.

---

## 6. Tiêu chuẩn Frontend (áp dụng cho `Plexo_UI` và `Caro_Game_UI`)

### 6.1 Công nghệ (bắt buộc)

- Next.js 15 (App Router, thư mục `src/`), React 19, TypeScript strict
- Tailwind CSS 3 + `tailwind-merge` + `clsx`, icon `lucide-react`, `next-themes` (dark mode)
- `@tanstack/react-query` v5 cho gọi API và cache
- `next-intl` cho i18n (`vi`, `en`). Không hardcode text trên UI.
- `formik` + `yup` cho form
- `pnpm`, ESLint 9 (flat config) + Prettier (`prettier-plugin-tailwindcss`)
- **Không thêm thư viện ngoài danh sách trên khi chưa hỏi.** Với realtime, ưu tiên API WebSocket có sẵn của trình duyệt. Nếu cần thư viện, hỏi trước.

### 6.2 Kiến trúc: Atomic Design

Toàn bộ UI component dùng chung nằm trong `src/components`, chia đúng 4 tầng:

| Tầng | Nội dung | Ví dụ |
|---|---|---|
| `atoms/` | Phần tử nhỏ nhất, không logic nghiệp vụ, không gọi API | Button, Input, Label, Icon, Badge, Spinner |
| `molecules/` | Ghép từ atoms, một chức năng nhỏ | FormField (Label + Input + lỗi), SearchBox, Pagination |
| `organisms/` | Ghép từ molecules / atoms, một khối UI hoàn chỉnh | Header, Sidebar, DataTable, Modal, Card list |
| `templates/` | Bố cục trang, nhận dữ liệu qua props, không gọi API | Layout trang |

**Quy tắc:**
- Tầng dưới **không được import** tầng trên (atom không import molecule…). Tự kiểm tra quy tắc này.
- Component atomic chỉ nhận props: không gọi API, không đọc store. Dữ liệu được truyền xuống từ trang.
- Mỗi tầng có `index.ts` để export.
- Không tạo thư mục component song song (không có `components/ui`, `components/common`, `shared/`, `non-shared/`).

**Logic theo tính năng** nằm trong `src/features/<ten-tinh-nang>/`:
- `api.ts` (gọi API), `queries.ts` (hook react-query), `types.ts`
- `hooks/` (nếu cần)
- `components/` (component chỉ dùng riêng cho tính năng, được dùng atoms / molecules / organisms)

**Route** nằm trong `src/app/`, dùng route group (`(public)`, `(dashboard)`…). `page.tsx` chỉ lấy dữ liệu từ features rồi ráp vào template, giữ thật mỏng.

**Phần dùng chung khác** (mỗi loại chỉ có **một** nơi):
- `src/lib/`: API client, utils, constants, cấu hình i18n
- `src/hooks/`: hook dùng chung
- `src/types/`: type dùng chung

### 6.3 Quy ước code

- Tên file component PascalCase, hook đặt tên `useXxx`, mỗi component một file.
- Chỉ đánh `"use client"` ở component thật sự cần (state, event, hook trình duyệt). Ưu tiên Server Component.
- Cấu hình (API URL, key…) lấy từ biến môi trường, có `.env.example`. Không hardcode.
- Một API client dùng chung (fetch wrapper) xử lý token, lỗi, và ném lỗi theo một chuẩn thống nhất.
- Responsive từ mobile. Mọi màn hình có trạng thái loading / empty / error.

---

## 7. Thứ tự triển khai & checkpoint

**Không bắt đầu code trước khi Checkpoint 1 được duyệt.**

### Checkpoint 1 — Thiết kế (chờ duyệt)
Trình bày:
- Cấu trúc project Go chung (mục 5.1), kèm cây thư mục mẫu.
- Lựa chọn database và lý do.
- Thiết kế token, luồng đăng nhập liên ứng dụng (mục 4), sơ đồ tuần tự.
- Giao thức realtime cho game và format message (mục 3.2).
- Danh sách API của từng service (method, path, request, response).
- Schema database của từng service.
- Với mỗi FE: cây thư mục dự kiến, danh sách component theo từng tầng atomic, danh sách route.
- Đề xuất cho các câu hỏi mở ở mục 9.

### Các bước triển khai (sau khi duyệt)
1. Khởi tạo 4 repository và cấu hình chung (lint, format, env, Dockerfile, docker-compose). Cập nhật `.claude/CLAUDE.md`.
2. `Admin_Service`: User + login / logout / verify / get-user-by-id.
3. `Plexo_UI`: khởi tạo (lint / prettier / tailwind / i18n / react-query), login, logout, danh sách ứng dụng.
4. `Caro_Game_Service`: tham chiếu User, logic Caro, chơi với bot, lịch sử trận.
5. `Caro_Game_UI`: luồng đăng nhập qua `Plexo_UI`, chơi với bot, lịch sử trận.
6. Chơi online: matchmaking + realtime (BE và FE).
7. API thống kê của `Caro_Game_Service`.
8. Kiểm thử tích hợp toàn luồng trên local.
9. Tài liệu (mục 8).

Sau mỗi bước, báo cáo theo mục 8 của `.claude/CLAUDE.md` và **chờ xác nhận** trước khi sang bước tiếp theo.

### Kiểm tra sau mỗi bước
- **FE:** `pnpm tsc --noEmit`, `pnpm lint`, `pnpm build`. Phải sạch lỗi.
- **BE:** `go build ./...`, `go vet ./...`, `go test ./...` (cùng linter nếu đã chốt). Phải sạch lỗi.

---

## 8. Tiêu chí hoàn thành (Definition of Done)

- [ ] Chạy được toàn hệ thống ở local bằng một lệnh theo hướng dẫn.
- [ ] Đăng nhập ở `Plexo_UI` → mở Caro → vào game không cần đăng nhập lại.
- [ ] Mở `Caro_Game_UI` khi chưa đăng nhập → được chuyển sang đăng nhập → quay lại đúng game.
- [ ] Chơi trọn một trận với bot. Chơi trọn một trận online giữa hai trình duyệt.
- [ ] Lịch sử trận hiển thị đúng. API thống kê trả về số liệu đúng.
- [ ] Mọi bước kiểm tra ở mục 7 đều sạch.
- [ ] Mỗi repo có `README`: cách chạy, cấu trúc thư mục, quy tắc kiến trúc (với FE: quy tắc atomic), để người và Claude về sau làm theo đúng chuẩn.
- [ ] Tài liệu kiến trúc trong repo `Plexo` và bảng repository trong `.claude/CLAUDE.md` đã cập nhật.
- [ ] Các quy ước đã chốt được ghi vào mục "Quy ước đã thống nhất" của `.claude/CLAUDE.md`.

---

## 9. Câu hỏi mở (đề xuất phương án ở Checkpoint 1)

1. **Tạo tài khoản**: phase này có trang / API đăng ký không, hay User được tạo sẵn (seed)?
2. **Luật Caro**: kích thước bàn cờ? Thắng khi đủ 5 quân liên tiếp, hay áp dụng luật chặn hai đầu?
3. **Bot**: một mức độ hay nhiều mức độ khó?
4. **Chơi online**: ghép ngẫu nhiên theo hàng chờ, mời bạn bằng mã phòng, hay cả hai? Có giới hạn thời gian mỗi nước không?
5. **Danh sách ứng dụng mở rộng** trên `Plexo_UI`: cấu hình tĩnh, hay lưu thành resource trong `Admin_Service`?
6. **API thống kê**: phase này chưa có authorization, vậy bảo vệ các API này thế nào (tạm thời chỉ yêu cầu đăng nhập, hay chỉ mở nội bộ)?
7. **Logout**: đăng xuất ở một ứng dụng có cần đăng xuất ở mọi ứng dụng ngay lập tức không?

---

## 10. Ngoài phạm vi phase 1

- Các tính năng của ứng dụng chính: chat, bạn bè, bài viết, video, gán ứng dụng mở rộng.
- Authorization / phân quyền.
- Giao diện Admin giám sát (chỉ làm API).
- Triển khai lên môi trường staging / production.
