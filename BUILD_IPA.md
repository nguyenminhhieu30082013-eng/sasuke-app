# Build IPA

## Yêu cầu

- macOS có Xcode (Xcode 15/16 trở lên; dùng bản có SDK iOS tương ứng).
- Command Line Tools đã chọn trong Xcode Settings.
- Máy thật: chứng chỉ enterprise/development + provisioning profile cho bundle
  ID `com.yangjiii.3105`.

Repo không chứa certificate, profile hay IPA đã ký.

## Build unsigned IPA

```bash
chmod +x build_ipa.sh
./build_ipa.sh
```

Kết quả: `build/3105-unsigned.ipa`. IPA unsigned chỉ để kiểm tra cấu trúc, hoặc
cài trên máy đã jailbreak/TrollStore nếu phù hợp. Muốn cài bình thường phải ký
lại.

## Build có ký enterprise

1. Mở `ThreeOneOSFive.xcodeproj` bằng Xcode.
2. Chọn target `3105` → Signing & Capabilities.
3. Chọn Team, Automatic signing; kiểm tra bundle ID là `com.yangjiii.3105`.
4. Chọn thiết bị thật hoặc `Any iOS Device (arm64)`.
5. Product → Archive.
6. Organizer → Distribute App → Enterprise (hoặc Ad Hoc/Development tuỳ chứng
   chỉ) → Export.

Không cần entitlement đặc biệt: hotd0g chạy bằng userland sandbox extension,
không dựa vào bundle ID `com.apple.mobile.MobileHouseArrest`.

## Sau khi cài

- Mở app, chờ hotd0g escape xong; trạng thái chỉ OK khi probe đọc hoặc ghi
  container thành công.
- Tab **Tệp** → **Free Fire VN** để đọc container `com.garena.ffvn`.
- Tab **Đã cài** để import/tạo patch và Apply/Restore.

## Lưu ý

- hotd0g chạy trong RAM theo từng process; mỗi lần mở app phải escape lại.
- Không cập nhật lên bản iOS đã vá hotd0g nếu vẫn cần sandbox escape.
- Build trên Linux không tạo được IPA vì cần Xcode/iOS SDK; script dừng ngay
  trên Linux.
