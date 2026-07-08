# MyNotebook — Trợ lý sổ tay AI chạy trên máy của bạn

**Bản sao NotebookLM, chạy hoàn toàn ngoại tuyến (on-device), dành cho người Việt.**
Mọi xử lý AI và dữ liệu **ở lại trên máy bạn** — không gửi lên đám mây. Xây riêng cho cơ quan
hành chính / văn phòng cần bảo mật cao, không được dùng dịch vụ cloud.

> Trạng thái: bản dùng thử nội bộ (dev). Chạy được đầu-cuối trên Mac (Apple Silicon) và
> iPhone/iPad thật.

## MyNotebook làm được gì

- **Tạo sổ tay** → **thêm nguồn** (tài liệu của bạn) → **hỏi đáp** dựa trên nguồn, **có trích dẫn**
  → **tạo tài liệu học tập** (tóm tắt, câu hỏi ôn tập, thẻ ghi nhớ, sơ đồ tư duy, infographic).
- **Ghi chú kiểu NotebookLM**: lưu một câu trả lời thành ghi chú, chỉnh sửa, và **biến ghi chú
  thành nguồn** để hỏi tiếp.
- Tất cả chạy bằng mô hình ngôn ngữ **cục bộ** (Gemma / Qwen bản lượng tử hoá cho Apple MLX).

## Điểm cốt lõi

- 🔒 **Không cloud, không rời máy.** Chỉ cần Internet khi tải mô hình lần đầu hoặc thêm liên kết web.
- 🍎 **Apple-first.** Một mã nguồn SwiftUI cho Mac / iPad / iPhone.
- 🇻🇳 **Tiếng Việt trước.** Giao diện, xử lý văn bản, và tìm kiếm tối ưu cho tiếng Việt (kể cả
  không dấu, và tài liệu scan / font cũ TCVN3).
- 📚 **Nhiều định dạng nguồn:** PDF (kể cả **PDF scan → tự OCR**), Word (.docx), PowerPoint
  (.pptx), Excel (.xlsx), CSV/TSV, RTF, Markdown, TXT, ảnh (OCR), liên kết web, dán văn bản.

## Yêu cầu

| | Mac | iPhone / iPad |
|---|---|---|
| Chip | Apple Silicon (M1+) | — |
| Hệ điều hành | macOS 26+ | iOS/iPadOS 26+ |
| RAM (để chạy mô hình) | tối thiểu 6GB; 8–16GB cho mô hình lớn hơn | máy đời mới |

Mô hình có nhiều cỡ, chọn theo RAM: Qwen3 1.7B (nhỏ) · Gemma 4 E2B (cân bằng) · Qwen3 4B (chất
lượng cao) · Qwen3 8B (mạnh nhất, cần máy nhiều RAM). Ứng dụng tự làm mờ mô hình quá lớn so với
máy và nêu lý do.

## Bắt đầu nhanh

1. Cài ứng dụng (xem [Hướng dẫn cài đặt](MyNotebook/Distribution/INSTALL-GUIDE.md)).
2. Lần đầu mở, làm theo **hướng dẫn từng bước**: cài "Bộ não AI" → tạo sổ tay → thêm nguồn → hỏi.
3. Xem [Hướng dẫn sử dụng](docs/user-guide.md) để dùng hết tính năng.

## Tài liệu

- [Hướng dẫn sử dụng (người dùng)](docs/user-guide.md)
- [Hướng dẫn cài đặt](MyNotebook/Distribution/INSTALL-GUIDE.md)
- [Mô hình khuyên dùng theo thiết bị](docs/model-recommendations.md)
- [Câu hỏi thường gặp](docs/faq.md)
- [Ghi chú phát hành](docs/release-notes.md)
- Tài liệu kỹ thuật: `docs/` (ý tưởng dự án, tài liệu tham chiếu, v.v.)

## Quyền riêng tư & bảo mật

- Dữ liệu lưu **cục bộ** bằng SwiftData, **CloudKit tắt** hoàn toàn.
- Nên **bật FileVault** trên Mac để mã hoá đĩa (bắt buộc với dữ liệu nhạy cảm).
- Ứng dụng **sao lưu / khôi phục** thủ công (bản sao duy nhất — hãy sao lưu định kỳ ra ổ ngoài).
- Khi thêm **liên kết web**, ứng dụng hỏi xác nhận trước khi gửi yêu cầu ra Internet.

---
*MyNotebook — dữ liệu của bạn, trợ lý của bạn, ở trên máy của bạn.*
