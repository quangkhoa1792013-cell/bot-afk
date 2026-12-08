# Minecraft 1.21.11 — Cách client kết nối đến server (phân tích từ `minecraft-1.21.11-client.jar`)

> Nguồn: reverse-engineering trực tiếp jar client (obfuscated) bằng `javap`/strings, không dùng Ghidra.
> Phiên bản: Minecraft 1.21.11, protocol version **774**, resource pack major **75**, data pack major **94**.
> Mục tiêu: tài liệu tham chiếu cho reverse engineering/protocol research
---

## 1. Tổng quan

Minecraft client kết nối server theo **state machine nhiều pha (phases)**:

```
HANDSHAKING  →  (STATUS | LOGIN)  →  CONFIGURATION  →  PLAY
```

- **HANDSHAKING**: client gửi handshake đầu tiên, khai báo protocol version, địa chỉ/port server, và **trạng thái dự định** (status hoặc login).
- **STATUS**: ping server để lấy MOTD, player count, favicon, latency (dùng cho server list).
- **LOGIN**: xác thực danh tính (Microsoft/Mojang session), trao đổi khóa mã hóa, compression, profile.
- **CONFIGURATION**: đồng bộ registry, spawn, code of conduct, **resource pack**, trước khi vào thế giới.
- **PLAY**: gameplay chính; server vẫn có thể gửi lại `server_resource_pack` trong lúc chơi.

Mỗi pha có **registry packet riêng** (tên packet string trong bytecode), client và server chỉ xử lý packet thuộc pha hiện tại.

---

## 2. Transport & framing

- **TCP** (mặc định port 25565). Có thể đi qua proxy/VPN; Bedrock không liên quan (đây là Java Edition).
- **Framing Minecraft**: mỗi packet = `VarInt length` + `VarInt packet id` + payload. Length tính toàn bộ phần sau length (id + payload).
- **VarInt/VarLong**: little-endian 7-bit chunks, bit thứ 8 là continuation.
- **String**: VarInt length (byte count UTF-8) + bytes UTF-8.
- **Position/UUID/...**: theo format chuẩn Minecraft (UUID = 2 long).
- **Nén (compression)**: sau login, server có thể bật `login_compression` với threshold; client/server nén payload bằng zlib (deflate) khi kích thước ≥ threshold. Header packet vẫn VarInt length.
- **Mã hóa**: sau `key` exchange, toàn bộ stream được bọc bởi cipher AES (client class `wq` encoder, `wp` decoder, dùng `wo` buffer) với khóa AES 128-bit secret key trao đổi qua RSA.

### 2.1. Mã hóa (encryption)

Client-side class quan sát:
- `bfb`: sinh khóa RSA key pair, AES secret key, mã hóa/giải mã RSA, mã hóa AES stream.
- Thuật toán RSA cho trao đổi khóa; AES (cipher name `"AES"`) cho stream; RSA (`"RSA"`) cho public key.
- RSA public key exchange: server gửi `hello` kèm public key server + verify token; client sinh secret key AES, mã hóa secret key + verify token bằng RSA public key server, gửi `key`.
- Server giải mã, kiểm tra verify token, bật cipher hai chiều; client cũng bật cipher. Từ đó mọi packet đều mã hóa AES/CFB8 (Minecraft dùng AES/CFB8/NoPadding thực tế).

### 2.2. Nén (compression)

- Server gửi `login_compression` (threshold). Client lưu threshold.
- Nếu threshold ≥ 0: packet có thêm `VarInt data length` (uncompressed size) trước payload nén; nếu uncompressed size < threshold thì gửi không nén (data length = 0).
- Áp dụng cả LOGIN/CONFIGURATION/PLAY.

### 2.3. Netty pipeline (client)

Client class `wu` là connection handler chính:
- Quản lý channel, queue packet, trạng thái `ww` (protocol phase), cipher on/off, compression.
- Có marker log `a,b,c,d` cho packet debug.
- `a(javax.crypto.Cipher, javax.crypto.Cipher)` bật cipher vào pipeline.

