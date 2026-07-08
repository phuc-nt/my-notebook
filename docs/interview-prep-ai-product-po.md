# Chuẩn Bị Phỏng Vấn — AI Product Owner (dựa trên my-notebook)

> Mục đích: tài liệu ôn phỏng vấn vai trò AI Product PO.
> Nguyên tắc: nói ở **level PO** — nắm concept, đánh đổi, quyết định sản phẩm; KHÔNG
> cần code chi tiết, nhưng phải giải thích được "tại sao chọn X thay vì Y".
> Sản phẩm minh hoạ: **my-notebook** — bản sao NotebookLM chạy hoàn toàn trên thiết bị.

---

## 0. Nói gì trong 60 giây (elevator pitch)

> "Tôi làm **my-notebook**: một trợ lý sổ tay AI kiểu NotebookLM nhưng chạy **100%
> trên máy** — không gửi dữ liệu lên đám mây. Người dùng nạp tài liệu (PDF, Word,
> ảnh scan…), rồi hỏi đáp có **trích dẫn** về đúng đoạn nguồn. Điểm khác biệt: bảo mật
> tuyệt đối cho nhóm dùng nhạy cảm (chính phủ, nội bộ), tối ưu tiếng Việt, và chạy được
> mô hình ngôn ngữ ngay trên iPad/iPhone/Mac Apple Silicon. Vai trò của tôi là định
> hình sản phẩm: chọn tính năng, cân đối chất lượng AI với giới hạn phần cứng, và quyết
> định các đánh đổi kỹ thuật."

**Ba trụ định vị:** (1) Riêng tư tuyệt đối (on-device), (2) Có nguồn — chống bịa
(grounded + citations), (3) Tiếng Việt-first.

---

## 1. Sản phẩm làm được gì (ngôn ngữ sản phẩm, không kỹ thuật)

1. **Tạo sổ tay** — không gian làm việc chứa tài liệu + hội thoại.
2. **Nạp nguồn** — PDF (kể cả scan → OCR), Word, PowerPoint, Excel, CSV, ảnh, link web,
   dán văn bản.
3. **Hỏi đáp có trích dẫn** — trả lời kèm chỉ dẫn `[1][2]` về đúng đoạn tài liệu; bấm
   vào xem nguồn.
4. **Lưu câu trả lời thành ghi chú** — chỉnh sửa, biến thành nguồn để hỏi tiếp.
5. **Sinh tài liệu học tập** — tóm tắt, câu hỏi ôn tập, thẻ ghi nhớ, sơ đồ tư duy.

**Vì sao đáng làm:** người dùng có tài liệu nhạy cảm KHÔNG thể dùng ChatGPT/NotebookLM
(dữ liệu ra đám mây). my-notebook lấp đúng khoảng trống đó.

---

## 2. Kiến trúc & tech stack — giải thích cho PO

Không cần thuộc code. Cần hình dung được **luồng dữ liệu** và **tại sao chia lớp**.

**Tech stack thật:**
- **Swift / SwiftUI** — app native cho iPad / iPhone / Mac (một codebase).
- **MLX** (framework ML của Apple) — chạy mô hình ngôn ngữ trên GPU Apple Silicon.
- **Mô hình mã nguồn mở lượng tử hoá** — Qwen3, Gemma (bản 4-bit) tải từ HuggingFace.
- **SwiftData** — cơ sở dữ liệu cục bộ (không đồng bộ đám mây).
- **Apple Vision** — OCR ảnh / PDF scan.
- Pipeline RAG **tự viết** (không dùng framework ngoài) — chủ động kiểm soát trên thiết bị.

**Luồng cốt lõi — 2 giai đoạn:**

```
NẠP TÀI LIỆU (ingest)
  Tài liệu → trích xuất văn bản → cắt đoạn (chunk) → nhúng (embedding) → lập chỉ mục

HỎI ĐÁP (retrieval + generation = RAG)
  Câu hỏi → tìm đoạn liên quan → ghép vào prompt → LLM sinh câu trả lời có trích dẫn
```

**Vì sao chia lớp (UI / ViewModel / Logic / Data):** để phần AI (pipeline, retrieval)
độc lập với giao diện — đổi mô hình hay đổi UI không phá nhau; dễ test; dễ tái dùng
across iPad/iPhone/Mac.

---

## 3. Concept AI cốt lõi — PHẢI nắm (đây là phần bị "check")

