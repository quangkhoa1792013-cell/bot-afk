# Bot AFK

Bot AFK là bộ công cụ quản lý các phiên Minecraft Console Client (MCC), giúp cấu hình và chạy nhiều bot từ một nơi. Dự án phù hợp cho người dùng muốn tự lưu trữ và quản lý các bot Minecraft của mình.

> Chỉ sử dụng bot trên máy chủ cho phép tự động hóa. Hãy đọc và tuân thủ quy định của máy chủ; dự án không đảm bảo bot được mọi máy chủ chấp nhận.

## Tính năng

- Tạo và quản lý nhiều bot với cấu hình riêng.
- Khởi chạy, dừng, khởi động lại và xem trạng thái bot bằng lệnh `bot` trên Linux.
- Hỗ trợ cài đặt trên Linux và Windows.
- Dựa trên [Minecraft Console Client (MCC)](https://github.com/MCCTeam/Minecraft-Console-Client).

## Cài đặt trên Linux

```bash
git clone https://github.com/quangkhoa1792013-cell/bot-afk.git
cd bot-afk
./install/install.sh
```

Bộ cài sẽ hướng dẫn cấu hình và cài lệnh `bot`. Sau khi cài đặt, xem hướng dẫn sử dụng bằng:

```bash
bot help
```

Một số lệnh thường dùng:

```text
bot add             # thêm bot
bot ls              # liệt kê bot
bot start <tên>     # chạy bot
bot stop <tên>      # dừng bot
bot restart <tên>   # khởi động lại bot
bot info <tên>      # xem thông tin bot
```

## Cài đặt trên Windows

Xem hướng dẫn tại [`windows/README.md`](windows/README.md). Windows có bộ cài và cách chạy riêng; một số lệnh quản lý có thể khác Linux.

## Cấu hình và bảo mật

- Cấu hình và script đăng nhập có thể chứa thông tin tài khoản. Hãy giữ chúng trên máy của bạn và **không commit hoặc chia sẻ công khai**.
- Kiểm tra cấu hình trước khi chạy bot và chỉ kết nối tới máy chủ mà bạn được phép sử dụng bot.
- Không đưa binary, mật khẩu, token hoặc dữ liệu cá nhân vào pull request hay issue.

## Đóng góp

Đóng góp sửa lỗi, cải thiện tài liệu và tính năng đều được hoan nghênh. Trước khi gửi pull request:

1. Mô tả rõ thay đổi và lý do.
2. Với script shell, chạy `bash -n <đường-dẫn-script>` để kiểm tra cú pháp.
3. Với mã C#, chạy các bài kiểm tra hiện có và build dự án MCC khi môi trường phát triển đã được cài đặt.
4. Không gửi thông tin đăng nhập hoặc cấu hình cá nhân.

Nếu gặp lỗi hoặc có đề xuất, hãy mở issue với các bước tái hiện và thông tin môi trường phù hợp; nhớ xóa thông tin nhạy cảm trước khi đăng.

## Giấy phép

Mã nguồn MCC đi kèm tuân theo giấy phép CDDL 1.0; xem [`LICENSE`](LICENSE) và thông tin giấy phép trong từng thành phần để biết chi tiết.