---

## 3. Protocol phases & registries

Enum pha `wv`: `HANDSHAKING (handshake)`, `STATUS (status)`, `LOGIN (login)`, `CONFIGURATION (configuration)`, `PLAY (play)`.

### 3.1. Login registry (`aku`)

Server→client (S2C):
| tên packet | ý nghĩa |
|---|---|
| `custom_query` | server gửi custom plugin query (mod/plugin) trong login |
| `login_finished` | hoàn tất login, chuyển sang configuration |
| `hello` | bắt đầu encryption: server public key + verify token (+ có thể hostname) |
| `login_compression` | bật nén với threshold |
| `login_disconnect` | disconnect kèm reason (chat component) |

Client→server (C2S):
| tên packet | ý nghĩa |
|---|---|
| `custom_query_answer` | trả lời custom query |
| `hello` | gửi username (và có thể profile public key) |
| `key` | gửi secret key mã hóa + verify token mã hóa |
| `login_acknowledged` | client xác nhận login finished, chuyển phase |

### 3.2. Configuration registry (`ayp..ayt`)

| class | tên packet | ý nghĩa |
|---|---|---|
| `ayp` | `join_world` | server gửi thông tin world: dimension, world name, hashed seed, game mode, difficulty, max players, view distance, simulation distance, reduced debug, show death screen, do limited crafting, registry codec... |
| `ayq` | `prepare_spawn` | server báo spawn chưa sẵn sàng / chuẩn bị spawn; client phản hồi khi sẵn sàng |
| `ayr` | `server_code_of_conduct` | server gửi code of conduct (text) |
| `ays` | `server_resource_pack` | server gửi resource pack (uuid, url, hash, forced, prompt) |
| `ayt` | `synchronize_registries` | đồng bộ registries (biome, dimension type, chat type, damage type, ...) |

Client-side configuration listener: `hia` (abstract, implements server packet handler `abg`), xử lý các packet trên và gửi ACK/ready.

### 3.3. Play registry

- Server-side play handler: `ayg` (extends `ayf`, implements `acq, xv`).
- Client-side play handler: không liệt kê đầy đủ trong phân tích này; packet PLAY rất nhiều (movement, chunk, entity, inventory, chat, sound, particle, ...).
- Server có thể gửi `server_resource_pack` lại trong PLAY (class `ays`).

### 3.4. Status (không liệt kê chi tiết)

- Dùng để ping: server trả version, players (max/online/sample), description, favicon, enforces secure chat, previews chat.
- Client gửi status request + ping (payload long) để đo latency.

---

## 4. Luồng kết nối chi tiết (client → server)

### Bước 0 — Chuẩn bị client

- Client đọc server address (host + port) từ server list / direct connect / quick play.
- Resolve DNS, tạo TCP socket.
- Tạo `wu` connection object, channel pipeline (frame decoder, cipher placeholder, compression placeholder).
- Trạng thái ban đầu `HANDSHAKING`.

### Bước 1 — HANDSHAKE (C2S)

Client gửi handshake packet (chưa mã hóa, chưa nén):
- `protocol version` = 774 (VarInt)
- `server address` (String) — hostname người dùng nhập (dùng cho virtual hosting/SRV)
- `server port` (Unsigned Short)
- `next state` (VarInt): `1` = STATUS, `2` = LOGIN

Sau handshake:
- Nếu next state = STATUS → chuyển sang STATUS phase, gửi status request.
- Nếu next state = LOGIN → chuyển sang LOGIN phase.

### Bước 2 — STATUS (tuỳ chọn, cho server list)

Client:
1. Gửi `status request` (packet rỗng).
2. Server trả `status response` (JSON: version, players, description, favicon base64, previewsChat, enforcesSecureChat).
3. Client gửi `ping request` (long payload = timestamp).
4. Server trả `pong response` (cùng long).
5. Client tính latency, hiển thị.