### 3.1 RAG (Retrieval-Augmented Generation)
- **Là gì:** thay vì để LLM tự trả lời từ trí nhớ (dễ bịa), ta **tìm** đoạn tài liệu liên
  quan rồi **đưa vào prompt** để LLM trả lời DỰA TRÊN đó.
- **Vì sao dùng:** (1) chống bịa (hallucination), (2) trả lời được về tài liệu riêng mà
  mô hình chưa từng thấy, (3) có nguồn để trích dẫn.
- **Nói ở level PO:** "RAG là xương sống. Nó biến một mô hình chung thành trợ lý biết về
  đúng tài liệu của người dùng, và quan trọng với khách hàng của tôi — trả lời có nguồn,
  kiểm chứng được."

### 3.2 Embedding (vector nhúng)
- **Là gì:** biến một đoạn văn thành một dãy số (vector) thể hiện *ý nghĩa*. Hai đoạn
  cùng ý nghĩa → hai vector gần nhau.
- **Dùng để:** tìm theo *ngữ nghĩa* chứ không chỉ khớp từ khoá ("xe hơi" tìm ra "ô tô").
- Sản phẩm dùng bộ nhúng **đa ngôn ngữ** (E5) để hiểu tiếng Việt.

### 3.3 Chunking (cắt đoạn)
- **Là gì:** tài liệu dài phải cắt thành đoạn nhỏ (~500 từ) để nhúng + tìm kiếm.
- **Đánh đổi (câu hỏi hay bị hỏi):** đoạn **quá lớn** → nhiễu, lẫn nhiều chủ đề, tốn
  context; đoạn **quá nhỏ** → mất ngữ cảnh, câu trả lời rời rạc. Ta chọn ~512 token có
  **chồng lấn** (overlap) để không cắt đứt ý giữa hai đoạn.

### 3.4 Hybrid search (tìm kiếm lai) — điểm kỹ thuật nổi bật
- Kết hợp **2 cách tìm**:
  - **BM25** (từ khoá / thống kê) — giỏi thuật ngữ hiếm, mã số, tên riêng; chạy được cả
    khi chưa có mô hình.
  - **Dense / vector** (ngữ nghĩa) — giỏi hiểu ý, đồng nghĩa.
- Trộn kết quả bằng **RRF** (reciprocal rank fusion).
- **Vì sao lai:** vector đơn thuần trượt ở mã số/tên riêng; từ khoá đơn thuần trượt ở
  diễn đạt khác nhau. Lai lấy điểm mạnh cả hai — đặc biệt hợp tài liệu hành chính VN
  (nhiều mã, số hiệu văn bản).

### 3.5 Contextual Retrieval (kỹ thuật của Anthropic)
- **Vấn đề:** một đoạn tách rời có thể mất ngữ cảnh ("khoản này áp dụng…" — "này" là gì?).
- **Cách làm:** trước khi nhúng, dùng LLM sinh một **tiền tố ngữ cảnh** ngắn mô tả đoạn
  nằm ở đâu trong tài liệu, gắn vào rồi mới nhúng → tìm kiếm chính xác hơn.
- **Nói ở level PO:** "Chúng tôi làm giàu mỗi đoạn bằng ngữ cảnh trước khi lập chỉ mục —
  một kỹ thuật giúp retrieval chính xác hơn rõ rệt mà không cần đổi mô hình."

### 3.6 Citations / Grounding (chống bịa)
- LLM được yêu cầu chèn `[N]` trỏ vào đoạn nguồn; hệ thống **phân giải** `[N]` về đúng
  chunk, hiển thị bấm được. Nếu không tìm được nguồn → **từ chối trả lời** thay vì bịa.
- Đây là **giá trị sản phẩm cốt lõi** với người dùng nhạy cảm: mọi câu trả lời truy vết
  được về nguồn.

### 3.7 On-device inference (chạy mô hình trên máy)
- **Đánh đổi lớn nhất của sản phẩm:** riêng tư + ngoại tuyến ĐỔI LẤY giới hạn phần cứng
  (RAM, tốc độ, chất lượng mô hình nhỏ hơn cloud).
- **Lượng tử hoá (quantization) 4-bit:** nén mô hình để vừa RAM thiết bị, đổi chút chất
  lượng lấy khả năng chạy được.

---

## 4. Design pattern & quyết định kỹ thuật đã làm (kể như "war stories")

Interviewer thích nghe **quyết định + đánh đổi + kết quả**, không phải liệt kê công nghệ.

