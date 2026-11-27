# ContextAI V2 — Chủ đề 17

**Quản lý State & Session trong ứng dụng Web AI: Lưu giữ ngữ cảnh cuộc trò chuyện (Context Window Management) với PHP Session & MySQL.**

## 1. Mục tiêu và phạm vi

- State giao diện: trang đang mở, hội thoại đang chọn, trạng thái gửi yêu cầu. JavaScript cập nhật giao diện; máy chủ vẫn xác thực quyền với từng request.
- PHP Session: `user_id`, `active_conversation_id`, thời điểm đăng nhập, hoạt động gần nhất, CSRF token và giới hạn gửi. Không lưu toàn bộ hội thoại trong session.
- MySQL: tài khoản, cuộc trò chuyện, tin nhắn nguyên bản, ghi nhớ ghim và snapshot ngữ cảnh mỗi lần tạo phản hồi.
- Context Window: chọn chuỗi tin mới nhất theo ngân sách, rút gọn tin cũ quá dài, tự động trích lược một số tin đã bị loại, dự trù đầu ra. Người dùng có thể quan sát cửa sổ và snapshot trong giao diện.
- AI thật qua OpenAI Chat Completions khi được cấu hình; demo cục bộ theo quy tắc để minh họa ghi nhớ khi không có API key. Demo không phải LLM và không trả lời được mọi câu hỏi.

## 2. Cài đặt

Xem `BAT_DAU_TAI_DAY.txt`. Yêu cầu PHP 7.3+ (bản tương thích localhost; PHP 7.3 đã hết hỗ trợ bảo mật), PDO MySQL, Session, MySQL 5.7 hoặc 8 hoặc MariaDB hỗ trợ InnoDB và GET_LOCK; cURL cần cho AI thật. WampServer hoặc XAMPP là môi trường localhost. Không cần Node.js để chạy website.

Import `database.sql` vào phpMyAdmin. Database mới `context_ai_v2` tách khỏi bản cũ `context_ai`, không di chuyển dữ liệu cũ tự động. Tài khoản mẫu `demo@contextai.local` / `demo123` chỉ dùng cho localhost. Có thể đăng ký tài khoản khác.

Nếu MySQL có mật khẩu/port khác, sao chép `config.local.example.php` thành `config.local.php` rồi chỉnh thông số. Không chia sẻ file này. Mở trang kiểm tra `kiem_tra_database.php` để xác nhận môi trường.

### AI thật (tùy chọn khi trình diễn)

Điền `ai_api_key` ở cấu hình local hoặc đặt biến môi trường `AI_API_KEY`. Mặc định `gpt-4o-mini`, có thể chọn model tương thích Chat Completions, `max_completion_tokens` và có cửa sổ đủ lớn (ít nhất 12.000 token). API key phải hợp lệ, có quyền truy cập model, kết nối Internet và hạn mức. Không có key thì dùng demo; không tự động giả mạo kết quả AI khi API lỗi. Giao diện chỉ thông báo đã cấu hình, không khẳng định kết nối đã thành công trước khi gọi API.

## 3. Kiến trúc và ERD

```mermaid
flowchart TD
    A[Trình duyệt JavaScript] -->|Cookie và JSON| B[PHP API]
    B --> C[PHP Session: user_id và active_conversation_id]
    B --> D[(MySQL: lịch sử đầy đủ)]
    D --> E[Context Window: chọn và trích lược]
    E --> F[AI API hoặc DEMO]
    F --> B
    B -->|Lưu phản hồi và snapshot| D
    B --> A
```

```mermaid
erDiagram
    USERS ||--o{ CONVERSATIONS : owns
    CONVERSATIONS ||--o{ MESSAGES : contains
    CONVERSATIONS ||--o{ CONTEXT_LOGS : records
    MESSAGES ||--o{ CONTEXT_LOGS : triggers
```

| Bảng | Khóa và dữ liệu chính |
|---|---|
| users | id PK, email UNIQUE, password_hash |
| conversations | id PK, user_id FK, title, pinned_memory, context_budget_tokens |
| messages | id PK, conversation_id FK, role, content, response_mode, request_id, reply_to |
| context_logs | id PK, conversation_id FK, triggered_by_message_id FK, snapshot_json, số tin chọn/loại, token ước tính, token thật khi API trả usage |

`request_id` và `reply_to` có ràng buộc UNIQUE theo hội thoại, chống trùng câu hỏi và phản hồi. Xóa hội thoại sẽ xóa lịch sử và log liên quan bằng khóa ngoại CASCADE.

## 4. Thuật toán Context Window

1. MySQL lấy tối đa 500 tin mới nhất và tổng số tin. Không xóa tin khỏi MySQL.
2. Chọn ngân sách 3.000–12.000 token ước tính; dự trù 1.024 token đầu ra. Tính cả system prompt, ghi nhớ, phần bọc trích lược và phần đệm giao thức.
3. Ưu tiên tin mới nhất. Nếu câu hỏi hiện tại không thể vừa ngân sách, yêu cầu tăng ngân sách/rút ngắn trước khi lưu hoặc gọi API. Tin cũ quá dài được rút gọn UTF-8 an toàn, có đánh dấu. Cửa sổ trực tiếp giữ thứ tự cũ đến mới, không bỏ qua một tin ở giữa.
4. Dành một phần ngân sách để trích lược tự động các tin ngoài cửa sổ, ưu tiên nội dung có thông tin như tên và dự án; các đoạn được sắp lại theo thứ tự. Trích lược là đoạn nguyên văn rút gọn có ID nguồn, không phải tóm tắt ngữ nghĩa bằng LLM. Ghi nhớ và trích lược được đưa vào vai trò user như dữ liệu tham chiếu.
5. Kiểm tra invariant `used_tokens + output_reserve <= budget_tokens` trước khi gửi. Lưu snapshot vào context_logs; lưu usage thực tế từ API nếu có. Lịch sử gốc không thay đổi khi đổi ngân sách.

