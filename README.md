# bot-afk (bot-manager KingMC)

Dự án quản lý bot Minecraft (MCC - Minecraft Console Client) để chạy AFK trên server **KingMC** (kingmc.vn), đi kèm phần sửa anti-bot KingShield.

## Ý tưởng cốt lõi

KingMC dùng hệ thống anti-bot (KingShield) quét	client sau khi vào trò chơi. Nếu client gửi quá nhiều gói tin trong khoảng quét (~25 giây sau JoinGame) — ví dụ: chat lệnh, plugin message, cập nhật vị trí mỗi tick, SteerVehicle/ClientTickEnd, đăng ký kênh mods — thì bị kick với thông báo "KẾT NỐI BỊ TỪ CHỐI".

Giải pháp dùng trong dự án này: **phiên im lặng sau khi vào game (quiet join window)**.

- Trong 25 giây đầu sau JoinGame: bot chỉ Pong mỗi Ping, trả KeepAlive, xác nhậnテレport. Không gửi chat/lệnh, không gửi plugin message, không cập nhật vị trí, không gửi SteerVehicle/ClientTickEnd.
- Sau 25 giây (hoặc khi người dùng xác định quét anti-bot đã xong): bot hoạt động bình thường như client thật.
- Brand gắn là `"vanilla"` và tắt `TerrainAndMovements` để tránh dấu véfabric client.

Mục tiêu là để bot vào được và lưu stable trên KingMC, không phải là Override hay bỏ qua bất kỳ quy tắc nào của server.

## Ai nên đọc

Tài liệu này viết cho mọi người dùng / đóng góp dự án, không chỉ riêng một người. Nếu bạn thấy thiếu file, sai sót ở bất kỳ đâu, hoặc có ý kiến, hãy báo — chúng ta cùng sửa. Không chỉ trích cá nhân, chỉ tập trung vào vấn đề kỹ thuật.

## Cài đặt (Linux)

```bash
git clone https://github.com/quangkhoa1792013-cell/bot-afk.git
cd bot-afk
./install/install.sh       # hỏi tên bot, tài khoản, server, thư mục; tạo bot + lệnh `bot`
bot <tên>                  # chạy bot trong tmux (session mc_bot)
bot help                   # xem toàn bộ lệnh
```

Installer sẽ:
1. Hỏi thông tin (tên trong game, tên gọi nhớ, server, thư mục cài, script đăng nhập).
2. Hiển thị tóm tắt và hỏi xác nhận trước khi tạo bất kỳ file nào.
3. Kiểm tra trùng tên trong registry (`~/.config/bot-mcc/bots.conf`) trước khi ghi.
4. Không ghi đè file cấu hình (`<tên>.ini`) hoặc script đăng nhập (`login_<tên>.txt`) nếu chúng đã có nội dung.
5. Tải hoặc build binary `MinecraftClient` (cần .NET SDK 10.0 nếu tự build).
6. Cài lệnh `bot` vào `~/.local/bin/bot` và thêm vào PATH.

### Cài đặt trên Windows

Xem `install.bat` (batch) và `install.ps1` (PowerShell). tmux không chạy native trên Windows, nên:
- Dùng WSL2 (khuyên dùng): chạy `./install.sh` trong WSL như Linux.
- Hoặc dùng native: runner là vòng lặp `.bat`/`.ps1` tự nối lại, tự nhảy qua giờ bảo trì, có thể đăng ký qua Task Scheduler.

## Cấu trúc repo

| Thư mục / file | Ý nghĩa |
|---|---|
| `install/install.sh` | Installer chính (Linux): tạo bot, sinh runner + script login, cài lệnh `bot` |
| `install.bat`, `install.ps1` | Installer Windows |
| `bin/bot` | Lệnh quản lý bot (v2): add/remove/start/stop/restart/list/info/status... |
| `download.py` | Trang tải binary qua LAN (cổng 2013) |
| `mcc-src/` | Mã nguồn MCC fork (MCCTeam), patch anti-bot nằm chủ yếu tại `mcc-src/MinecraftClient/Protocol/Handlers/Protocol18.cs` |
| `mcc-src/AGENTS.md` | Hướng dẫn phát triển MCC (build, test, quy tắc code) |
| `LICENSE` | CDDL 1.0 của MCC (giữ nguyên) |
| `backups/` | Sao lưu trước khi thay đổi (không commit nhạy cảm) |

Runtime (không nằm trong repo, tạo khi cài): `~/.config/bot-mcc/`
- `~/.config/bot-mcc/bots.conf` — registry: mỗi dòng `tên|thư_mục_chứa_bot`
- `~/.config/bot-mcc/bots/<tên>/` — thư mục mỗi bot (`.sh`, `_tmux.sh`, `.ini`, `scripts/login_<tên>.txt`, `logs/`)
- `~/.config/bot-mcc/MinecraftClient` - binary dùng chung cho mọi bot
- `~/.local/bin/bot` — wrapper gọi lệnh `bot`

