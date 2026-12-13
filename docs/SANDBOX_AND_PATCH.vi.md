# 3105 SBX — sandbox, đọc container và patch

Bản này là 3105 đã rút gọn: chỉ còn lớp sandbox escape, trình duyệt container,
trình quản lý file và engine patch. Marketplace, wallpaper, dialer, Cleaner,
onboarding, kiểm tra cập nhật và các phần quảng bá đã bị xoá. Toàn bộ MHA-C2,
`bad_query` và kernel exploit cũng đã bị xoá.

## 1. Cây chức năng còn lại

- `ThreeOneOSFive/App.swift` — khởi động, chạy escape, trạng thái sandbox.
- `ThreeOneOSFive/ContentView.swift` — hai tab: **Tệp** và **Đã cài** (patch).
- `ThreeOneOSFive/views/AppDataBrowserView.swift` — danh sách app/container,
  có mục **Free Fire VN** trỏ thẳng tới `com.garena.ffvn`.
- `ThreeOneOSFive/views/FileBrowserView.swift` — duyệt, sửa, xoá, nén/giải nén,
  tạo patch từ file/folder.
- `ThreeOneOSFive/sandbox/` — hotd0g gốc + bridge.
- `ThreeOneOSFive/exploit/wallpaper_zip.c` — helper ZIP duy nhất còn lại; tên
  file giữ nguyên từ upstream nhưng chỉ dùng để giải nén gói patch.
- `ThreeOneOSFive/helpers/Patch*.swift`, `DevicePatchService.swift` — engine patch.

## 2. Sandbox: chỉ hotd0g

### 2.1 Cơ chế

hotd0g lợi dụng `siriactionsd` (`com.apple.siri.VoiceShortcuts.xpc`): gửi
bookmark do caller tự tạo, daemon resolve mà không kiểm tra
`allowFileBookmarksAccess`. Sau đó bookmark bị forge sang provider
`PhotosFileProvider` để đi ngược `../../../../Data/Application` và lấy sandbox
extension cho:

- `/private/var/mobile/Containers/Data/Application`
- `/private/var/mobile/Containers/Shared/AppGroup`
- `/private/var/mobile/Containers/Shared/SystemGroup`
- `/private/var/mobile/Containers/Data/PluginKitPlugin`
- `/private/var/mobile/Containers/Data/System`
- `/private/var/mobile/Media`

Extension được consume và giữ lại trong process (cố ý không release). Vì vậy
mỗi lần app bị kill, escape phải chạy lại. `hotd0g_escape()` trả thành công khi
đọc hoặc ghi được vào container của app khác. Nếu lượt grant đầu chưa xác minh
được quyền, bridge xoá cache grant và thử lại một lần; nếu vẫn thất bại, nó
grant trực tiếp tối đa 6 container thật để cứu trường hợp token ở root chỉ
resolve được một tầng. Quyền ghi được kiểm tra riêng; nếu token ở root chỉ
read-only, app xin thêm extension read-write cho đúng container đích khi resolve
hoặc mở file browser, và cache lại grant đó. Mỗi grant thử route
PhotosFileProvider trước; nếu route này fail, bridge thử route bookmark (rẻ
hơn) rồi mới tới `fid=` có giới hạn thời gian trước khi báo lỗi.

`Hotd0gShim.{h,m}` dựa trên bản gốc bạn cấp. Cơ chế exploit giữ nguyên; shim
thêm hook nhận bookmark FileProvider do người dùng chọn từ Files (dùng khi
`/private/var/mobile/Library/Mobile Documents` không tồn tại), cache inode theo
path và tự nối lại XPC khi connection bị invalidate. `hotd0g_bridge.m` là glue: grant từng root, retry có giới hạn, ghi log,
trả lỗi.

Từ 2.3.7, bridge nhớ proof path đã xác minh và chỉ mở lại một metadata plist
cho mỗi lần kiểm tra; nếu proof bị xoá nhưng grant cache còn đường dẫn đọc
được, bridge lấy lại proof từ đó. Probe đọc thất bại được nhớ 1 giây, nên một
lần mở app không quét root ba lần. XPC connection có generation riêng: callback
invalidate của connection cũ không đánh dấu connection mới là chết, và
connection cũ được giữ sống tới khi process thoát để không giải phóng giữa lúc
call đang chạy.

