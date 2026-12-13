# Tích hợp hotd0g vào 3105

## Mục tiêu

3105 dùng **duy nhất** hotd0g làm lớp sandbox escape. MHA-C2, `bad_query` và
toàn bộ chuỗi kernel exploit đã bị xoá khỏi source. hotd0g là userland escape
qua bookmark của `siriactionsd`, sau đó lấy sandbox extension qua
`PhotosFileProvider` và `LocalStorage`.

Luồng chạy:

1. App kiểm tra quyền ghi vào `/private/var/mobile/Containers/Data/Application`
   và `/private/var/mobile/Containers/Shared/AppGroup` bằng probe tạo/ghi/đọc/
   xoá file thật.
2. Nếu chưa có quyền, `SandboxEscape.run()` gọi `hotd0g_escape()`.
3. hotd0g kết nối `com.apple.siri.VoiceShortcuts.xpc`, forge bookmark và
   consume sandbox extension cho các root cần thiết.
4. `hotd0g_escape()` trả `0` khi đọc được metadata của một container app khác
   (quyền đọc là đủ để duyệt). Quyền ghi được kiểm tra riêng; nếu root chỉ
   read-only, app xin thêm extension read-write cho từng container đích khi
   resolve hoặc mở file browser. Bridge cache các grant đã thành công.

## File

- `ThreeOneOSFive/sandbox/Hotd0gShim.h`
- `ThreeOneOSFive/sandbox/Hotd0gShim.m` — bản gốc hotd0g, giữ header GPLv3,
  thêm hook carrier bookmark. SHA-256:
  - `.h`: `8eba93a9352cda9a021358ef5c7e977103661c488e76b5a57d0a455b8753206e`
  - `.m`: `37125a9c30dccb472f8976e28efbfdd62999c175771ea990f311700c585ac00a`
- `ThreeOneOSFive/sandbox/hotd0g_bridge.h`
- `ThreeOneOSFive/sandbox/hotd0g_bridge.m` — glue của 3105; thêm probe và gọi
  `hd_photos_grant()` cho từng root.
- `ThreeOneOSFive/helpers/SandboxEscape.swift` — wrapper Swift, chỉ gọi
  hotd0g.
- `ThreeOneOSFive/helpers/SupportPolicy.swift` — phạm vi 16.0–27.3 (RC).

## Root được grant

- `/private/var/mobile/Containers/Data/Application`
- `/private/var/mobile/Containers/Shared/AppGroup`
- `/private/var/mobile/Containers/Shared/SystemGroup`
- `/private/var/mobile/Containers/Data/PluginKitPlugin`
- `/private/var/mobile/Containers/Data/System`
- `/private/var/mobile/Media`

Mỗi grant là một sandbox extension được consume và giữ lại trong process. Vì
vậy mỗi lần app bị kill phải escape lại.

## Carrier bookmark

Trên iOS 27.0.0, `/private/var/mobile/Library/Mobile Documents` có thể trả
`errno=2`; khi đó shim không tạo được carrier từ iCloud. Bản 2.3.1 thêm hai lớp:

- `hd_set_carrier_bookmark`: người dùng chọn thư mục/tệp trong Files; bookmark
  được lưu và nạp lại ở lần mở app sau.
- Carrier tự động: nếu chưa có bookmark, shim tạo bookmark cho thư mục
  Documents của chính app. Bookmark thường không có `fp:` sẽ được chèn
  identifier tổng hợp khi forge; đường resolve của VoiceShortcuts không kiểm
  tra blob HMAC.

Picker dùng `UIDocumentPickerViewController` (folder hoặc file, `asCopy:
false`), mở sẵn ở Documents và tạo `carrier-3105.txt` để luôn chọn được. Mục
Cài đặt hiển thị loại carrier (thật/cục bộ) và có nút xoá bookmark.

## Phạm vi iOS

- Lớp hotd0g: iOS 15.0–27.3 (RC), theo upstream.
- App 3105: iOS 16.0+ vì dùng `NavigationStack` và các API SwiftUI iOS 16.
- `IPHONEOS_DEPLOYMENT_TARGET` và `MinimumOSVersion` là 16.0.
- Build ngoài phạm vi hiển thị trạng thái unsupported; app không giả định chạy
  được.

## Bundle ID và ký

- Bundle ID: `com.yangjiii.3105`.
- Không cần entitlement hay bundle ID hệ thống. hotd0g không kiểm tra bundle ID
  của app gọi.
- Ký enterprise/development bình thường cho máy thật.

## Kiểm tra trên máy

Mở app, xem log:

- `[hotd0g] connected ...`
- `[hotd0g] grant ... -> ok`
- `[hotd0g] roots=... extra=... app-data read=ok, app-data write=ok`
- `sandbox: OK — hotd0g granted the container roots`

Sau đó vào tab Files/Application; nếu thấy container của app khác và mở được
file thì escape đã hoạt động. Nếu log dừng ở `VoiceShortcuts connect failed`
hoặc `no scope token`, hotd0g không chạy trên build đó; không có đường dự phòng.

## Đọc `com.garena.ffvn`

Tab Tệp có mục **Free Fire VN**. Đường dẫn được resolve qua
`ContainerStore.resolveAppContainerPath(bundleID: "com.garena.ffvn")`:
`resolveAppContainerPathByMetadataScan` duyệt
`/private/var/mobile/Containers/Data/Application`, đọc
`.com.apple.mobile_container_manager.metadata.plist`, so
`MCMMetadataIdentifier` với bundle ID rồi trả về path chuẩn hoá. Không có MCM
query hay container lease.

App Group và System Group dùng cùng cơ chế trên `Shared/AppGroup` và
`Shared/SystemGroup` + `Data/System`.