Không đi vào PLAY.

### Bước 3 — LOGIN

#### 3.1. Client hello (C2S)

Client gửi `hello`:
- `name` (String): username
- (tuỳ version) `profileId`? `publicKey`? Trong 1.21.11 có thể gửi profile public key nếu có (signing key). Client class `hie` có `b(java.lang.String)` sinh profile key.

Server nhận, kiểm tra username, bắt đầu auth.

#### 3.2. Server hello (S2C)

Server gửi `hello`:
- `serverId` (String, thường `""` hoặc hostname)
- `publicKey` (byte[] RSA public key server)
- `verifyToken` (byte[] ngẫu nhiên)
- (có thể) `shouldAuthenticate` / hostname

#### 3.3. Client key (C2S)

Client (`hie.a(akz, cipher, cipher)`):
1. Sinh AES secret key (16 byte) + IV? Minecraft dùng secret key làm IV (AES/CFB8).
2. Mã hóa secret key bằng RSA public key server → `sharedSecret` encrypted.
3. Mã hóa `verifyToken` bằng RSA public key server.
4. Gửi `key` packet: encrypted shared secret + encrypted verify token + (tuỳ) client signing public key + signature.
5. Client bật cipher giải mã/mã hóa bằng secret key.

#### 3.4. Server xác thực & bật mã hóa

Server giải mã shared secret + verify token, kiểm tra verify token khớp. Nếu OK:
- Bật cipher hai chiều.
- (Tuỳ config) gửi `login_compression` (threshold).
- Xác thực session với auth server (Microsoft/Mojang): server gọi `https://sessionserver.mojang.com/session/minecraft/hasJoined?username=...&serverId=...` (serverId = SHA-1 hex của shared secret + public key server). Auth server trả profile (UUID, name, properties: textures skin/cape).
- Nếu auth fail → `login_disconnect`.

#### 3.5. Login finished (S2C)

Server gửi `login_finished`:
- `uuid` (UUID)
- `username` (String)
- `properties` (array of {name, value, signature}) — skin/cape
- (có thể) profile public key data

Client nhận (`hie.a(akt)`), lưu profile, chuyển trạng thái sang chờ `login_acknowledged`.

#### 3.6. Client login acknowledged (C2S)

Client gửi `login_acknowledged` (rỗng). Chuyển phase sang CONFIGURATION.

#### 3.7. Custom query (tuỳ)

Trong quá trình login, server có thể gửi `custom_query` (id, channel, payload). Client trả `custom_query_answer` (id, found boolean, payload). Dùng cho plugin/mod (Velocity, BungeeCord, etc.). Nếu client không hỗ trợ → answer found=false.

---

## 5. Pha CONFIGURATION

Sau login, server gửi một chuỗi task để client chuẩn bị. Client listener `hia` xử lý.

### 5.1. Đồng bộ registries (`synchronize_registries`)

Server gửi `synchronize_registries`:
- Danh sách registry entries: registry id (Identifier) + list entries {key Identifier, value NBT?/data}.
- Bao gồm: `minecraft:dimension_type`, `minecraft:worldgen/biome`, `minecraft:chat_type`, `minecraft:damage_type`, `minecraft:trim_pattern`, `minecraft:trim_material`, `minecraft:banner_pattern`, `minecraft:painting_variant`, `minecraft:cat_variant`, `minecraft:frog_variant`, `minecraft:cow_variant`, `minecraft:pig_variant`, `minecraft:chicken_variant`, `minecraft:wolf_variant`, `minecraft:wolf_sound_variant`, `minecraft:zombie_nautilus_variant`, etc. (tuỳ version).
- Client lưu vào registry holder, dùng để decode world data sau này.

### 5.2. Join world (`join_world`)