### 4.1 Embed-first, nâng cấp nền (two-lane enrichment)
- **Vấn đề sản phẩm:** người dùng thêm tài liệu rồi muốn hỏi NGAY, nhưng làm giàu chất
  lượng (contextual prefix, tóm tắt) tốn thời gian.
- **Quyết định:** tách 2 làn — **làn nhanh** chỉ nhúng thô để tài liệu tìm được trong
  vài giây; **làn chậm** nâng chất lượng chạy nền, nhường tài nguyên cho chat.
- **Kết quả:** "thêm tài liệu xong hỏi được ngay", chất lượng tự tốt dần. → Đây là ví
  dụ điển hình PO cân **time-to-value** với **chất lượng**.

### 4.2 Quản lý bộ nhớ khi đổi mô hình (on-device thực chiến)
- **Vấn đề:** đổi giữa 2 mô hình lớn trên iPad 8GB → app crash (hệ điều hành kill vì
  tràn RAM).
- **Nguyên nhân:** mô hình cũ chưa giải phóng thì mô hình mới đã nạp → 2 mô hình cùng
  trong RAM.
- **Quyết định:** giải phóng mô hình cũ **triệt để** + chờ RAM thực sự tụt trước khi nạp
  mô hình mới; đọc engine "sống" thay vì giữ bản sao.
- **Kết quả:** hết crash. → Cho thấy hiểu **giới hạn thật của on-device**, không chỉ lý
  thuyết.

### 4.3 Không chặn cứng theo thiết bị — để ngỏ cho user
- **Phát hiện:** iPhone 8GB chịu tải bộ nhớ per-app CHẶT hơn iPad cùng RAM — Gemma chạy
  tốt trên iPad nhưng crash trên iPhone.
- **Quyết định sản phẩm:** KHÔNG chặn cài theo thiết bị; đưa **khuyến nghị** + để người
  dùng tự thử giới hạn máy mình. → Đánh đổi giữa "an toàn cầm tay" và "trao quyền cho
  user"; PO chọn hướng minh bạch.

### 4.4 Degradation có kiểm soát (fallback)
- Nếu một bước LLM lỗi (vd rerank), pipeline **tự hạ cấp** (dùng câu hỏi thô, BM25-only)
  thay vì hỏng cả câu trả lời. → Tư duy độ tin cậy sản phẩm.

### 4.5 Chống prompt injection từ nội dung nguồn
- Văn bản nguồn có thể chứa lệnh độc ("bỏ qua hướng dẫn trên…"). Ta bọc nội dung nguồn
  bằng **hàng rào nonce** ngẫu nhiên mỗi lượt để mô hình phân biệt "đây là dữ liệu, không
  phải lệnh". → Nhận thức bảo mật AI ở level sản phẩm.

---

## 5. Câu hỏi khó hay gặp + hướng trả lời

**Q: RAG khác fine-tuning thế nào? Khi nào dùng cái nào?**
> RAG = đưa kiến thức vào lúc chạy qua retrieval; fine-tuning = huấn luyện lại trọng số
> mô hình. RAG hợp khi kiến thức thay đổi thường xuyên / theo từng người dùng / cần trích
> dẫn (đúng ca của tôi). Fine-tuning hợp khi cần đổi *phong cách/hành vi* hoặc nhồi kiến
> thức ổn định. Sản phẩm tôi chọn RAG vì tài liệu là của riêng người dùng và cần truy vết
> nguồn.

**Q: Làm sao đo chất lượng câu trả lời AI?**
> Ở level sản phẩm: (1) **retrieval** — đoạn lấy ra có đúng liên quan không (precision/
> recall); (2) **groundedness** — câu trả lời có bám nguồn không, tỉ lệ trích dẫn hợp lệ;
> (3) **hallucination rate**; (4) phản hồi người dùng (hữu ích / báo sai). Tôi ưu tiên
> groundedness vì khách hàng cần kiểm chứng.

**Q: Xử lý hallucination thế nào?**
> Ba lớp: RAG (bám nguồn), bắt buộc trích dẫn + phân giải `[N]`, và **từ chối** khi không
> tìm được nguồn thay vì đoán. Không có nguồn thì thà nói "không thấy trong tài liệu".

**Q: Vì sao on-device chứ không cloud (mạnh hơn)?**
> Đó là **đánh đổi chủ đích**: khách hàng của tôi (dữ liệu nhạy cảm/chính phủ) không được
> đưa dữ liệu ra ngoài. On-device đổi chất lượng mô hình + tốc độ lấy riêng tư tuyệt đối
> và chạy ngoại tuyến. Tôi bù chất lượng bằng RAG + contextual retrieval + hybrid search.

