# MyNotebook — Ghi Chú Phát Hành (Nội Bộ Dev)

> Phiên bản: Dùng thử nội bộ (internal dev build)  
> Cập nhật: 2026-07-08  
> Trạng thái: Khả dụng — macOS + iOS/iPadOS

---

## Ứng dụng làm được gì

**MyNotebook** là trợ lý sổ tay AI chạy hoàn toàn ngoại tuyến trên máy của bạn. Không dữ liệu nào được gửi lên đám mây.

### Công việc cơ bản
1. **Tạo sổ tay** — chứa nhiều cuộc trò chuyện + tài liệu học tập.
2. **Thêm nguồn tài liệu** — PDF (kể cả scan), Word, PowerPoint, Excel, CSV, RTF, Markdown, TXT, ảnh (OCR), liên kết web, dán văn bản.
3. **Hỏi đáp dựa trên nguồn** — trả lời có **trích dẫn** chính xác đến đoạn.
4. **Lưu câu trả lời thành ghi chú** — chỉnh sửa, biến thành nguồn để hỏi tiếp.
5. **Tạo tài liệu học tập** — tóm tắt, câu hỏi ôn tập, thẻ ghi nhớ, sơ đồ tư duy, infographic.

### Công nghệ
- Mô hình ngôn ngữ **cục bộ** (Qwen, Gemma, lượng tử hoá cho Apple MLX).
- Tìm kiếm **hai công nghệ** (BM25 + mạng nơron) — kết hợp tốt nhất của cả hai.
- Tự động **nhúng nhanh** nguồn (embeddings sẵn sàng trong vài giây).
- **Nâng cao chất lượng chậm** (làm giàu tiền tố ngữ cảnh, tóm tắt) chạy song song với trò chuyện.
- **Hỗ trợ tiếng Việt** — OCR, chuẩn hoá không dấu, font cũ TCVN3.

---

## Nền tảng hỗ trợ

| Nền tảng | Yêu cầu | Ghi chú |
|---|---|---|
| **macOS** | Apple Silicon (M1+), macOS 26+ | Đầu tiên, được test kỹ |
| **iPad** | iPadOS 26+, chip Apple (iPad Pro M4 8GB+) | 8GB iPad Pro M4 chạy Qwen3 4B |
| **iPhone** | iOS 26+ | Khuyên Qwen3 1.7B (đo trên iPhone 16 8GB); Gemma 4 E2B chat bị crash trên iPhone — xem `model-recommendations.md` |

---

## Yêu cầu máy tính

### Bộ nhớ RAM
- **Tối thiểu:** 6 GB RAM (chạy Qwen3 1.7B hoặc Gemma 4 E2B trên iPhone/iPad).
- **Khuyên dùng:** 8 GB+ RAM (Qwen3 4B — chất lượng cao).
- **Tối ưu:** 16 GB+ RAM (Qwen3 8B — mạnh nhất, cho Mac desktop).

### Chip
- **Yêu cầu:** Apple Silicon (M1, M2, M3, M4, etc).
- **Không hỗ trợ:** Intel Macs, Android.

### Dung lượng đĩa
- **Mô hình:** 1–4.5 GB per model (tùy loại).
- **Dữ liệu người dùng:** Thay đổi theo số lượng nguồn (thường < 100 MB).
- **Tổng cộng:** ~10 GB cho máy đầu tiên.

---

## Các mô hình AI

Ứng dụng tự động chọn mô hình phù hợp với RAM máy. Có thể cài nhiều mô hình nhưng chỉ một cái chạy cùng lúc.

| Mô hình | Kích thước đĩa | RAM tối thiểu | Nền tảng | Tốc độ | Chất lượng |
|---|---|---|---|---|---|
| **Qwen3 1.7B** | 1.0 GB | 6 GB | iPhone | ⚡⚡⚡ | ⭐⭐ |
| **Gemma 4 E2B** | 1.6 GB | 6 GB | iPhone | ⚡⚡ | ⭐⭐⭐ |
| **Qwen3 4B** | 2.3 GB | 8 GB | iPad | ⚡ | ⭐⭐⭐⭐ |
| **Qwen3 8B** | 4.5 GB | 16 GB | Mac | — | ⭐⭐⭐⭐⭐ |

**Lưu ý:** Qwen3 4B chạy tốt trên iPad Pro M4 8GB (peak ~4.7GB), gần ngưỡng RAM.

**Lưu ý iPhone:** cùng 8GB nhưng iPhone chịu tải per-app thấp hơn iPad. Đo trên iPhone 16: Qwen3 1.7B (~1.7GB) chạy tốt; Gemma 4 E2B chiếm ~3.1GB lúc idle và **crash khi chat**. Trên iPhone khuyên Qwen3 1.7B. Ứng dụng không chặn cài mô hình lớn — user tự thử giới hạn máy mình. Chi tiết: `model-recommendations.md`.

---

## Các tính năng chính

### 1. Quản lý sổ tay (Workspace)
- Tạo sổ tay mới hoặc mở sổ cũ.
- Mỗi sổ tay có: nguồn tài liệu, cuộc trò chuyện, tài liệu học tập, ghi chú.
- Sao lưu / khôi phục thủ công (không đồng bộ đám mây).

### 2. Thêm nguồn & Trích xuất
- **Định dạng:** PDF (native + OCR scanned), Word, PowerPoint, Excel, CSV, RTF, Markdown, TXT, ảnh, web.
- **Xử lý:** Tự động phân chia thành các đoạn; làm giàu với tiền tố ngữ cảnh.
- **Trạng thái:** "Đã sẵn sàng · đang nâng cao chất lượng" (ready for search, enhancing offline).

