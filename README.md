# ChargeCutoff — Tweak ngắt sạc thông minh cho iOS (Rootful & Rootless)

Kiến trúc tách 3 tầng học hỏi từ `lich4/ChargeLimiter` và `udevsharold/battsafepro`:

1. **`daemon/chargecutoffd`** (Root `LaunchDaemon`):
   - Giao tiếp trực tiếp với IOKit (`IOPMPowerSource` / `AppleSmartBattery` / `AppleARMPMUCharger`).
   - Hoạt động theo cơ chế sự kiện (`IOServiceAddInterestNotification`), chỉ bật timer dự phòng khi đang cắm sạc để không hao pin nền.
   - Hỗ trợ **Hysteresis** (`maxCharge` / `minCharge`), **Bảo vệ quá nhiệt** (`tempCutoffC` / `tempResumeC`), 2 chế độ ngắt (**Bypass / Chạy nguồn trực tiếp** và **Disable Inflow**), **Sạc đầy 100% 1 lần**, và **Failsafe** tự mở lại sạc khi pin ≤ 15% hoặc khi daemon dừng/gỡ cài đặt.
2. **`tweak/ChargeCutoffSB.dylib`** (SpringBoard):
   - Chặn âm thanh cắm sạc lặp (`SBUIController::playConnectedToPowerSoundIfNecessary`) khi đang giữ ngưỡng.
   - Hiện banner nổi nhẹ có nút bấm **"Sạc 100%"** nhanh khi đạt ngưỡng ngắt sạc.
3. **`prefs/ChargeCutoffPrefs.bundle`** (Settings.app):
   - Giao diện cài đặt tiếng Việt, hiển thị thông số thời gian thực (`% UI`, `% Raw`, `°C`, `mA`, `V`, `W`) và nút chẩn đoán IOKit.

---

## Cách 1 (Đơn giản nhất trên Windows): Tự động biên dịch bằng GitHub Actions

Không cần cài Mac, Linux hay Theos trên máy tính:

1. Tạo một repository mới trên GitHub (Public hoặc Private đều được; **Public** được miễn phí không giới hạn phút chạy `macos-latest`).
2. Đẩy toàn bộ nội dung trong thư mục `ChargeCutoff/` lên nhánh `main` (đảm bảo có thư mục `.github/workflows/build.yml`).
3. Vào tab **Actions** trên GitHub → chọn workflow **Build ChargeCutoff (.deb)** (tự chạy khi push, hoặc bấm **Run workflow** để chọn `both` / `rootless` / `rootful`).
4. Sau ~2–3 phút, kéo xuống mục **Artifacts** và tải file zip tương ứng:
   - `ChargeCutoff-rootless-deb` (cho Dopamine / palera1n rootless — iOS 15–16+)
   - `ChargeCutoff-rootful-deb` (cho unc0ver / Taurine / checkra1n / palera1n rootful)
5. Giải nén lấy file `.deb`, gửi sang iPhone và mở bằng **Sileo / Zebra / Filza** để cài.

---

## Cách 2: Biên dịch thủ công bằng Theos (macOS / Linux / WSL2)

Cần cài sẵn [Theos](https://theos.dev/docs/installation) và iOS SDK (khuyến nghị `iPhoneOS14.5.sdk` trở lên).

### 1. Chuyển line endings sang LF cho script DEBIAN (nếu clone/tạo trên Windows)
```bash
dos2unix layout/DEBIAN/postinst layout/DEBIAN/prerm
chmod 0755 layout/DEBIAN/postinst layout/DEBIAN/prerm
```

### 2. Build gói `.deb`
- **Cho Jailbreak Rootless** (Dopamine, palera1n rootless — iOS 15–16+):
  ```bash
  make clean && make package THEOS_PACKAGE_SCHEME=rootless
  ```
- **Cho Jailbreak Rootful** (unc0ver, Taurine, checkra1n, palera1n rootful — iOS 12–16):
  ```bash
  make clean && make package
  ```

File `.deb` đầu ra nằm trong thư mục `packages/`.

### 3. Kiểm tra nhanh qua SSH sau khi cài
```bash
# Kiểm tra IOKit có hỗ trợ ghi thuộc tính ngắt sạc trên máy không
/var/jb/usr/libexec/chargecutoffd --diag    # (rootless)
/usr/libexec/chargecutoffd --diag           # (rootful)

# Xem trạng thái thời gian thực
/var/jb/usr/libexec/chargecutoffd --status

# Sạc đầy 100% cho lần cắm này
/var/jb/usr/libexec/chargecutoffd --override-once

# Khôi phục sạc mặc định khẩn cấp
/var/jb/usr/libexec/chargecutoffd --restore
```

> **Lưu ý về TrollStore**: Nếu máy bạn chỉ dùng TrollStore (chưa jailbreak), bạn không cài được `.deb` (không có SpringBoard tweak hay LaunchDaemon), nhưng bạn có thể cài sẵn bản `.tipa` từ `lich4/ChargeLimiter` hoặc đóng gói `CCPowerController.mm` + `entitlements.plist` vào một app `.tipa` chạy nền.