Từ 2.3.9, `hd_connect()` thử lại toàn bộ handshake tối đa 3 lần (chờ 250 ms rồi
750 ms) với connection và generation mới ở mỗi lần. Lỗi proxy bất đồng bộ đánh
dấu connection chết ngay; timeout của `resolveBookmarkData:` chỉ vô hiệu hoá
đúng generation đã gọi và route bookmark thử lại một lần trên connection mới.
`hd_read()` đọc bằng `pread`, giới hạn cứng 32 MiB mỗi lần, không cấp phát quá
kích thước file thật, xử lý `EINTR`/short read và trả `nextOffset`/`hasMore`.

Từ 2.3.10, bước kiểm tra kết nối không còn gọi
`getVoiceShortcutsWithCompletion:` — lệnh này quét cơ sở dữ liệu Phím tắt và có
thể chặn lâu hơn timeout dù resolver vẫn sẵn sàng. Shim resolve một bookmark
của thư mục tạm chính app, chấp nhận mọi completion (kể cả `NSError` bình
thường) làm bằng chứng daemon đã trả lời; timeout 5/8/8 giây, lần cuối dựng
interface từ protocol cục bộ. Nếu kết nối vẫn thất bại, shim đọc
`application-identifier` và signing identifier để báo lệch bundle ID thay vì
chỉ hiện lỗi XPC chung.

Từ 2.3.11, trình duyệt container đọc mỗi entry bằng một `lstat` thay vì
`fileExists` + `attributesOfItem`, bỏ lần sort thứ hai và coi symlink là file
lá để không đi ra ngoài container. Phần tính dung lượng thư mục bị giới hạn
32 thư mục/trang, 3.000 entry, 6 tầng và 200 ms mỗi thư mục; nếu chạm giới hạn,
UI hiện "—" thay vì quét hết `Library/Caches` của Free Fire. Mỗi lần load có
generation riêng và bị huỷ khi rời màn hình, nên điều hướng nhanh không xếp
chồng nhiều vòng quét. Nếu token gốc không list được thư mục sâu, browser thử
grant đúng thư mục đó rồi list lại một lần. Mục Free Fire VN dùng container đã
xác minh gần nhất trước khi quét toàn bộ catalog và ưu tiên kết quả live.

### 2.1.1 Vì sao báo `no carrier`

hotd0g cần một bookmark thật của FileProvider làm "carrier" (thường là
`com~apple~CloudDocs`). Trên một số bản iOS 27.0.0, app không `lstat` được
`/private/var/mobile/Library/Mobile Documents`, nên shim không tạo được
bookmark và mọi grant trả `no carrier`. Đây không phải lỗi write-probe hay XPC:
log vẫn cho thấy VoiceShortcuts kết nối và protocol thật được load.

Cách xử lý trong bản 2.3.1:

1. Shim tự dựng carrier dự phòng từ **thư mục Documents của chính app** khi
   `/Mobile Documents` không tồn tại. Bookmark này luôn tạo được vì app đọc
   được container của mình.
2. Nếu bookmark là bookmark thường (không có bản ghi `fp:/...`), shim tự chèn
   một FileProvider identifier tổng hợp. Đường `resolveBookmarkData:` của
   VoiceShortcuts không kiểm tra blob HMAC, nên bước forge sang
   `PhotosFileProvider` vẫn chạy.
3. Nếu muốn dùng bookmark FileProvider thật: vào **Cài đặt → Carrier
   FileProvider**, bấm **Chọn thư mục trong Tệp** (hoặc **Chọn tệp**), chọn
   thư mục 3105 trong On My iPhone / một thư mục trong iCloud Drive, rồi bấm
   **Thử lại**. Picker dùng `UIDocumentPickerViewController` thật, mở sẵn ở
   thư mục Documents của app và tạo file mẫu `carrier-3105.txt` để luôn có thứ
   để chọn.
4. Mục carrier hiển thị đang dùng bookmark FileProvider thật hay bookmark cục
   bộ; có nút **Xoá bookmark carrier** để quay về carrier tự động.