### 3. Trò chuyện & Trích dẫn
- Hỏi các câu hỏi về nguồn.
- Trả lời hiển thị **[1] [2] [3]** — click để xem đoạn nguồn.
- Lịch sử trò chuyện lưu vĩnh viễn với timestamp.

### 4. Ghi chú
- Lưu câu trả lời thành ghi chú có tiêu đề.
- Chỉnh sửa nội dung ghi chú.
- Chuyển ghi chú thành nguồn tài liệu mới (tạo vòng lặp học tập).

### 5. Tài liệu học tập (Artifacts)
- **Tóm tắt:** Tóm tắt ngắn gọn từ nguồn.
- **Câu hỏi ôn tập:** 5 câu trắc nghiệm với đáp án.
- **Thẻ ghi nhớ:** Front/back flashcards.
- **Sơ đồ tư duy:** Cấu trúc phân cấp các khái niệm.
- **Infographic:** Thiết kế hình ảnh với tiêu đề + phần.

### 6. Quản lý mô hình AI
- Lựa chọn + cài đặt mô hình từ danh sách.
- Tải về lần đầu; lần sau tải từ bộ nhớ địa phương.
- Tự động tải mô hình lần trước khi mở ứng dụng (nếu đã cài).
- Dung lượng ngân sách RAM được bảo vệ — che mờ mô hình quá lớn.

---

## Hạn chế đã biết

### Tính năng chưa triển khai
- **Nhập mô hình từ USB:** Chưa hỗ trợ; phải tải từ HuggingFace.
- **Notarization & App Store:** Chưa ký số; chạy từ bản build cục bộ.
- **Đồng bộ đám mây:** CloudKit hoàn toàn TẮT (bảo mật + kiểm soát dữ liệu).
- **Chứng chỉ SSL pinning:** Chưa bật; tương lai sẽ thêm cho môi trường cao niêm.
- **Bộ nhớ cache KV:** MLX-Swift-LM chưa expose; tương lai upgrade có thể enable.

### Hành vi hiện tại
- **Blok suy luận collapsible:** Qwen3-class models sản xuất `<think>…</think>` trước câu trả lời. Suy luận được lưu (hiển thị theo dõi được) nhưng **không** xuất hiện trong câu trả lời cuối hoặc trích dẫn.
- **Qwen3 4B trên 8GB iPad:** Gần ngưỡng RAM — hoạt động ổn định nhưng không có dư địa cho các ứng dụng khác cùng lúc. Việc đổi qua lại giữa hai mô hình cỡ 4B (kể cả khi đang mở sổ tay + đã trò chuyện) đã được kiểm tra trên iPad Pro M4 8GB và **không còn crash**; khi đổi, mô hình cũ được giải phóng hoàn toàn trước khi nạp mô hình mới nên hai mô hình không bao giờ cùng nằm trong RAM.
- **Tải mô hình lần đầu:** Chậm (tùy tốc độ Internet), có thể mất vài phút.
- **Không auto-update mô hình:** Người dùng cài mà không cập nhật tự động.
- **Ngoại tuyến ngoài khi tải:** Chỉ cần Internet khi tải mô hình hoặc thêm liên kết web; phần còn lại hoàn toàn offline.

### Giới hạn thiết kế
- **Bộ nhớ HybridMemoryIndex:** Toàn bộ chỉ mục lưu trong RAM — quy mô với số lượng tài liệu (thường tốt để ~1000–5000 đoạn).
- **Tìm kiếm hybrid (BM25 + dense):** Phức tạp hơn tìm kiếm mạng nơron thuần; được chọn để xử lý thuật ngữ hiếm + tăng tốc độ.
- **Không KV cache:** Tạo lại cache hoàn chỉnh mỗi lần trò chuyện — có tác động tốc độ nhưng đơn giản hoá trạng thái.

---

## Tiêu chí kiểm tra

Trước khi phát hành, cần xác nhận:
- [ ] Chạy trên Mac Apple Silicon (M1+), macOS 26+.
- [ ] Chạy trên iPad Pro (iPadOS 26+), bao gồm cả 8GB M4.
- [ ] Chạy trên iPhone (iOS 26+) với Qwen3 1.7B hoặc Gemma 4 E2B.
- [ ] Tải mô hình thành công; chạy chat + tìm kiếm không bị crash.
- [x] Đổi qua lại mô hình (Gemma 4 E2B ↔ Qwen3 4B) khi đang mở sổ tay + đã trò chuyện, không crash (đã kiểm tra iPad Pro M4 8GB).
- [ ] Sao lưu / khôi phục dữ liệu hoạt động.
- [ ] Trích dẫn chính xác (không bị lỗi off-by-one).
- [ ] OCR PDF scan hoạt động.
- [ ] Tiếng Việt tìm kiếm (không dấu + TCVN3) chính xác.
- [ ] Suy luận Qwen3 ẩn/hiển (collapsible); không rò rỉ vào trích dẫn.

---

## Dự định tương lai

Các tính năng / tối ưu hoạ để xem xét:
- Tóm tắt phần (RAPTOR) — tóm tắt phân cấp cho tìm kiếm tổng quát.
- Bộ nhớ KV — kỳ vọng mlx-swift-lm expose API.
- RAG đại lý — hỏi câu hỏi làm rõ, lôi kéo tìm kiếm.
- Phát hành offline — mô hình đóng gói sẵn cho môi trường air-gapped.
- Apple Intelligence fallback — AppleFMTextEngine (iOS 18.1+) trong UI chính.

---

## Liên hệ & Phản hồi

Đây là phiên bản nội bộ dành cho kiểm tra & phát triển.  
Phản hồi & lỗi báo cáo: Liên hệ đội ngũ phát triển.

---

**MyNotebook — dữ liệu của bạn, trợ lý của bạn, ở trên máy của bạn.**