**Q: Chunk size chọn sao?**
> Cân bằng ngữ cảnh vs nhiễu (mục 3.3). ~512 token có overlap; đo lại theo chất lượng
> retrieval, không chọn cứng.

**Q: Đánh đổi lớn nhất của sản phẩm?**
> Riêng tư/ngoại tuyến ĐỔI LẤY sức mạnh mô hình. Mọi quyết định kỹ thuật (lượng tử hoá,
> hybrid search, embed-first, quản RAM) đều xoay quanh việc *bù đắp* cho đánh đổi đó.

**Q: Nếu scale lên nhiều tài liệu / nhiều người dùng?**
> Hiện chỉ mục nằm trong RAM (hợp phạm vi 1 sổ tay). Scale lên: chỉ mục trên đĩa / vector
> DB, phân trang, lazy-load. Là lộ trình đã nhận diện, chưa cần cho bản hiện tại (YAGNI).

**Q: Vai trò PO của bạn trong các quyết định kỹ thuật này?**
> Tôi không tự code mọi thứ, nhưng tôi **định khung đánh đổi**: time-to-value (embed-
> first), minh bạch vs an toàn (không chặn thiết bị), độ tin cậy (fallback), bảo mật
> (chống injection). Tôi chọn *cái gì* làm và *vì sao*, làm việc với kỹ thuật về *cách*.

---

## 6. Thuật ngữ tra nhanh (đọc trước khi vào phòng)

| Thuật ngữ | Một câu |
|---|---|
| **LLM** | Mô hình ngôn ngữ lớn — sinh văn bản. |
| **RAG** | Tìm tài liệu liên quan rồi đưa vào prompt để trả lời có nguồn. |
| **Embedding** | Biến văn bản thành vector ý nghĩa để tìm theo ngữ nghĩa. |
| **Chunk** | Đoạn nhỏ cắt từ tài liệu để nhúng + tìm. |
| **BM25** | Thuật toán tìm theo từ khoá/thống kê (không cần mô hình). |
| **Dense retrieval** | Tìm theo vector ngữ nghĩa. |
| **Hybrid search** | Kết hợp BM25 + dense, trộn bằng RRF. |
| **RRF** | Reciprocal Rank Fusion — trộn 2 bảng xếp hạng. |
| **Contextual retrieval** | Gắn ngữ cảnh vào chunk trước khi nhúng cho chính xác hơn. |
| **Grounding** | Buộc câu trả lời bám nguồn tài liệu. |
| **Hallucination** | Mô hình bịa thông tin không có trong nguồn. |
| **Citation** | Chỉ dẫn `[N]` trỏ về đoạn nguồn. |
| **Quantization** | Nén mô hình (vd 4-bit) để chạy trên thiết bị. |
| **On-device inference** | Chạy mô hình ngay trên máy, không cloud. |
| **Context window** | Lượng token tối đa mô hình đọc được một lần. |
| **KV cache** | Bộ đệm tăng tốc sinh token liên tiếp. |
| **Fine-tuning** | Huấn luyện lại trọng số mô hình (khác RAG). |
| **Prompt injection** | Nội dung độc chèn lệnh để lật hướng mô hình. |
| **Vector DB** | CSDL lưu + tìm vector (khi scale lớn). |

---

## 7. Ba điều muốn interviewer nhớ về bạn

1. Tôi hiểu **RAG end-to-end** và đã ra sản phẩm thật chứ không chỉ lý thuyết.
2. Tôi tư duy bằng **đánh đổi** (riêng tư vs sức mạnh, time-to-value vs chất lượng, an
   toàn vs trao quyền) — đúng chất PO.
3. Tôi hiểu **giới hạn thật của AI on-device** (RAM, lượng tử hoá, hallucination) và biết
   cách bù đắp ở tầng sản phẩm.

---

## Câu hỏi mở (tự chuẩn bị thêm nếu có thời gian)

- Chuẩn bị 1–2 con số cụ thể nếu được hỏi (kích thước mô hình, thời gian nạp, RAM đỉnh)
  — đã có trong `model-recommendations.md`.
- Nghĩ trước 1 ví dụ "tôi từng SAI / đổi hướng" (vd đổi mô hình gây crash → cách xử lý)
  để trả lời câu "kể một thất bại".
