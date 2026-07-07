# Hướng dẫn sử dụng MyNotebook

Tài liệu dành cho người dùng. Ứng dụng chạy hoàn toàn trên máy bạn — không có gì gửi lên mạng
(trừ khi tải mô hình lần đầu hoặc bạn thêm một liên kết web).

## 1. Lần đầu mở ứng dụng

Ứng dụng sẽ dẫn bạn qua 5 bước:

1. **Chào mừng** — giới thiệu nhanh.
2. **Cài "Bộ não AI"** — chọn và tải một mô hình. Nếu chưa chắc, cứ để mô hình được đề xuất sẵn
   (đã chọn theo dung lượng máy). Bấm tải và chờ (mô hình vài GB, chỉ tải một lần).
3. **Tạo sổ tay đầu tiên** — đặt tên (ví dụ "Văn bản hành chính").
4. **Thêm nguồn đầu tiên** — chọn một tệp, dán liên kết, hoặc dán văn bản.
5. **Hỏi câu đầu tiên** — thử hỏi về nội dung vừa thêm.

Có thể bấm **Bỏ qua** ở bất kỳ bước nào để vào thẳng ứng dụng.

## 2. Màn hình chính (workspace)

Trên **Mac / iPad ngang**, mỗi sổ tay hiện 3 vùng cạnh nhau:

- **Nguồn** (trái): danh sách tài liệu bạn đã thêm.
- **Trò chuyện** (giữa): hỏi đáp với các nguồn.
- **Tài liệu** (phải): ghi chú và tài liệu học tập được tạo ra.

Bấm nút **Nguồn** / **Tài liệu** trên thanh công cụ để ẩn/hiện vùng hai bên.
Trên **iPhone / màn hình hẹp**, 3 vùng hiện dưới dạng 3 tab.

**Chip "Bộ não AI"** (dưới danh sách sổ tay và trên thanh công cụ) luôn cho biết mô hình đang
chạy, tiến độ tải, hoặc "Chưa cài". Bấm vào để **đổi hoặc cài thêm mô hình bất cứ lúc nào**.

## 3. Thêm nguồn

Ở vùng **Nguồn**, bấm **Thêm**. Ba cách:

- **Tệp** — chọn tệp trên máy. Hỗ trợ: **PDF** (kể cả PDF scan — tự nhận diện chữ bằng OCR),
  **Word (.docx)**, **PowerPoint (.pptx)**, **Excel (.xlsx)**, **CSV/TSV**, **RTF**, **Markdown**,
  **TXT**, và **ảnh** (png/jpg/heic… — OCR chữ trong ảnh).
- **Liên kết** — dán URL. Ứng dụng **hỏi xác nhận** trước khi tải (vì thao tác này ra Internet).
- **Dán văn bản** — dán trực tiếp, đặt tiêu đề tuỳ chọn.

Nguồn **sẵn sàng để hỏi chỉ sau vài giây** (lập chỉ mục nhanh chạy ngay khi thêm). Sau đó nền
tự **nâng cao chất lượng tìm kiếm** (hiện "Đang nâng cao chất lượng…" mờ) — bạn không cần chờ,
cứ hỏi luôn. *Nếu chưa cài mô hình*, nguồn vẫn thêm và tìm được ở mức cơ bản; cài mô hình xong
nó tự nâng cao.

## 4. Hỏi đáp (có trích dẫn)

Ở vùng **Trò chuyện**, gõ câu hỏi và gửi. Câu trả lời **luôn dựa trên nguồn của bạn** và có
**đánh số trích dẫn [1] [2]** — bấm vào số để mở đúng đoạn nguồn.

Nếu nguồn không chứa câu trả lời, trợ lý sẽ nói không tìm thấy thay vì bịa.

Công thức toán và bảng biểu được hiển thị đẹp (ngoại tuyến). Có thể tắt trong **Cài đặt → Hiển thị**.

## 5. Nhiều cuộc trò chuyện

Mỗi sổ tay có thể có **nhiều cuộc trò chuyện**. Trên thanh trò chuyện:

- Bấm tên cuộc trò chuyện để **chuyển**, **đổi tên**, hoặc **xoá**.
- **Trò chuyện mới** để bắt đầu chủ đề khác.
- **Tất cả trò chuyện…** để **tìm lại** một cuộc cũ (tìm theo tiêu đề *hoặc* nội dung tin nhắn,
  không cần gõ dấu) và tiếp tục.

## 6. Ghi chú (kiểu NotebookLM)

- **Lưu câu trả lời thành ghi chú**: nhấn giữ (hoặc chuột phải) vào một câu trả lời → **Lưu vào
  ghi chú**. Ghi chú giữ lại tên nguồn đã trích.
- Ghi chú hiện ở vùng **Tài liệu**. Bấm để **sửa** (tiêu đề + nội dung) hoặc **xoá**.
- **Ghi chú mới**: menu **Tạo** ở vùng Tài liệu → **Ghi chú mới**.
- **Biến ghi chú thành nguồn**: trong ghi chú, bấm **Dùng làm nguồn** — nội dung ghi chú trở thành
  một nguồn để hỏi đáp. (Lưu ý: sửa ghi chú sau đó *không* tự cập nhật nguồn.)

## 7. Tài liệu học tập

Vùng **Tài liệu** → menu **Tạo**: **Tóm tắt**, **Câu hỏi ôn tập**, **Thẻ ghi nhớ**, **Sơ đồ tư
duy**, **Infographic**. Mỗi mục được sinh từ các nguồn trong sổ tay. Cần đã cài mô hình.

## 8. Quản lý nguồn

Ở vùng **Nguồn**:

- **Tìm nguồn**: ô tìm kiếm ở trên (tìm cả trong nội dung tệp, không cần dấu).
- **Chọn** → chọn nhiều nguồn → **Xoá** nhiều, hoặc **Chép sang…** một sổ tay khác. Khi chép,
  nội dung đã lập chỉ mục được **giữ nguyên** (không phải xử lý lại) — hỏi được ngay ở sổ tay đích.

## 9. Đổi / cài thêm mô hình

Bấm **chip Bộ não AI** bất cứ lúc nào → cửa sổ quản lý mô hình:

- Xem mô hình đang dùng, cài mô hình khác, hoặc tải thêm.
- Mô hình quá lớn so với RAM máy sẽ bị làm mờ kèm lý do.
- *Không đổi được mô hình khi đang trả lời* — chờ câu trả lời xong (để không tốn gấp đôi bộ nhớ).

## 10. Sao lưu & khôi phục

**Cài đặt** (biểu tượng bánh răng) → **Sao lưu & khôi phục**:

- **Sao lưu dữ liệu** → chọn nơi lưu (nên là ổ ngoài/USB). Đây là bản sao **duy nhất** — hãy sao
  lưu định kỳ.
- **Khôi phục từ bản sao lưu** → chọn bản sao. Việc khôi phục áp dụng khi **khởi động lại** ứng
  dụng; dữ liệu hiện tại được giữ an toàn cho tới lúc đó.
- Mục **Dung lượng** cho biết kho dữ liệu và mô hình chiếm bao nhiêu.
- **Xoá toàn bộ dữ liệu** (có xác nhận) khi cần làm sạch.

## Câu hỏi nhanh

- **Cần Internet không?** Chỉ khi tải mô hình lần đầu hoặc thêm liên kết web. Còn lại hoàn toàn
  ngoại tuyến.
- **Dữ liệu có bị gửi đi đâu không?** Không. Mọi thứ ở trên máy bạn.
- Xem thêm [Câu hỏi thường gặp](cau-hoi-thuong-gap.md).
