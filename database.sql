-- CONTEXTAI | Chủ đề 17: Quản lý State & Session ứng dụng Web AI
-- Import file này một lần trong phpMyAdmin (cài mới).
-- Không chứa API key hay dữ liệu người dùng thật.
CREATE DATABASE IF NOT EXISTS context_ai_v2 CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE context_ai_v2;

CREATE TABLE IF NOT EXISTS users (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  full_name VARCHAR(120) NOT NULL,
  email VARCHAR(191) NOT NULL UNIQUE,
  password_hash VARCHAR(255) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  last_login_at DATETIME NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS conversations (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  title VARCHAR(180) NOT NULL DEFAULT 'Cuộc trò chuyện mới',
  pinned_memory TEXT NULL,
  context_budget_tokens INT NOT NULL DEFAULT 6000,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  INDEX idx_owner_recent (user_id, updated_at),
  CONSTRAINT fk_conversation_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS messages (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  conversation_id INT UNSIGNED NOT NULL,
  role ENUM('user','assistant') NOT NULL,
  content MEDIUMTEXT NOT NULL,
  response_mode ENUM('user','demo','ai','sample') NOT NULL DEFAULT 'user',
  request_id CHAR(36) NULL,
  reply_to BIGINT UNSIGNED NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uq_message_request (conversation_id, request_id),
  UNIQUE KEY uq_message_reply (conversation_id, reply_to),
  INDEX idx_chat_messages (conversation_id, id),
  CONSTRAINT fk_message_conversation FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS context_logs (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  conversation_id INT UNSIGNED NOT NULL,
  triggered_by_message_id BIGINT UNSIGNED NOT NULL,
  included_message_ids TEXT NOT NULL,
  included_count INT UNSIGNED NOT NULL,
  dropped_count INT UNSIGNED NOT NULL,
  used_tokens INT UNSIGNED NOT NULL,
  budget_tokens INT UNSIGNED NOT NULL,
  snapshot_json MEDIUMTEXT NOT NULL,
  actual_input_tokens INT UNSIGNED NULL,
  actual_output_tokens INT UNSIGNED NULL,
  response_mode ENUM('demo','ai','failed') NOT NULL DEFAULT 'demo',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_context_recent (conversation_id, id),
  CONSTRAINT fk_context_conversation FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE,
  CONSTRAINT fk_context_trigger FOREIGN KEY (triggered_by_message_id) REFERENCES messages(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Tài khoản minh họa: demo@contextai.local / demo123 (đổi trước khi đưa lên mạng)
INSERT INTO users (full_name, email, password_hash)
SELECT 'Người dùng Demo', 'demo@contextai.local', '$2y$12$Up4jFdtQt9MWABLCC1oJZu8zh04maJ.yUjkdp/SofKxkMZTIGWEJ.'
WHERE NOT EXISTS (SELECT 1 FROM users WHERE email='demo@contextai.local');

-- Hội thoại minh họa: chỉ thêm khi tài khoản demo chưa có hội thoại.
INSERT INTO conversations (user_id, title, pinned_memory, context_budget_tokens)
SELECT u.id, 'Khám phá Context Window', 'Dự án này dùng PHP Session để lưu trạng thái đăng nhập và MySQL để lưu lịch sử.', 6000
FROM users u WHERE u.email='demo@contextai.local'
  AND NOT EXISTS (SELECT 1 FROM conversations c WHERE c.user_id=u.id);

INSERT INTO messages (conversation_id, role, content, response_mode)
SELECT c.id, 'user', 'Context Window trong chatbot là gì?', 'user'
FROM conversations c JOIN users u ON u.id=c.user_id
WHERE u.email='demo@contextai.local' AND c.title='Khám phá Context Window'
  AND NOT EXISTS (SELECT 1 FROM messages m WHERE m.conversation_id=c.id);
INSERT INTO messages (conversation_id, role, content, response_mode)
SELECT c.id, 'assistant', 'Đây là câu trả lời mẫu được lưu sẵn trong MySQL: Context Window là phần nội dung hội thoại gần đây được chọn để gửi cho mô hình, không phải toàn bộ lịch sử. PHP Session giúp nhớ người dùng đang đăng nhập và cuộc trò chuyện đang mở.', 'sample'
FROM conversations c JOIN users u ON u.id=c.user_id
WHERE u.email='demo@contextai.local' AND c.title='Khám phá Context Window'
  AND (SELECT COUNT(*) FROM messages m WHERE m.conversation_id=c.id)=1;
