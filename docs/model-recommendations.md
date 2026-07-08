# MyNotebook — Mô Hình Khuyên Dùng Theo Thiết Bị

> Cập nhật: 2026-07-08
> Đối tượng: Người dùng cuối
> Phạm vi: Chọn mô hình AI phù hợp với từng máy

Ứng dụng chạy mô hình AI **hoàn toàn trên máy** (không đám mây). Mỗi máy có ngưỡng
RAM khác nhau, nên chọn đúng mô hình quyết định vừa **chạy được**, vừa **mượt**.
Ứng dụng tự động gợi ý mô hình mặc định theo RAM; tài liệu này giải thích lựa chọn
và cách nâng/hạ cấp thủ công.

Chỉ **một** mô hình chạy tại một thời điểm. Có thể cài sẵn nhiều mô hình và đổi qua
lại trong **Bộ não AI** (đổi mô hình đã được kiểm tra không gây crash trên iPad 8GB).

---

## Danh mục mô hình

| Mô hình | Đĩa | RAM tối thiểu | Tốc độ | Chất lượng | Định danh |
|---|---|---|---|---|---|
| **Qwen3 1.7B** | 1.0 GB | 6 GB | ⚡⚡⚡ | ⭐⭐ | `Qwen3-1.7B-4bit` |
| **Gemma 4 E2B** | 1.6 GB | 6 GB | ⚡⚡ | ⭐⭐⭐ | `gemma-4-e2b-it-4bit` |
| **Qwen3 4B** | 2.3 GB | 8 GB | ⚡ | ⭐⭐⭐⭐ | `Qwen3-4B-4bit` |
| **Qwen3 8B** | 4.5 GB | 16 GB | — | ⭐⭐⭐⭐⭐ | `Qwen3-8B-4bit` |

Ngoài mô hình trò chuyện, ứng dụng luôn nạp thêm **bộ nhúng** (E5 small, ~0.5 GB) để
tìm kiếm theo ngữ nghĩa. Con số "RAM tối thiểu" ở trên đã tính cả bộ nhúng + dư địa
vận hành.

**Lưu ý về mô hình suy luận:** Dòng Qwen3 sinh khối `<think>…</think>` trước câu trả
lời. Ứng dụng ẩn phần này khỏi câu trả lời cuối (xem được nếu muốn), không ảnh hưởng
trích dẫn.

---

## iPad Pro M4 (8 GB) — ĐÃ KIỂM TRA THỰC TẾ

Đây là máy đã dùng để kiểm thử trực tiếp trên thiết bị.

**Khuyên dùng: Qwen3 4B (chất lượng cao).**

- Cho chất lượng trả lời tốt nhất trong tầm chạy được trên 8 GB.
- Đo thực tế: nền tảng ~2.3 GB (trọng số mô hình), đỉnh footprint ~3.2 GB khi trò
  chuyện — an toàn dưới ngưỡng bị hệ điều hành thu hồi bộ nhớ.
- Gần ngưỡng RAM: không còn nhiều dư địa cho ứng dụng nặng khác chạy song song.

**Phương án nhẹ hơn (khi cần nhanh/mát máy hơn):**
- **Gemma 4 E2B** — cân bằng tốc/chất, nhẹ hơn rõ.
- **Qwen3 1.7B** — nhanh nhất, chất lượng cơ bản; hợp câu hỏi ngắn.

**Không dùng:** Qwen3 8B (cần 16 GB) — không đủ RAM trên máy này.

**Về đổi mô hình:** đổi qua lại giữa hai mô hình cỡ 4B (kể cả khi đang mở sổ tay + đã
trò chuyện) đã kiểm tra **không còn crash** — mô hình cũ được giải phóng hoàn toàn
trước khi nạp mô hình mới.

---

## iPhone (8 GB — vd iPhone 16 / dòng A18) — ĐÃ KIỂM TRA THỰC TẾ

**Khuyên dùng: Qwen3 1.7B (nhỏ, cho iPhone).**

- Đo thực tế trên iPhone 16: RAM ~1700 MB, trò chuyện mượt, ổn định.
- Đây là lựa chọn an toàn nhất cho iPhone.

**Đo thực tế — vì sao KHÔNG khuyên các bản lớn hơn trên iPhone 8 GB:**
- **Gemma 4 E2B:** dù file chỉ 1.6 GB, khi nạp trên iPhone đã chiếm ~3.1 GB RAM lúc
  chưa chat (peak ~3.2 GB); **bắt đầu trò chuyện là crash**. iPhone giới hạn bộ nhớ
  cho mỗi ứng dụng chặt hơn iPad dù cùng RAM danh nghĩa — nên mô hình "cân bằng" này
  vượt trần trên iPhone. (Trên iPad 8 GB thì Gemma E2B chạy tốt.)
- **Qwen3 4B:** nặng hơn nữa — không khuyên dùng trên iPhone 8 GB.

**Ứng dụng KHÔNG chặn** bạn cài các mô hình lớn trên iPhone: nếu máy bạn (đời mới hơn,
quản bộ nhớ khác) chịu được, cứ thử. Nhưng theo đo đạc trên iPhone 16, **chỉ Qwen3 1.7B
là chạy trò chuyện ổn định**. Nếu một mô hình lớn hơn crash khi chat, hãy đổi lại về
Qwen3 1.7B (đổi lại chạy được ngay).

---

## iPhone / iPad đời cũ hơn (6 GB)

**Khuyên dùng: Qwen3 1.7B** hoặc **Gemma 4 E2B**.

- Cả hai chạy trong ngưỡng 6 GB.
- Không cài Qwen3 4B (cần 8 GB) — ứng dụng sẽ che mờ và báo lý do.

---

## Mac (Apple Silicon)

- **8 GB:** Qwen3 4B (như iPad).
- **16 GB trở lên:** Qwen3 8B (mạnh nhất) — chất lượng cao nhất, đủ dư địa.
- Mac desktop có tản nhiệt tốt + RAM lớn nên là nơi chạy mô hình lớn thoải mái nhất.

---

## Cách chọn / đổi mô hình

1. Mở **Bộ não AI** (góc trên phải).
2. Mục **Hiện tại** cho biết mô hình đang chạy.
3. Mục **Có thể cài** liệt kê các mô hình; mô hình vượt RAM bị che mờ kèm lý do.
4. Nhấn **Cài** (lần đầu, cần Internet để tải) hoặc **Đổi sang** (đã tải sẵn).
5. Không đổi được khi đang trả lời — chờ câu trả lời xong.

**Mẹo:** cài sẵn 2 mô hình (một nhanh, một chất lượng) rồi đổi tuỳ nhu cầu: hỏi nhanh
dùng bản nhỏ, tổng hợp/khó dùng bản lớn.

---

## Tóm tắt thực nghiệm (đo trên máy thật)

| Máy | Mô hình | Kết quả |
|---|---|---|
| iPad Pro M4 8 GB | Qwen3 4B | ✅ Chat OK, đỉnh ~3.2 GB |
| iPad Pro M4 8 GB | Gemma 4 E2B ↔ Qwen3 4B (đổi qua lại + chat) | ✅ Không crash (sau fix) |
| iPhone 16 8 GB | Qwen3 1.7B | ✅ Chat OK, RAM ~1.7 GB |
| iPhone 16 8 GB | Gemma 4 E2B | ❌ Idle ~3.1 GB, chat là crash |

Điểm mấu chốt: **cùng 8 GB RAM danh nghĩa nhưng iPhone chịu tải per-app thấp hơn iPad**.
Ứng dụng để ngỏ cho user tự thử, không chặn theo thiết bị.
