# KHO PATCH SASUKE — THƯ MỤC NGUỒN PATCH

Đưa các tệp gói patch .3105 vào trực tiếp thư mục Patches/ này trên nhánh main.

## Cách cập nhật patch
1. Mở thư mục Patches trên GitHub.
2. Chọn Add file → Upload files để thêm file .3105, hoặc thay file cũ bằng file mới.
3. Commit thay đổi. Workflow GitHub Actions tự chạy build mới vì thư mục Patches/** đã được theo dõi.
4. Tải IPA của build mới. Workflow đóng gói các file .3105 hiện có trong thư mục này vào tài nguyên SASUKE-Patches bên trong app.
5. Sau khi ký và cài IPA mới, mở KHO PATCH SASUKE. SASUKE chép các gói đã đóng gói vào đúng thư viện Application Support/PatchProjects mà Patch Center gốc 3105 quét và đọc.

Lưu ý:
- Mỗi lần thay file trên GitHub cần build và ký/cài lại IPA để nhận bộ patch mới; IPA đã ký trước đó không tự thay đổi.
- Chỉ các gói .3105 đúng định dạng mà source 3105 hỗ trợ mới được Patch Center nhận diện.
- Không tự động kích hoạt hoặc áp dụng patch; việc hiển thị trong thư viện không đồng nghĩa patch có tác động trong ứng dụng khác.