**Giới hạn:** Bộ đếm sử dụng số byte UTF-8 cộng phần đệm ước tính (16 mỗi tin, 32 chung), không phải tokenizer BPE của model và không cam kết trùng số token thực tế. Đây là ước lượng bảo thủ để chạy không cần Composer hoặc dịch vụ tokenizer. Token thực tế được ghi lại khi AI API trả usage. Trích lược có giới hạn dung lượng và phạm vi 500 tin; không đảm bảo nhớ mọi chi tiết vô hạn. Ghi nhớ ghim tối đa 800 byte UTF-8. Đây là ngân sách ứng dụng, không phải kích thước tối đa của model.

## 5. Luồng Session và đồng thời

- Khi đăng ký/đăng nhập thành công: đổi Session ID, CSRF, đặt lại thời gian bắt đầu và hoạt động. Hết hạn sau 30 phút không hoạt động hoặc 8 giờ tuyệt đối; kiểm tra trên mỗi API request. Cookie HttpOnly, SameSite=Lax, Secure khi HTTPS.
- Đăng xuất tạo phiên ẩn danh mới, không xóa lịch sử. Đăng nhập lại tải lịch sử theo user_id.
- Mỗi API hội thoại dùng ID tường minh, kiểm tra chủ sở hữu. PDO prepared statements tránh ghép đầu vào vào SQL. Password lưu dạng hash; thao tác ghi yêu cầu POST + CSRF.
- `GET_LOCK` theo database và hội thoại, lấy trước send/retry/save/delete/rename. Khóa giữ xuyên suốt yêu cầu AI, giải phóng khi request kết thúc. Session được mở khóa trước khi chờ AI để request khác không bị chặn. Gửi cùng request ID được nhận diện; phản hồi chỉ có một bản ghi cho mỗi câu hỏi. Nếu AI thất bại, câu hỏi vẫn được lưu và có nút thử lại; không gửi câu mới cho tới khi xử lý câu đang chờ. Retry phải chỉ rõ ID câu hỏi.
- Phản hồi và cập nhật log được ghi trong cùng transaction. Khi lỗi DB, rollback phần đang ghi. Không thể bảo đảm nhà cung cấp API không tính phí hai lần nếu kết nối bị ngắt sau khi nhà cung cấp xử lý; chống trùng ở dữ liệu ứng dụng.

## 6. Kịch bản thuyết trình

1. Đăng nhập, mở Trạng thái Session, xem thời gian phiên và ID hội thoại.
2. Tạo chat, gửi “Tôi tên là An.”, rồi “Tên tôi là gì?”. Demo phải trả lời An. Với API thật, thử câu hỏi nối tiếp đa dạng.
3. Đặt ngân sách 3.000, gửi nhiều tin và quan sát ngữ cảnh bị giới hạn. Tin cũ vẫn còn trong Lịch sử. Xem trích lược và snapshot lần gửi cuối.
4. Thêm ghi nhớ ghim (ví dụ “Tôi tên là An.”), kiểm tra mục ngữ cảnh. Thử tăng ngân sách để xem số tin được chọn.
5. Đăng xuất, đăng nhập lại: lịch sử giữ nguyên nhưng phiên mới. Tạo tài khoản khác để xác nhận không thể mở hội thoại của tài khoản trước.
6. Khi dùng AI thật, xem token API thực tế và trạng thái thành công/thất bại ở log.

## 7. Kiểm thử

- `php tests/context_window_test.php`: unit test thuật toán, demo nhớ tên, Unicode, Session expiration và 250 trường hợp sinh ngẫu nhiên cố định seed.
- `node --check assets/app.js`: kiểm tra cú pháp JavaScript.
- `python tests/integration_test.py http://localhost/ContextAI`: cần WampServer hoặc XAMPP và database v2, chế độ demo, tạo dữ liệu thử và xóa hội thoại thử; tài khoản test vẫn còn trong users. Kiểm tra CSRF, đăng nhập, gửi chống trùng, nhớ tên, quyền sở hữu, retry, đăng xuất và lưu lịch sử.
- `KET_QUA_KIEM_THU.txt`: ghi kết quả thực sự đã chạy trong môi trường tạo ZIP. Không đánh dấu đạt những kiểm thử chưa chạy.

## 8. Triển khai và bảo mật

Dự án là đồ án localhost, không phải hệ thống production đã được kiểm toán. Nếu triển khai công khai: loại bỏ tài khoản demo và trang kiểm tra, đặt secret ngoài webroot, dùng HTTPS, giới hạn tốc độ theo tài khoản/IP ở máy chủ, đặt quyền DB tối thiểu, backup và cấu hình riêng tư. `.htaccess` hỗ trợ bảo vệ file trên Apache khi AllowOverride phù hợp; không thay thế cấu hình webserver. Không cung cấp dữ liệu cá nhân nhạy cảm trong hội thoại gửi tới dịch vụ AI.