Server gửi `join_world`:
- `dimension` (Identifier)
- `worldName` (Identifier? hashed?)
- `hashedSeed` (long)
- `gameMode` (VarInt enum)
- `previousGameMode` (VarInt, -1 nếu none)
- `isDebug` (boolean)
- `isFlat` (boolean)
- `hasDeathLocation` (boolean) + dimension + position
- `portalCooldown` (VarInt)
- `seaLevel` (VarInt)
- `viewDistance` (VarInt)
- `simulationDistance` (VarInt)
- `reducedDebugInfo` (boolean)
- `showDeathScreen` (boolean? actually limited crafting)
- `doLimitedCrafting` (boolean)
- `commonPlayerSpawnInfo`? (position, yaw, pitch)
- `enforcesSecureChat` (boolean)
- `isDebug` etc.
- Registry codec? (trong 1.21.x có thể gửi `Registry` data qua synchronize_registries riêng)

Client nhận, tạo ClientLevel, set player spawn, game mode, view distance.

### 5.3. Prepare spawn (`prepare_spawn`)

Server gửi `prepare_spawn`:
- `x,y,z` (double) spawn position? hoặc flag not ready.
- Client phản hồi khi spawn terrain loaded (gửi ready packet). Server class `ayq` có message "Player spawn was not ready".

### 5.4. Server code of conduct (`server_code_of_conduct`)

Server gửi text (component) code of conduct. Client hiển thị dialog yêu cầu accept. Nếu player accept → gửi ACK; nếu không → disconnect.

### 5.5. Resource pack (`server_resource_pack`) — chi tiết ở mục 6.

### 5.6. Client ready

Client gửi packet báo configuration hoàn tất (ACK configuration). Server chuyển client sang PLAY, gửi `login` play? Actually server sends play login packet (player info, abilities, etc.) và bắt đầu stream chunk/entity.

---

## 6. Resource pack flow (server gửi pack, client phản hồi trạng thái)

### 6.1. Server packet `server_resource_pack` (class `abo`)

Fields (theo record `abo`):
| field | type | ý nghĩa |
|---|---|---|
| `uuid` | UUID | id duy nhất của pack request (để track nhiều pack) |
| `url` | String | URL HTTP(S) trỏ tới file `.zip` resource pack |
| `hash` | String | SHA-1 hex hash của file (client verify sau download) |
| `forced` | boolean | nếu true, client **bắt buộc** phải load; nếu không load thành công → disconnect |
| `prompt` | Optional<Text Component> | message hiển thị cho người chơi (tuỳ chọn) |

Server-side handler: `ays` (implements `axv`), gửi packet khi cần.

### 6.2. Client xử lý (`hia.a(abo)`)

Client listener `hia` (abstract configuration handler) có method `a(abo)`:
1. Nhận pack request.
2. Kiểm tra cache local (theo hash/uuid) — nếu đã có pack với cùng hash, có thể bỏ qua download.
3. Nếu có prompt → hiển thị dialog (Accept/Decline) cho người chơi (trừ khi forced).
4. Tải file từ `url` qua HTTP GET (client có HTTP download logic trong `hia`: `a(java.util.UUID, java.net.URL, java.lang.String, boolean, yh)`).
5. Verify SHA-1 hash của file tải về; nếu mismatch → `FAILED_DOWNLOAD` / `INVALID_URL`.
6. Giải nén/validate pack format (pack.mcmeta, version).
7. Áp dụng pack vào resource manager.
8. Gửi status packet `acb` (UUID + enum) cho server ở mỗi giai đoạn.

### 6.3. Client status packet `resource_pack` (class `acb`)

Fields:
| field | type |
|---|---|
| `uuid` | UUID (khớp request) |
| `status` | enum `acb$a` |