Nếu vẫn báo `no carrier`, nguyên nhân là shim không tạo nổi bookmark nào
(không lấy được thư mục Documents) hoặc iOS đã vá `resolveBookmarkData:`; log
sẽ ghi rõ `carrier bookmark accepted (real fp:...)`, `(local, synthetic fp:
id)` hay `self carrier bookmark failed`.

### 2.2 Vì sao không cần MHA-C2

hotd0g cấp quyền đọc/ghi trực tiếp trên cây container. Sau khi escape, app chỉ
cần `FileManager` đọc `.com.apple.mobile_container_manager.metadata.plist` để
tìm container theo bundle ID. Không cần `container_query_*`, không cần bundle
ID `com.apple.mobile.MobileHouseArrest`, không cần giữ lease.

Bundle ID của app vì vậy là `com.yangjiii.3105`, ký enterprise/development bình
thường.

### 2.3 Phạm vi

- hotd0g gốc: iOS 15.0–27.3 (RC).
- App 3105: tối thiểu iOS 16.0; phạm vi xác minh 16.0–27.3 (RC).
- Không có kernel fallback. Build ngoài phạm vi hiện trạng thái unsupported.

## 3. Đọc `com.garena.ffvn`

### 3.1 Trên app đã build

Mở tab **Tệp**. Nếu sandbox chưa active, banner trên cùng hiện trạng thái và
nút **Chạy**. Khi escape xong, mục **Free Fire VN** xuất hiện; chạm vào sẽ mở
container data của `com.garena.ffvn`:

```text
/private/var/mobile/Containers/Data/Application/<UUID>/
├── Documents/
├── Library/
├── tmp/
└── .com.apple.mobile_container_manager.metadata.plist
```

Đường dẫn được resolve bằng:

```swift
ContainerStore.resolveAppContainerPath(bundleID: "com.garena.ffvn")
```

Hàm này kiểm tra bundle ID hợp lệ, duyệt
`/private/var/mobile/Containers/Data/Application`, đọc metadata plist của từng
container, so `MCMMetadataIdentifier` với bundle ID, xác nhận path nằm trong
`Data/Application/<UUID>`, rồi mới trả về. Không có container nghĩa là app chưa
cài, hoặc escape chưa đủ quyền.

Nếu bản Free Fire bạn cài dùng bundle ID khác `com.garena.ffvn`, đổi hằng số
`garenaBundleID` trong `views/AppDataBrowserView.swift`; phần còn lại của luồng
không đổi.

### 3.2 "Đọc từ IPA" nghĩa là gì

IPA của 3105 chỉ chứa binary và tài nguyên của chính nó. Nó **không** chứa dữ
liệu của Free Fire. Khi cài IPA lên máy, app đọc container đã cài của
`com.garena.ffvn`; đó là dữ liệu runtime, không nằm trong IPA.

Nếu bạn có file IPA của Free Fire và muốn đọc bundle tĩnh của nó, giải nén:

```bash
unzip -l FreeFire.ipa | head
# Payload/com.garena.ffvn.app/...
```

Còn muốn đọc dữ liệu game đã cài (Documents, Library, plist, cache), dùng
3105 SBX như mục 3.1.

### 3.3 Điều kiện để đọc được

- App được ký và cài với bundle ID `com.yangjiii.3105` (hoặc bundle ID riêng
  của bạn); không cần entitlement đặc biệt.
- iOS 16.0–27.3 RC cho hotd0g. Không có fallback.
- Free Fire VN phải đang được cài trên cùng thiết bị.
- hotd0g phải escape thành công; nếu chưa, metadata scan không đọc được. Nếu
  log báo `no carrier`, chọn carrier trong Cài đặt như mục 2.1.1.
- Đóng game trước khi sửa file để tránh game ghi đè hoặc giữ file đang mở.

## 4. Engine patch

### 4.1 Mô hình dữ liệu

`PatchProject` gồm:

- `bundleIdentifiers`: các app đích.
- `directories`: folder cần tạo nếu chưa có.
- `rules`: cặp `(bundleID, relativePath, replacementData)`.

Workspace trên máy:

```text
Documents/Patches/<tên patch>/
├── settings.json
├── Application/com.garena.ffvn/Documents/...
└── AppGroup/group.../Library/...
```

Gói `.3105` là workspace đã mã hoá/đóng gói. Khi apply, app đồng bộ workspace
vào gói, kiểm tra rule rồi mới ghi.

