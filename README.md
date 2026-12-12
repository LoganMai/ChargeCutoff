# LoganPre (v2.0.0) — Ngắt sạc thông minh & Lịch sử Clipboard cho iOS

Bộ tweak đa chức năng hỗ trợ **Rootless** (Dopamine / palera1n) và **Rootful**, phát triển theo cấu trúc chuẩn từ `NightwindDev/Tweak-Tutorial` và tích hợp cơ chế lịch sử Clipboard kiểu `Kayoko`.

## Tính năng chính
1. **Quản lý Pin & Ngắt sạc (`loganpred` + `LoganPreSB`):**
   - Ngắt sạc qua IOKit (`IOPMPowerSource` / `AppleSmartBattery`), 2 chế độ **Bypass (Dùng nguồn trực tiếp)** & **Disable Inflow**.
   - Vùng trễ **Hysteresis** (`Max %` / `Min %`), tùy chọn `% iOS` hoặc `% phần cứng (Raw Capacity)`.
   - Bảo vệ quá nhiệt, sạc đầy 100% 1 lần, tự khôi phục sạc khi pin ≤ 15% hoặc gỡ cài đặt.
2. **Lịch sử Clipboard kiểu Kayoko (`LoganPreSB` + `LoganPreHelper`):**
   - Tự động lưu lịch sử **văn bản & hình ảnh** (kèm tên ứng dụng nguồn và thời gian), hỗ trợ **Ghim mục yêu thích ★**, tìm kiếm nhanh, và **Tự động dán (Auto-Paste)**.
   - 3 cách mở nhanh bảng Clipboard: **Nút Mic trên bàn phím**, **Thanh gợi ý khi bấm phím `123`**, hoặc **Chạm 2 lần thanh trạng thái**.
3. **Giao diện Cài đặt (`LoganPrePrefs`):**
   - Có **icon riêng** hiển thị trong Cài đặt (`icon.png` @1x/@2x/@3x) và icon cho từng mục chức năng.
   - Chia trang con theo chức năng: **Quản lý Pin & Ngắt sạc**, **Cài đặt Lịch sử Clipboard**, **Kho lịch sử đã sao chép**, kèm nút **Respring** và **Chẩn đoán IOKit**.
   - Thay đổi cài đặt có hiệu lực **ngay không cần Respring** (Respringless via `CFPreferences` + Darwin Notifications).

## Tự động biên dịch (GitHub Actions)
Push lên nhánh `main` hoặc bấm **Run workflow** trong tab **Actions** để tải về:
- `LoganPre-rootless-deb` (Dopamine / palera1n rootless)
- `LoganPre-rootful-deb` (Rootful)

*(Tự động thay thế sạch gói cũ `com.local.chargecutoff` khi cài qua Sileo.)*
