# Câu hỏi thường gặp (FAQ)

## Bảo mật & quyền riêng tư

**Dữ liệu của tôi có bị gửi lên mạng không?**
Không. Mọi xử lý AI và dữ liệu ở lại trên máy. CloudKit (đồng bộ iCloud) tắt hoàn toàn. Chỉ có hai
lúc cần Internet: tải mô hình lần đầu, và khi bạn tự thêm một liên kết web (ứng dụng hỏi xác nhận
trước).

**Làm sao bảo vệ dữ liệu trên máy?**
Bật **FileVault** (Cài đặt hệ thống → Quyền riêng tư & Bảo mật → FileVault) để mã hoá toàn bộ đĩa.
Bắt buộc với dữ liệu nhạy cảm. Ứng dụng cũng đặt cờ bảo vệ tệp cho kho dữ liệu.

## Mô hình AI

**Nên chọn mô hình nào?**
Cứ dùng mô hình được đề xuất sẵn (chọn theo RAM máy). Máy nhiều RAM chạy được mô hình lớn hơn,
chất lượng cao hơn nhưng chậm hơn và tốn bộ nhớ hơn:
- Qwen3 1.7B — nhỏ, nhanh (hợp iPhone / máy ít RAM).
- Gemma 4 E2B — cân bằng.
- Qwen3 4B — chất lượng cao (chạy tốt trên iPad Pro M4, Mac từ 8GB).
- Qwen3 8B — mạnh nhất (Mac nhiều RAM).

Ứng dụng tự làm mờ mô hình quá lớn so với máy kèm lý do, và tự chọn mặc định hợp máy bạn.

**Tải mô hình mất bao lâu?**
Mỗi mô hình vài GB, tải một lần rồi dùng mãi. Có thanh tiến độ.

**Đổi mô hình có mất dữ liệu không?**
Không. Dữ liệu và mô hình độc lập. Đổi mô hình chỉ đổi "bộ não" trả lời. Khi đổi, ứng dụng thu
hồi mô hình cũ trước rồi mới tải mô hình mới (an toàn bộ nhớ).

**Mở lại app có phải cài mô hình lại không?**
Không. Mô hình đã tải được **tự nạp lại** khi mở app.

## Nguồn & định dạng

**Hỗ trợ định dạng nào?**
PDF (kể cả PDF scan — tự OCR), Word (.docx), PowerPoint (.pptx), Excel (.xlsx), CSV/TSV, RTF,
Markdown, TXT, ảnh (OCR), liên kết web, và dán văn bản.

**PDF scan / tài liệu cũ có đọc được không?**
Có. Ứng dụng tự nhận diện trang scan hoặc trang dùng font cũ (TCVN3/VNI ra chữ lỗi) và chạy OCR
để lấy chữ. Trang có chữ tốt sẵn thì dùng luôn (nhanh). Có thanh tiến độ khi OCR.

**File Excel tiếng Việt bị lỗi dấu?**
Ứng dụng xử lý các bảng mã phổ biến của Excel Việt (kể cả Windows-1258) để giữ đúng dấu. Mỗi
dòng được gắn tên cột để hỏi đáp chính xác hơn.

**Thêm nguồn khi chưa cài mô hình được không?**
Được. Nguồn sẵn sàng hỏi sau vài giây (lập chỉ mục nhanh). Cài mô hình thì nền tự nâng cao chất
lượng tìm kiếm (thêm ngữ cảnh + tóm tắt mục). Không phải chờ mới hỏi được.

## Trò chuyện & ghi chú

**Vì sao câu trả lời luôn có số [1] [2]?**
Đó là **trích dẫn** — bấm vào để xem đúng đoạn nguồn. Trợ lý chỉ trả lời dựa trên nguồn của bạn.

**Nút gửi bị mờ, không bấm được?**
Thường vì chưa cài mô hình (bấm chip **Bộ não AI** để cài), hoặc ô nhập trống, hoặc đang trả lời
câu trước.

**Tìm lại một cuộc trò chuyện cũ?**
Thanh trò chuyện → **Tất cả trò chuyện…** → tìm theo tiêu đề hoặc nội dung (không cần dấu).

**"Dùng làm nguồn" từ ghi chú để làm gì?**
Biến nội dung ghi chú thành một nguồn để hỏi đáp — tiện khi bạn tổng hợp ý rồi muốn hỏi tiếp
trên chính bản tổng hợp đó (giống NotebookLM).

## Sao lưu

**Dữ liệu lưu ở đâu, có tự sao lưu không?**
Lưu cục bộ trong ứng dụng. **Không tự sao lưu** — hãy vào **Cài đặt → Sao lưu** định kỳ, lưu ra
ổ ngoài/USB. Đây là bản sao duy nhất của bạn.

**Cài lại ứng dụng / máy mới thì sao?**
Dùng **Cài đặt → Khôi phục**, trỏ tới bản sao lưu. Khôi phục áp dụng khi khởi động lại ứng dụng.

## Sự cố

**Ứng dụng báo không đủ RAM cho mô hình.**
Chọn mô hình nhỏ hơn ở cửa sổ **Bộ não AI**. Ứng dụng làm mờ mô hình quá lớn kèm lý do.

**Trả lời chậm / máy nóng.**
Bình thường với mô hình lớn trên máy RAM vừa. Dùng mô hình nhỏ hơn để nhanh hơn.
