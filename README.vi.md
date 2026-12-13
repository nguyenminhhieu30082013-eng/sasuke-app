# 3105 SBX

Bản rút gọn của **3105**: chỉ giữ sandbox, trình duyệt container, quản lý file
và engine patch. Không còn marketplace, wallpaper, dialer, Cleaner, onboarding
hay kiểm tra cập nhật.

## Có gì

- **Sandbox escape bằng hotd0g** — `Hotd0gShim.{h,m}` dựa trên bản gốc bạn
  cấp, thêm hook carrier bookmark, tra inode có giới hạn và tự nối lại XPC;
  cơ chế grant không đổi. `hotd0g_bridge.m` là glue của 3105. Không còn
  MHA-C2, `bad_query` hay kernel fallback.
- **Đọc container app khác** — `Data/Application`, `AppGroup`, `SystemGroup`,
  `Data/System`, `PluginKitPlugin` và `Media`; có mục **Free Fire VN** mở thẳng
  `com.garena.ffvn`.
- **Trình quản lý file** — xem, sửa, copy, move, rename, xoá, nhập, nén và giải
  nén ZIP, sửa plist/JSON, tạo patch từ file hoặc folder.
- **Patch `.3105`** — nhiều app đích, nhiều App Group, backup SHA-256, journal
  giao dịch, rollback, restore và reset an toàn.

## Build

Cần macOS + Xcode có SDK iOS tương ứng. Bundle ID là `com.yangjiii.3105`;
hotd0g không cần bundle ID hệ thống hay entitlement riêng. Ký enterprise hoặc
development cho máy thật.

```bash
chmod +x build_ipa.sh
./build_ipa.sh          # IPA unsigned, chỉ chạy trên macOS
```

Chi tiết: `BUILD_IPA.md`.

## Dùng nhanh

1. Mở app, chờ banner sandbox chuyển sang OK (hoặc bấm **Chạy**).
2. Nếu báo `no carrier`, vào **Cài đặt → Carrier FileProvider**, chọn một thư mục
   trong iCloud Drive (hoặc On My iPhone), rồi bấm **Thử lại**.
3. Vào tab **Tệp** → **Free Fire VN** để mở container `com.garena.ffvn`.
4. Tab **Đã cài** để tạo/import patch, Apply, Restore hoặc Reset.

Cơ chế đầy đủ: `docs/SANDBOX_AND_PATCH.vi.md`.
Hướng dẫn patch: `docs/PATCH_GUIDE.vi.md`.

## Tương thích

- hotd0g gốc: iOS 15.0–27.3 (RC).
- Bản này: tối thiểu iOS 16.0 vì dùng `NavigationStack`; phạm vi đã xác minh
  16.0–27.3 (RC).
- Quyền chỉ sống trong RAM theo process: mở lại app phải escape lại. Không có
  lớp dự phòng thứ hai.

## Giấy phép

GPL-3.0. Thành phần bên thứ ba giữ giấy phép gốc.