Enum `acb$a` (8 trạng thái):
| enum | ý nghĩa |
|---|---|
| `ACCEPTED` | client chấp nhận tải (user click accept / auto) |
| `DOWNLOADED` | download xong |
| `SUCCESSFULLY_LOADED` | pack đã load và áp dụng thành công |
| `DECLINED` | người chơi từ chối (hoặc auto-decline) |
| `FAILED_DOWNLOAD` | lỗi tải/verify hash |
| `FAILED_RELOAD` | lỗi reload/re-apply |
| `INVALID_URL` | URL không hợp lệ |
| `DISCARDED` | pack bị bỏ (ví dụ pack mới thay thế, hoặc cache) |

Client gửi nhiều status theo tiến trình: thường `ACCEPTED` → `DOWNLOADED` → `SUCCESSFULLY_LOADED`. Nếu lỗi: `FAILED_DOWNLOAD`/`INVALID_URL`/`FAILED_RELOAD`. Nếu user từ chối: `DECLINED`.

### 6.4. Hành vi forced

- Nếu `forced = true` và client **không** gửi `SUCCESSFULLY_LOADED` (tức declined/failed/invalid) → server disconnect client (kick với reason).
- Nếu `forced = false` → server có thể tiếp tục cho join dù client decline; pack không áp dụng.

### 6.5. Cache & retry

- Client cache pack theo hash/uuid trong thư mục resource packs (`.minecraft/resourcepacks` hoặc cache server packs). Nếu hash đã có, có thể skip download và gửi `SUCCESSFULLY_LOADED` nhanh.
- Server có thể gửi lại `server_resource_pack` với UUID mới để force reload.
- Trong PLAY, server cũng có thể gửi pack (reload pack runtime).

### 6.6. Server-side handling

Server class `ayg` (play) có method `a(acb)` nhận status từ client:
- Theo dõi trạng thái từng player cho từng pack UUID.
- Nếu forced và status != SUCCESSFULLY_LOADED → kick.
- Có thể trigger logic (ví dụ: teleport, boss bar) khi pack loaded.

---

## 7. Server-side listeners / classes

| class | vai trò |
|---|---|
| `ayh` | server connection listener (accept TCP, tạo `ayk`) |
| `ayk` | server-side login handler (encryption, auth, compression) |
| `ayg` | server-side play handler (packet handling, resource pack status) |
| `ays` | server-side resource pack sender |
| `ayq` | prepare spawn handler |
| `ayp` | join world sender |
| `ayr` | code of conduct sender |
| `ayt` | registry sync sender |

## 8. Client-side listeners / classes

| class | vai trò |
|---|---|
| `wu` | connection manager (channel, cipher, compression, phase) |
| `hie` | client-side login handler (hello, key, encryption, profile) |
| `hia` | client-side configuration handler (join world, spawn, code of conduct, **resource pack download**) |
| `bfb` | crypto utilities (RSA/AES) |

---

## 9. Các packet PLAY (tóm tắt)

Không liệt kê đầy đủ (hàng trăm packet). Nhóm chính:
- **Player**: position/rotation, abilities, on ground, sprint, sneak, vehicle move.
- **World**: chunk data, block change, multi-block change, light update, unload chunk, time update, weather.
- **Entity**: spawn, destroy, move, rotate, head look, velocity, teleport, metadata, equipment, animation, status.
- **Inventory**: window open/close, slot set, transaction confirm, creative action, container click.
- **Chat**: chat message, system message, player chat (signed), command suggestions, command execution.
- **Sound/Particle/Effect**: sound, particle, explosion, game event, title/subtitle/action bar.
- **Scoreboard/Team/Boss bar/Tab list**: player info, tab list, boss bar, scoreboard.
- **Resource pack**: `server_resource_pack` có thể gửi lại; client phản hồi `resource_pack`.

---

## 10. Có thể "nghe server bảo client gửi gói tin X, rồi mình gửi y chang" không?

**Trả lời ngắn: Không đơn giản chỉ copy bytes.** Có thể tái hiện *về mặt ngữ nghĩa* nếu bạn implement đầy đủ protocol, nhưng không thể replay raw packet giữa các connection.