## Các bot hiện tại

Hai bot được cấu hình trên `~/.config/bot-mcc/bots/`:
- **geasf** — đã test vào stable, không bị kick KingShield.
- **khoaddd** — watchdog chạy qua tmux session `mc_bot`, đã test vào stable.

Cả hai dùng binary `MinecraftClient` cùng bản (build có quiet-window fix), `BrandInfo = "vanilla"`, `TerrainAndMovements = false`.

## Bộ sửa anti-bot (quiet join window)

Các file đã sửa (chưa commit, đợi bạn xác nhận):
- `mcc-src/MinecraftClient/Protocol/Handlers/Protocol18.cs`
  - `StartQuietJoinWindow()` / `EndQuietJoinWindow()` / `CheckQuietWindowTimeout()`: bật/tắt phiên im lặng 25 giây.
  - `SendChatCommand`, `SendChatMessage`, `SendPluginChannelPacket`, `SendLocationUpdate`, `SendChunkBatchReceived`: xếp hàng / bỏ qua trong phiên im lặng.
  - `TrySendPlayerLoaded()`: không gửi `PlayerLoaded` trong phiên im lặng.
  - `SendPlayFingerprint()`: gửi brand `minecraft:brand = "vanilla"` ngay sau JoinGame.
  - Tick loop: chỉ gửi `ClientTickEnd` (và `SteerVehicle` đã bỏ trước đó) NGOÀI phiên im lặng, và chỉ sau spawn teleport.
- `mcc-src/MinecraftClient/McClient.cs`
  - `ChangeSlot()`: không gửi held-item change trong phiên im lặng.
  - `IsInQuietWindow` delegate qua handler.
- `mcc-src/MinecraftClient/Protocol/IMinecraftComHandler.cs`
  - Thêm `bool IsInQuietWindow { get; }` vào interface.
- `mcc-src/MinecraftClient/ConsoleIO.cs`
  - Đã bỏ auto `TabComplete("/")` khi vào game.

Kết quả test: bot vào được server và lưu trên 60 giây+ mà không bị kick.

## Lệnh `bot` thường dùng

```
bot                      # menu chính
bot add                  # thêm bot (chọn cài mới / ghi path bot có sẵn)
bot add <thu_muc>        # ghi path nhanh (thư mục chứa 1 file <tên>.sh)
bot add file.txt         # tạo bot mới từ script đăng nhập (.txt)
bot ls                   # liệt kê bot trong registry
bot start <tên>          # chạy bot (mở tmux)
bot stop <tên>           # dừng bot
bot restart <tên>        # khởi động lại
bot info <tên>           # chi tiết bot
bot status all           # trạng thái tất cả bot
bot remove <tên>         # gỡ khỏi registry (file giữ nguyên)
bot help                 # danh sách đầy đủ
```

## Lưu ý bảo mật và vận hành

- Không commit mật khẩu, đường dẫn cá nhân, hoặc binary vào repo công khai.
- `scripts/login_<tên>.txt` chỉ tồn tại trên máy cài, không được commit.
- `kingmc_packets.log` là file runtime, tạo lại mỗi khi khởi động — không sửa khi bot đang chạy.
- Không dùng `sudo`, không `pkill -f` rộng, không spam join lại. Thử join một lần控制, đợi watchdog khởi động lại (~70-90 giây throttle).
- Trước khi thay đổi, hãy sao lưu vào `backups/` (thư mục đã có sẵn).
- Không auto-commit: sửa → xác nhận → hiển thị diff/tóm tắt → bạn quyết định commit.

## Công việc đang / chưa làm

- **Chưa commit**: sự thay đổi trong `bin/bot`, `install/install.sh`, và mcc-src (nếu có). Đang đợi bạn xác nhận trước khi commit.
- **Chưa làm**: điều chỉnh thông điệp (`bin/bot`, `download.py`, `install.bat`, `install.ps1`) để dùng ngôn ngữ đơn giản, không dùng thuật ngữ nội bộ.
- **Khoaddd watchdog**: đã hồi sinh qua tmux, đang theo dõi.

## Đóng góp

Mọi thay đổi đều được hoan nghênh. Trước khi gửi pull request:
1. Chạy `bash -n` trên script shell để kiểm tra cú pháp.
2. Nếu sửa C# (mcc-src), build bằng `dotnet publish -c Release --arch x64`.
3. Test join KingMC một lần, xác nhận không bị kick.
4. Ghi rõ điều gì thay đổi và tại sao, bằng tiếng Việt đơn giản (mỗi dòng in = hành động → lý do → bước tiếp theo).

Nếu bạn thấy thiếu file, sai sót ở bất kỳ đâu, hoặc có cách làm tốt hơn — hãy nói, chúng ta cùng hoàn thiện.