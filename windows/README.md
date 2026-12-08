# Cài bot trên Windows

Tải `bot-afk-windows-x64.zip` từ [Releases](https://github.com/quangkhoa1792013-cell/bot-afk/releases) và giải nén vào một thư mục riêng. Bản này chạy trên Windows x64; Windows ARM cần hỗ trợ chạy ứng dụng x64.

1. Mở `install.bat` và nhập tên nhân vật, địa chỉ server, thư mục cài cùng script đăng nhập nếu có.
2. Dùng `bot.bat list` để xem danh sách, hoặc `bot.bat start <tên>` để chạy. Nếu đã thêm lệnh vào PATH, có thể gõ `bot` trong terminal mới.
3. Dùng `bot.bat stop <tên>`, `bot.bat restart <tên>` hoặc `bot.bat status <tên>` để quản lý. `bot.bat logs <tên>` hiển thị log gần nhất.

`config.ini` là cấu hình mẫu: bộ cài sao chép nó thành `bots/<tên>.ini` cho từng bot. Bộ cài cũng hỗ trợ tên mẫu cũ `MinecraftClient.ini`. Bot đã có cấu hình sẽ không bị bộ cài ghi đè. Các bản phát hành cũ có thể vẫn dùng tên mẫu cũ.

Windows dùng Task Scheduler để quản lý tiến trình. Tự chạy khi đăng nhập mặc định tắt và có thể bật bằng `bot.bat autostart on <tên>`. Các bot dùng chung binary trong `%LOCALAPPDATA%\BotAFK`. Log được lưu theo ngày trong thư mục `logs` của từng bot.

Lệnh `bot.bat remove <tên>` gỡ tác vụ, còn cấu hình và log vẫn nằm trong thư mục bot. Script đăng nhập và cấu hình riêng có thể chứa thông tin tài khoản nên giữ các file này ở máy.

## Build từ mã nguồn

Cần .NET SDK 10:

```powershell
dotnet test mcc-src/MinecraftClient.Tests/MinecraftClient.Tests.csproj -c Release
dotnet publish mcc-src/MinecraftClient/MinecraftClient.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true
```

Dự án dựa trên [Minecraft Console Client của MCCTeam](https://github.com/MCCTeam/Minecraft-Console-Client); xem [giấy phép](../LICENSE).
