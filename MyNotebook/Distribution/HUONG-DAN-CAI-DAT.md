# Hướng dẫn cài đặt MyNotebook

Ứng dụng trợ lý AI chạy hoàn toàn trên máy của bạn. Dữ liệu không rời khỏi máy.

## Yêu cầu

**Trên Mac:**
- Máy Mac dùng chip Apple (M1 trở lên).
- macOS phiên bản 26 trở lên.
- **Bật FileVault** để mã hoá dữ liệu trên đĩa (Cài đặt hệ thống → Quyền riêng tư & Bảo mật →
  FileVault → Bật). *Bắt buộc* với dữ liệu nhạy cảm.

**Trên iPhone / iPad:**
- iOS / iPadOS 26 trở lên, máy đời mới (đủ RAM để chạy mô hình nhỏ).

## Cài trên Mac

1. Kéo **MyNotebook.dmg** vào máy, nhấp đúp để mở.
2. Kéo biểu tượng **MyNotebook** vào thư mục **Applications**.
3. Mở ứng dụng. Lần đầu, nếu macOS chặn (ứng dụng chưa công chứng — xem mục dưới): **nhấp chuột
   phải → Mở**, rồi xác nhận.
4. Làm theo **hướng dẫn từng bước** khi mở lần đầu: cài "Bộ não AI" → tạo sổ tay → thêm nguồn → hỏi.

## Cài mô hình AI ("Bộ não AI")

Ở lần đầu, ứng dụng dẫn bạn tới bước cài mô hình. Bất cứ lúc nào sau đó, bấm **chip "Bộ não AI"**
(dưới danh sách sổ tay hoặc trên thanh công cụ) để mở cửa sổ quản lý mô hình:

- Chọn mô hình được **đề xuất** (đã chọn theo RAM máy) rồi bấm tải — có thanh tiến độ.
- Hoặc chọn mô hình khác trong danh sách. Mô hình quá lớn so với máy bị làm mờ kèm lý do.
- Cần Internet **một lần** để tải mô hình (mỗi mô hình vài GB). Sau khi tải, dùng hoàn toàn
  ngoại tuyến.

## Cài trên iPhone / iPad

Cài qua Xcode / TestFlight (bản dev). Sau khi mở, các bước dùng giống Mac: cài mô hình qua chip
**Bộ não AI** rồi tạo sổ tay. Trên iPhone nên chọn mô hình nhỏ (Qwen3 1.7B).

## Sao lưu dữ liệu

- **Cài đặt → Sao lưu & khôi phục → Sao lưu dữ liệu**, chọn nơi lưu (ổ ngoài/USB). Đây là bản
  sao **duy nhất** — hãy sao lưu định kỳ.
- Khôi phục: **Cài đặt → Khôi phục từ bản sao lưu**, trỏ tới bản sao. Áp dụng khi khởi động lại
  ứng dụng; dữ liệu hiện tại được giữ an toàn.

## Lưu ý bảo mật

- Ứng dụng **không** gửi dữ liệu ra ngoài. Chỉ hai thao tác cần mạng, và chỉ khi bạn chủ động:
  (1) tải mô hình từ Internet, (2) thêm nguồn từ liên kết web (có hỏi xác nhận).
- Về công chứng (notarization): bản phát hành chính thức nên được Apple công chứng để macOS
  không chặn. Nếu bạn nhận bản chưa công chứng để dùng thử, chỉ mở bằng chuột-phải-Mở trên máy
  của chính bạn. **Không** khuyến nghị phân phối bản chưa công chứng cho người khác.

## Cập nhật

- Bản cập nhật phát hành dưới dạng file .dmg mới. Cài đè như trên; **dữ liệu và sổ tay được giữ
  nguyên** (ứng dụng tự nâng cấp cấu trúc dữ liệu an toàn khi mở).
