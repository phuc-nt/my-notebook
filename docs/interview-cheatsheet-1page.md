# PHỎNG VẤN AI PRODUCT PO — 1 TRANG (đọc ngay trước giờ)

## PITCH 30S
> "my-notebook — NotebookLM chạy **100% trên máy**. Nạp tài liệu → hỏi đáp **có trích
> dẫn**, không gửi dữ liệu lên cloud. Cho nhóm dùng nhạy cảm (chính phủ/nội bộ), tối ưu
> tiếng Việt, chạy trên iPad/iPhone/Mac."

**3 trụ:** Riêng tư (on-device) · Có nguồn (grounded + citation) · Tiếng Việt-first.

## TECH STACK (1 dòng)
Swift/SwiftUI · MLX (chạy LLM trên Apple Silicon) · Qwen3/Gemma 4-bit · SwiftData ·
Vision OCR · **RAG tự viết**.

## LUỒNG (vẽ ra giấy nếu được hỏi)
```
NẠP:   tài liệu → trích xuất → chunk → embedding → chỉ mục
HỎI:   câu hỏi → tìm đoạn liên quan → ghép prompt → LLM trả lời có [1][2]
                          ↑ đây là RAG
```

## 7 CONCEPT — MỖI CÁI 1 CÂU
- **RAG** = tìm tài liệu liên quan rồi đưa vào prompt → chống bịa + có nguồn.
- **Embedding** = biến văn bản thành vector ý nghĩa → tìm theo ngữ nghĩa.
- **Chunk** = cắt đoạn ~512 token có overlap. To → nhiễu; nhỏ → mất ngữ cảnh.
- **Hybrid search** = BM25 (từ khoá) + dense (ngữ nghĩa), trộn bằng **RRF**. Lai để bắt
  cả mã số/tên riêng lẫn ý nghĩa.
- **Contextual retrieval** = gắn ngữ cảnh vào chunk TRƯỚC khi nhúng → tìm chính xác hơn.
- **Grounding/Citation** = buộc bám nguồn, chèn [N]; không có nguồn thì **từ chối**, không bịa.
- **On-device + quantization** = chạy trên máy, nén 4-bit; đổi chất lượng lấy riêng tư.

## 3 WAR STORY (kể "vấn đề → quyết định → kết quả")
1. **Embed-first 2 làn:** thêm tài liệu hỏi được NGAY (làn nhanh nhúng thô), chất lượng
   nâng nền (làn chậm). → cân **time-to-value vs chất lượng**.
2. **Crash đổi model (iPad 8GB):** 2 mô hình cùng RAM → OS kill. Giải phóng triệt để +
   chờ RAM tụt trước khi nạp. → hiểu **giới hạn on-device thật**.
3. **iPhone ≠ iPad:** cùng 8GB nhưng iPhone chặt hơn (Gemma crash). Quyết định **không
   chặn cứng** — khuyến nghị + để user tự thử. → **minh bạch vs an toàn**.

## CÂU KHÓ — TRẢ LỜI 1 CÂU
- **RAG vs fine-tuning?** RAG = kiến thức lúc chạy, đổi thường xuyên/riêng tư/cần trích
  dẫn (ca của tôi). Fine-tune = đổi hành vi/phong cách.
- **Đo chất lượng?** retrieval (đúng đoạn) · groundedness (bám nguồn) · hallucination ·
  phản hồi user. Ưu tiên groundedness.
- **Chống hallucination?** RAG + bắt buộc citation + từ chối khi không có nguồn.
- **Vì sao on-device không cloud?** đánh đổi chủ đích: khách hàng không được ra dữ liệu.
  Bù chất lượng bằng RAG + contextual + hybrid.
- **Scale lớn?** chỉ mục trên đĩa / vector DB, lazy-load. Lộ trình đã nhận diện (YAGNI).
- **Vai trò PO của bạn?** tôi định khung **đánh đổi** (time-to-value, minh bạch, độ tin
  cậy, bảo mật) — chọn *cái gì* & *vì sao*; kỹ thuật lo *cách*.

## 3 ĐIỀU MUỐN HỌ NHỚ
① Hiểu **RAG end-to-end**, đã ra sản phẩm thật. ② Tư duy **đánh đổi** (PO chất). ③ Hiểu
**giới hạn AI on-device** và cách bù ở tầng sản phẩm.

> Hít thở. Chậm rãi. Không biết thì nói "tôi sẽ tiếp cận thế này…" thay vì đoán bừa.