Lý do:

1. **Mã hóa per-connection**: mỗi connection sinh AES secret key qua RSA handshake; packet bytes bị mã hóa AES/CFB8. Copy bytes từ connection A sang B sẽ giải mã sai (khóa khác) → server reject/garbage.
2. **Nén & framing**: compression threshold và zlib state; raw bytes phụ thuộc vào kích thước payload trước đó.
3. **State machine & thứ tự**: server chỉ chấp nhận packet đúng pha; gửi `login_acknowledged` khi đang PLAY → disconnect. Phải đi đúng thứ tự handshake→login→config→play.
4. **Session auth & UUID**: server xác thực với auth server; giả mạo packet không qua auth → invalid session. Cần account hợp lệ + serverId hash.
5. **Verify token / nonce**: `hello`→`key` yêu cầu mã hóa verify token server gửi; replay token cũ sẽ fail.
6. **Resource pack hash**: client phải tải đúng file và verify SHA-1; server có thể kiểm tra status; gửi `SUCCESSFULLY_LOADED` giả mà không load → desync (client không có texture) nhưng server có thể không phát hiện ngay; tuy nhiên anti-cheat/mod có thể check.
7. **Timing & keep-alive**: server gửi keep-alive với ID ngẫu nhiên, client phải trả cùng ID trong thời gian; replay cũ → timeout/kick.
8. **Sequence/acknowledgement**: nhiều packet có ID transaction (container click, teleport confirm) phải khớp server expectation; replay sai → rollback/kick.
9. **Rate limit & anti-bot**: server/mod (AntiBot, Vulcan, Grim, etc.) kiểm tra timing, packet order, fingerprint.

**Kết luận thực dụng**:
- Nếu mục tiêu là **bot/client tùy chỉnh**: phải implement client protocol đầy đủ (TCP + framing + handshake + encryption + compression + auth + state machine + packet codec), không replay.
- Nếu mục tiêu là **replay/debug**: chỉ dùng để phân tích (Wireshark + decrypt với key đã có) trong môi trường của chính bạn, không gửi lại.
- Không nên dùng để bypass server security/anti-cheat; vi phạm ToS và có thể bị ban/legal.

---

## 11. Ghi chú & giới hạn phân tích

- Tên class là **obfuscated** (a,b,c...); ánh xạ sang tên gốc dựa trên method/field/strings. Có thể sai lệch nhỏ.
- Chưa decompile logic chi tiết của `hia` (download HTTP, cache path, verify) và `ayk` (auth flow) vì không có decompiler; chỉ dựa trên method signatures + strings.
- Chưa liệt kê đầy đủ packet PLAY (hàng trăm) và STATUS.
- Protocol có thể thay đổi theo version; tài liệu này dành cho 1.21.11 (protocol 774).
- Không bao gồm Bedrock Edition protocol (khác hoàn toàn).

---

## 12. Tham chiếu nhanh: tên packet strings đã thu thập

**Login (aku):** `custom_query`, `login_finished`, `hello`, `login_compression`, `login_disconnect`, `custom_query_answer`, `key`, `login_acknowledged`.

**Configuration (ayp..ayt):** `join_world`, `prepare_spawn`, `server_code_of_conduct`, `server_resource_pack`, `synchronize_registries`.

**Resource pack status (acb$a):** `SUCCESSFULLY_LOADED`, `DECLINED`, `FAILED_DOWNLOAD`, `ACCEPTED`, `DOWNLOADED`, `INVALID_URL`, `FAILED_RELOAD`, `DISCARDED`.

**Phases (wv):** `HANDSHAKING (handshake)`, `STATUS (status)`, `LOGIN (login)`, `CONFIGURATION (configuration)`, `PLAY (play)`.

**Crypto:** RSA (key exchange), AES (stream cipher); class `bfb` sinh key, `wq/wp/wo` mã hóa stream.
