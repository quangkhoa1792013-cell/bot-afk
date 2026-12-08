# 📋 TRANG THAI CONG VIEC - Bot MCC vs KingShield (kingmc.vn)

## 🎯 Muc tieu
Sua bot MCC de khoi duoc KingShield anti-bot cua server kingmc.vn.

## ✅ DA LAM - TOAN BO THAY DOI

### 1. Config - 2 file
- `/home/khoablabla/geasf/config.ini` (goc repo)
- `/home/khoablabla/geasf/tests/build/bot-afk-1000-khoaddd.ini` (runtime)
- Thay doi:
  - `BrandInfo = "fabric"` (tu "vanilla")
  - `Locale = "en_us"` (tu "en_US")
  - `RenderDistance = 15` (tu 8)
  - `MainHand = "right"` (tu "left")
  - Tat ca Skin = true (skinParts = 0x7F)

### 2. Ma nguon MCC - Protocol18.cs
File: `/home/khoablabla/geasf/mcc-src/MinecraftClient/Protocol/Handlers/Protocol18.cs`

- Dang 4580-4592: Login() goi du thu tu: LoginAcknowledged -> SendConfigurationBrand -> SendConfiguredClientSettings -> SendCorePluginChannel -> SendFabricModHandshake (KHONG gui FinishConfiguration o day)
- Dang 4592: Ket thuc if block
- Dang 506-515: **Sua Login Plugin Request (0x04) - tra loi understood=true cho tat ca custom_query** (KingShield gui custom query trong login phase de kiem tra client)
- Dang 5560-5573: SendFabricModHandshake() gui:
  - `voicechat:request_secret` data=`cret\x00\x00\x00\x14`
  - `worldedit:cuiv|4` data=rong
  - `jade:client_handshake.9` data=`e\x019`
  - `minecraft:register` data=FabricRegisteredChannels
- Dang 5577-5587: SendCorePluginChannel() gui `minecraft.core` + version `1.21.11`
- Dang 5589-5602: FabricRegistered_channels
- Handler Config state: Gui FinishConfiguration tra loi khi nhan tu server

### 3. Build
- `mcc-build` thanh cong: 0 Error(s)
- Binary tai: `mcc-src/MinecraftClient/bin/Release/net10.0/linux-x64/MinecraftClient`
- Copy vao: `/home/khoablabla/geasf/tests/build/`

## 🎉 THANH CONG - KHONG NUA BI KICK ANTI-BOT

Thong bao kick DA DOI:
- TRUOC: "Hệ thống chống bot không xác nhận được client của bạn" (anti-bot chặn)
- SAU: "1 địa chỉ ip chỉ được chơi 3 acc cùng lúc trong server thôi nha" (gioi han IP)

Co nghia: **KingShield chap nhan client la hop le!** Van con bi kick nhung ly do la gioi han 3 acc/IP, KHONG phai anti-bot.

## 📋 BUOC TIEP THEO (IP LIMIT)

Loi hien tai: "1 IP chi duoc choi 3 acc cung luc"
- Kiem tra cac bot dang chay tu cung IP
- Neu qua 3 acc, can dung it hon hoac doi IP
- Hoac lien he admin server de tang gioi han

## 🗂️ CAC FILE QUAN TRONG

| File | Mo ta |
|------|-------|
| `mcc-src/MinecraftClient/Protocol/Handlers/Protocol18.cs` | Ma chinh da sua (toan bo thay doi) |
| `config.ini` | Template config goc (da sua) |
| `tests/build/bot-afk-1000-khoaddd.ini` | Config runtime (da sua) |
| `tests/build/proxy_detail.py` | Proxy bat packet |
| `tests/build/decode_channels.py` | Script decode channel |
| `tests/build/diff_channels.py` | Script diff channel |
| `tests/build/capture_mcc5/` | Capture MCC moi nhat |
| `tests/build/MinecraftClient` | Binary build moi nhat |

## 💡 LUU Y
- Khong push git (chua dung git)
- Test o thu muc `tests/build/` khong tac thu muc goc ~/geasf
- CAN DAT 10 PHUT GIUA CAC LAN TEST DE TRANH RATE-LIMIT