### 4.2 Apply

`DevicePatchService.apply(project:)` làm các bước:

1. Lấy toàn bộ bundle ID của project.
2. Resolve từng container qua `ContainerStore.resolveContainerPath`, bắt buộc
   kết quả là `Data/Application/<UUID>`, `Shared/AppGroup/<UUID>` hoặc
   `Shared/SystemGroup/<UUID>`.
3. `PatchTransaction.apply` kiểm tra project chưa có receipt đang active.
4. Chuẩn hoá bundle ID và relative path; chặn `..`, đường dẫn tuyệt đối,
   symlink, trùng đích, đích đã bị patch khác chiếm.
5. Tạo thư mục giao dịch:
   `Library/Application Support/.../PatchProjects/Backups/<projectID>/<transactionID>/`.
6. Với file đã tồn tại: copy bản gốc thành `<ruleID>.original`, tính SHA-256.
   Với file mới: đánh dấu `originalExisted = false`.
7. Ghi bản thay thế `<ruleID>.applied` (trừ patch private) và ghi
   `journal.plist` trạng thái `prepared`.
8. Tạo các folder còn thiếu.
9. Ghi từng file bằng atomic write (file tạm + rename), giữ attribute cũ, đọc
   lại và so SHA-256 với digest mong đợi.
10. Đổi journal sang `applied` và trả `PatchTransactionReceipt`.

Nếu bất kỳ bước ghi nào lỗi, app chạy `restoreRecords` để trả bản backup, xoá
file mới, đặt journal `rolledBack`; journal và backup được giữ lại để phục hồi
thủ công nếu rollback cũng lỗi.

### 4.3 Restore

`DevicePatchService.inspectRestore` đọc journal, resolve lại container, so
SHA-256 hiện tại với `replacementDigest`:

- File bị sửa hoặc mất sau khi patch → báo `changedTargets`.
- `restore` mặc định từ chối nếu có thay đổi; UI hiện cảnh báo và cho phép
  `allowChangedTargets: true` nếu người dùng xác nhận.

Khi restore:

1. Chụp snapshot trạng thái hiện tại vào thư mục recovery.
2. Duyệt record theo thứ tự ngược: file có backup được copy đè lại; file do
   patch thêm bị xoá.
3. Xoá các folder do patch tạo nếu chúng rỗng.
4. Đánh dấu journal `restored`.
5. Nếu lỗi giữa chừng, khôi phục snapshot; nếu không được, giữ recovery dir.

`resetToAppliedState` dùng khi app đích tự ghi đè file đã patch: nó lấy lại
`.applied` (hoặc rule gốc) và ghi đè về trạng thái đã patch, không cần restore
file gốc.

### 4.4 An toàn đường dẫn

- Bundle ID: chỉ chữ, số, `.`, `-`, `_`; bắt buộc có dấu chấm; không UUID.
- Relative path: không bắt đầu `/`, không `\`, không `//`, không `.`/`..`.
- Target phải nằm dưới container root sau khi standardized.
- Không đi qua symlink ở bất kỳ component cha nào.
- Mỗi target chỉ thuộc một patch active; patch khác chạm cùng target bị chặn.
- Container fingerprint là SHA-256 của đường dẫn container; nếu UUID container
  đổi (cài lại app), restore dừng an toàn thay vì ghi nhầm.

## 5. Build và ký

- Mở `ThreeOneOSFive.xcodeproj` bằng Xcode có SDK tương ứng.
- Bundle ID: `com.yangjiii.3105`.
- Không cần entitlement hay bundle ID hệ thống; ký enterprise/development.
- `./build_ipa.sh` chỉ tạo IPA unsigned trên macOS; script dừng trên Linux.

## 6. Log cần xem

- `[hotd0g] connected ...`
- `[hotd0g] grant ... -> ok`
- `[hotd0g] roots=... extra=... app-data read=ok, app-data write=ok`
- `sandbox: OK — hotd0g granted the container roots`
- `browser: metadata scan resolved com.garena.ffvn`
- `patch: metadata scan resolved com.garena.ffvn`
- `browser: garena target=/private/var/...`

Nếu thấy `VoiceShortcuts connect failed` hoặc `no scope token`, hotd0g không
chạy trên build đó; không có lớp dự phòng.
