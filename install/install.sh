#!/usr/bin/env bash
set -euo pipefail

INSTALLER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_RAW="https://raw.githubusercontent.com/quangkhoa1792013-cell/bot-afk/main"
RELEASE_BASE="https://github.com/quangkhoa1792013-cell/bot-afk/releases/latest/download"
SCRIPT_PRESET=""
SOURCE_MODE="auto"

# Thư mục mặc định lưu bot của người dùng (hệ thống)
DEFAULT_BOT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/bot-mcc/bots"
MCC_SHARED_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/bot-mcc"
MCC_SHARED_BINARY="$MCC_SHARED_DIR/MinecraftClient"

ask() {
    local prompt="$1" default="${2:-}" answer
    if [ -n "$default" ]; then printf '%s [%s]: ' "$prompt" "$default" >&2
    else printf '%s: ' "$prompt" >&2; fi
    IFS= read -r answer || true
    printf '%s\n' "${answer:-$default}"
}

expand_path() {
    local path="$1"
    case "$path" in
        '~') printf '%s\n' "$HOME" ;;
        '~/'*) printf '%s/%s\n' "$HOME" "${path#~/}" ;;
        /*) printf '%s\n' "$path" ;;
        *) printf '%s/%s\n' "$(pwd)" "$path" ;;
    esac
}

fetch() {
    local url="$1" output="$2"
    if command -v curl >/dev/null 2>&1; then
        curl -fL --retry 2 --connect-timeout 15 -o "$output" "$url"
    elif command -v wget >/dev/null 2>&1; then
        wget -O "$output" "$url"
    else
        return 127
    fi
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --script) SCRIPT_PRESET="${2:-}"; shift 2 ;;
        --offline) SOURCE_MODE="offline"; shift ;;
        --download) SOURCE_MODE="download"; shift ;;
        --build) SOURCE_MODE="build"; shift ;;
        -h|--help) echo "Dùng: ./install.sh [--script FILE] [--offline|--download|--build]"; exit 0 ;;
        *) echo "[!] Tham số không hợp lệ: $1" >&2; exit 2 ;;
    esac
done

echo "=== Cài đặt bot KingMC ==="

# --- BƯỚC 1: Nhập tất cả thông tin trước khi tạo gì ---
BOT_ACCOUNT="$(ask "Tên trong game (tài khoản Minecraft)" "")"
if ! [[ "$BOT_ACCOUNT" =~ ^[A-Za-z0-9_]{1,16}$ ]]; then
    echo "[!] Tên trong game chỉ được 1-16 ký tự: chữ, số, dấu gạch dưới." >&2
    exit 1
fi

BOT_ALIAS="$(ask "Tên gọi nhớ cho bot (bỏ trống = dùng tên trong game)" "")"
BOT_NAME="${BOT_ALIAS:-$BOT_ACCOUNT}"
if ! [[ "$BOT_NAME" =~ ^[A-Za-z0-9_-]{1,32}$ ]]; then
    echo "[!] Tên gọi nhớ chỉ được dùng chữ, số, dấu gạch dưới và gạch ngang." >&2
    exit 1
fi

BOT_SERVER="$(ask "Địa chỉ server Minecraft" "kingmc.vn")"
if ! [[ "$BOT_SERVER" =~ ^[A-Za-z0-9._:-]+$ ]]; then
    echo "[!] Địa chỉ server không đúng định dạng." >&2
    exit 1
fi

SCRIPT_INPUT="$(ask "Đường dẫn file script đăng nhập có sẵn (bỏ trống = tạo mới)" "")"

DEFAULT_DIR="$DEFAULT_BOT_DIR/$BOT_NAME"
INSTALL_INPUT="$(ask "Thư mục cài bot (bỏ trống = $DEFAULT_DIR)" "")"
if [ -z "$INSTALL_INPUT" ]; then
    TARGET_DIR="$DEFAULT_DIR"
else
    TARGET_DIR="$(expand_path "$INSTALL_INPUT")"
fi
TARGET_DIR="$(realpath -m "$TARGET_DIR" 2>/dev/null || printf '%s' "$TARGET_DIR")"

INSTALL_COMMAND="$(ask "Cài lệnh 'bot' để quản lý bot? (y/n)" "y")"

# --- BƯỚC 2: Hiển thị tóm tắt và xác nhận trước khi tạo ---
echo ""
echo "=== TÓM TẮT THÔNG TIN ĐÃ NHẬP ==="
echo "Tên gọi nhớ:  $BOT_NAME"
echo "Tài khoản:    $BOT_ACCOUNT"
echo "Server:       $BOT_SERVER"
echo "Thư mục:      $TARGET_DIR"
echo "Script login: ${SCRIPT_INPUT:-(sẽ tạo mới)}"
echo "Lệnh 'bot':   $([ "$INSTALL_COMMAND" = "y" ] || [ "$INSTALL_COMMAND" = "Y" ] && echo "cài" || echo "không cài")"
echo ""
CONFIRM="$(ask "Xác nhận tạo bot với thông tin trên? (y/n)" "n")"
if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
    echo "Đã hủy tạo bot."
    exit 0
fi

# --- BƯỚC 3: Kiểm tra trùng tên trong registry trước khi tạo file ---
# Dùng đúng registry mà lệnh 'bot' đang đọc (~/.config/bot-mcc/bots.conf).
REG_DIR="$MCC_SHARED_DIR"
REG_FILE="$REG_DIR/bots.conf"
mkdir -p "$REG_DIR"
touch "$REG_FILE"

if grep -qE "^${BOT_NAME}\|" "$REG_FILE" 2>/dev/null; then
    EXISTING_DIR="$(grep "^${BOT_NAME}|" "$REG_FILE" | head -1 | cut -d'|' -f2)"
    # Chỉ chặn khi bot cũ còn file thật. Nếu thư mục/file đã bị xóa thì coi là mục cũ,
    # cho phép cài lại và thay entry — tránh trường hợp xóa sạch mà installer vẫn kẹt.
    if [ -n "$EXISTING_DIR" ] && [ -f "$EXISTING_DIR/$BOT_NAME.sh" ]; then
        echo "[!] Bot '$BOT_NAME' đã có trong danh sách tại $EXISTING_DIR." >&2
        echo "    Dùng 'bot edit $BOT_NAME' để sửa, hoặc 'bot remove $BOT_NAME' để gỡ rồi thêm lại." >&2
        exit 1
    fi
    echo "[*] Mục cũ '$BOT_NAME' không còn file ($EXISTING_DIR) — sẽ thay bằng bản mới."
fi

# --- BƯỚC 4: Tạo thư mục và file (chỉ sau khi xác nhận) ---
mkdir -p "$TARGET_DIR/bots" "$TARGET_DIR/scripts" "$TARGET_DIR/logs"

BOT_INI="$TARGET_DIR/bots/$BOT_NAME.ini"
LOGIN_SCRIPT="$TARGET_DIR/scripts/login_$BOT_NAME.txt"

if [ -e "$TARGET_DIR/bots/$BOT_NAME.sh" ]; then
    echo "[!] Bot '$BOT_NAME' đã tồn tại tại $TARGET_DIR. Không ghi đè file đang dùng." >&2
    exit 1
fi

# Sao chép cấu hình mẫu — không ghi đè nếu file đã có nội dung.
CONFIG_KEPT=0
if [ -e "$BOT_INI" ] && [ -s "$BOT_INI" ]; then
    CONFIG_KEPT=1
    echo "[*] Giữ cấu hình đã có: $BOT_INI"
elif [ -f "$INSTALLER_DIR/config.ini" ]; then
    cp "$INSTALLER_DIR/config.ini" "$BOT_INI"
else
    echo "[*] Đang tải cấu hình mẫu..."
    fetch "$REPO_RAW/config.ini" "$BOT_INI" || true
fi
if [ ! -s "$BOT_INI" ]; then
    cat > "$BOT_INI" <<EOF
[Main.Advanced]
EnableSentry = false
MinecraftVersion = "1.21.11"
BrandInfo = "vanilla"
TerrainAndMovements = false
InventoryHandling = true
EntityHandling = true
ExitOnFailure = true

[Console.General]
ConsoleMode = "classic"
EOF
fi

if [ "$CONFIG_KEPT" = 0 ]; then
    sed -i \
        -e 's/^EnableSentry = .*/EnableSentry = false/' \
        -e 's/^ExitOnFailure = .*/ExitOnFailure = true/' \
        -e 's/^BrandInfo = .*/BrandInfo = "vanilla"/' \
        -e 's/^TerrainAndMovements = .*/TerrainAndMovements = false/' \
        -e 's/^InventoryHandling = .*/InventoryHandling = true/' \
        -e 's/^EntityHandling = .*/EntityHandling = true/' \
        -e 's/^ConsoleMode = .*/ConsoleMode = "classic"/' \
        "$BOT_INI"
fi

# Script scheduler (chỉ thêm khi cấu hình mới; giữ nguyên nếu người dùng đã có).
if [ "$CONFIG_KEPT" = 0 ]; then
    tmp_ini="$BOT_INI.tmp"
    awk '
        /^\[ChatBot\.ScriptScheduler\]$/ { skipping=1; next }
        skipping && /^\[ChatBot\./ { skipping=0 }
        !skipping { print }
    ' "$BOT_INI" > "$tmp_ini"
    cat >> "$tmp_ini" <<EOF

[ChatBot.ScriptScheduler]
Enabled = true

[[ChatBot.ScriptScheduler.TaskList]]
Task_Name = "auto login $BOT_NAME"
Trigger_On_Login = true
Trigger_On_Times = { Enable = false, Times = [] }
Trigger_On_Interval = { Enable = false, MinTime = 1.0, MaxTime = 10.0 }
Action = "script scripts/login_$BOT_NAME.txt"
EOF
    mv "$tmp_ini" "$BOT_INI"
fi

# File script đăng nhập — không ghi đè nếu file đã có nội dung (trừ khi người dùng chỉ rõ --script).
if [ -n "$SCRIPT_INPUT" ]; then
    SCRIPT_SOURCE="$(expand_path "$SCRIPT_INPUT")"
    [ -f "$SCRIPT_SOURCE" ] || { echo "[!] Không tìm thấy file script: $SCRIPT_SOURCE" >&2; exit 1; }
    cp "$SCRIPT_SOURCE" "$LOGIN_SCRIPT"
elif [ -e "$LOGIN_SCRIPT" ] && [ -s "$LOGIN_SCRIPT" ]; then
    echo "[*] Giữ script đăng nhập đã có: $LOGIN_SCRIPT"
else
    LOGIN_COMMAND="$(ask "Lệnh đăng nhập (bỏ trống để để trống file)" "")"
    if [ -n "$LOGIN_COMMAND" ]; then
        cat > "$LOGIN_SCRIPT" <<EOF
send da hoat dong
wait 140
send $LOGIN_COMMAND
wait 60
send $LOGIN_COMMAND
wait 60
inventory 0 click 40
wait 60
inventory 1 click 24
wait 60
send /afk
wait 40
inventory 1 click 22
EOF
    else
        cat > "$LOGIN_SCRIPT" <<EOF
# Thêm các lệnh bot cần gửi sau khi vào server.
# Ví dụ:
# wait 140
# send /login mat_khau
EOF
    fi
fi
chmod 600 "$LOGIN_SCRIPT" "$BOT_INI"

# Script chạy bot (runner) — đợi "XÁC MINH THÀNH CÔNG" trước khi coi là vào được
cat > "$TARGET_DIR/bots/$BOT_NAME.sh" <<'RUNNER_EOF'
#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MCC_SHARED_BINARY="${XDG_CONFIG_HOME:-$HOME/.config}/bot-mcc/MinecraftClient"
ACCOUNT="__ACCOUNT__"
SERVER="__SERVER__"
INI_SOURCE="$ROOT/bots/__NAME__.ini"
INI_TMP="/tmp/bot-afk-${UID}-__NAME__.ini"
trap 'exit 0' INT TERM
cd "$ROOT" || exit 1

mkdir -p logs 2>/dev/null

while true; do
    hour=$(date +%H); minute=$(date +%M)
    now_minutes=$((10#$hour * 60 + 10#$minute))
    if [ "$now_minutes" -ge 240 ] && [ "$now_minutes" -lt 320 ]; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] Server đang bảo trì. Thử lại sau 30 giây."
        sleep 30
        continue
    fi
    if [ ! -x "$MCC_SHARED_BINARY" ]; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] [!] Thiếu $MCC_SHARED_BINARY -> đợi 60s thử lại (không spam)..."
        sleep 60
        continue
    fi
    if [ ! -f "$INI_SOURCE" ]; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] [!] Thiếu $INI_SOURCE -> đợi 60s thử lại..."
        sleep 60
        continue
    fi
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] ▶️  $MCC_SHARED_BINARY $INI_SOURCE -> $INI_TMP $ACCOUNT - $SERVER"
    cp -f "$INI_SOURCE" "$INI_TMP" 2>/dev/null
    chmod 600 "$INI_TMP" 2>/dev/null || true
    LOG_FILE="$ROOT/logs/${ACCOUNT}_last.log"
    HIST_FILE="$ROOT/logs/${ACCOUNT}_$(date +%F).log"
    STATE_FILE="$ROOT/logs/${ACCOUNT}_state"
    rm -f "$STATE_FILE" 2>/dev/null || true
    printf '\n===== %s =====\n' "$(date '+%Y-%m-%d %H:%M:%S')" >> "$HIST_FILE"
    # Chạy MCC trong pty (script) để console MCC vẫn nhận phím như bình thường,
    # đồng thời output hiện trên tmux, ghi LOG_FILE và nối tiếp vào log ngày.
    script -qef -c "\"$MCC_SHARED_BINARY\" \"$INI_TMP\" \"$ACCOUNT\" - \"$SERVER\"" /dev/null | tee "$LOG_FILE" | tee -a "$HIST_FILE"
    EXIT_CODE=${PIPESTATUS[0]}

    # Chỉ vào lại ngay (2s) khi bị kick xác minh của server.
    # Lỗi đăng nhập thì dừng hẳn và báo rõ, không lặp vô hạn.
    if grep -qiE "xác minh thành công" "$LOG_FILE" 2>/dev/null; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] ✔ Kick xác minh -> vào lại ngay sau 2s..."
        sleep 2
        continue
    fi

    LOGIN_ERROR="$(grep -m1 -E '^\[MCC\] .*(sai mật khẩu|chưa đăng nhập|Đăng nhập thất bại|login failed)' "$LOG_FILE" 2>/dev/null | sed -E 's/^\[MCC\] //')"
    if [ -n "$LOGIN_ERROR" ]; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] ✖ Dừng bot: lỗi đăng nhập -> $LOGIN_ERROR"
        LOGIN_ERROR="${LOGIN_ERROR//$'\r'/}"
        printf 'login_error|%s|%s\n' "$(date '+%F %T')" "${LOGIN_ERROR//|/-}" > "$STATE_FILE" 2>/dev/null || true
        echo "[$(date '+%Y-%m-%d %H:%M:%S')]   Sửa mật khẩu trong $ROOT/scripts/login_${ACCOUNT}.txt rồi chạy lại bot."
        exit 2
    fi

    echo "[$(date '+%Y-%m-%d %H:%M:%S')] ⚠️  Bot dừng (mã $EXIT_CODE) vì lý do khác -> thử lại sau 90 giây."
    sleep 90
done
RUNNER_EOF

sed -i "s/__ACCOUNT__/$BOT_ACCOUNT/g; s/__SERVER__/$BOT_SERVER/g; s/__NAME__/$BOT_NAME/g" "$TARGET_DIR/bots/$BOT_NAME.sh"
chmod +x "$TARGET_DIR/bots/$BOT_NAME.sh"

# Script tmux
cat > "$TARGET_DIR/bots/${BOT_NAME}_tmux.sh" <<'TMUX_EOF'
#!/usr/bin/env bash
set -e
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SESSION="mc_bot"
WINDOW="__NAME__"
background=0
[ "${1:-}" = "--bg" ] && background=1
if tmux list-windows -t "$SESSION" -F '#{window_name}' 2>/dev/null | grep -Fxq "$WINDOW"; then
    echo "Bot $WINDOW đã chạy trong tmux."
elif tmux has-session -t "=$SESSION" 2>/dev/null; then
    tmux new-window -t "$SESSION" -n "$WINDOW" "bash \"$ROOT/bots/__NAME__.sh\""
else
    tmux new-session -d -s "$SESSION" -n "$WINDOW" "bash \"$ROOT/bots/__NAME__.sh\""
fi
tmux set-option -t "$SESSION" allow-rename off 2>/dev/null || true
[ "$background" -eq 1 ] || exec tmux attach-session -t "$SESSION"
TMUX_EOF

sed -i "s/__NAME__/$BOT_NAME/g" "$TARGET_DIR/bots/${BOT_NAME}_tmux.sh"
chmod +x "$TARGET_DIR/bots/${BOT_NAME}_tmux.sh"

# --- Cài binary MinecraftClient ---
install_binary() {
    local arch asset temp source_project choice
    mkdir -p "$MCC_SHARED_DIR"
    if [ -x "$MCC_SHARED_BINARY" ]; then
        echo "Đã dùng MinecraftClient chung: $MCC_SHARED_BINARY"
        return 0
    fi
    if [ -n "${BOT_BINARY_SOURCE:-}" ] && [ -f "$BOT_BINARY_SOURCE" ]; then
        cp "$BOT_BINARY_SOURCE" "$MCC_SHARED_BINARY"; chmod +x "$MCC_SHARED_BINARY"; return 0
    fi
    if [ -x "$TARGET_DIR/MinecraftClient" ]; then
        cp "$TARGET_DIR/MinecraftClient" "$MCC_SHARED_BINARY"
        chmod +x "$MCC_SHARED_BINARY"
        echo "Đã chuyển MinecraftClient có sẵn sang dùng chung."
        return 0
    fi
    if [ -f "$INSTALLER_DIR/MinecraftClient" ] && [ "$SOURCE_MODE" != build ] && [ "$SOURCE_MODE" != download ]; then
        cp "$INSTALLER_DIR/MinecraftClient" "$MCC_SHARED_BINARY"
        echo "Đã dùng MinecraftClient đi kèm gói cài đặt."
        return 0
    fi
    if [ "$SOURCE_MODE" = offline ]; then echo "[!] Gói cài đặt thiếu MinecraftClient." >&2; return 1; fi
    if [ "$SOURCE_MODE" = auto ]; then
        if [ -t 0 ]; then
            choice="$(ask "Nguồn MinecraftClient: 1) tải bản có sẵn, 2) tự build từ mã nguồn" "1")"
            [ "$choice" = 2 ] && SOURCE_MODE=build || SOURCE_MODE=download
        else SOURCE_MODE=download; fi
    fi
    if [ "$SOURCE_MODE" = download ]; then
        arch="$(uname -m)"
        case "$arch" in
            x86_64|amd64) asset="MinecraftClient-linux-x64" ;;
            aarch64|arm64) asset="MinecraftClient-linux-arm64" ;;
            *) echo "[!] Máy chưa có bản tải sẵn cho kiến trúc $arch. Sẽ thử tự build."; SOURCE_MODE=build ;;
        esac
        if [ "$SOURCE_MODE" = download ]; then
            temp="$MCC_SHARED_DIR/.MinecraftClient.download"
            echo "Đang tải $asset..."
            if fetch "$RELEASE_BASE/$asset" "$temp"; then mv "$temp" "$MCC_SHARED_BINARY"; chmod +x "$MCC_SHARED_BINARY"; return 0; fi
            rm -f "$temp"
            echo "[!] Tải thất bại. Sẽ thử build từ mã nguồn."
            SOURCE_MODE=build
        fi
    fi
    source_project="$INSTALLER_DIR/mcc-src/MinecraftClient/MinecraftClient.csproj"
    if [ "$SOURCE_MODE" = build ] && command -v dotnet >/dev/null 2>&1 && [ -f "$source_project" ]; then
        arch="$(uname -m)"
        case "$arch" in x86_64|amd64) arch=x64;; aarch64|arm64) arch=arm64;; *) arch=x64;; esac
        temp="$(mktemp -d)"
        echo "Đang build MinecraftClient..."
        dotnet publish "$source_project" -c Release -r "linux-$arch" --self-contained true \
            -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -o "$temp"
        cp "$temp/MinecraftClient" "$MCC_SHARED_BINARY"
        chmod +x "$MCC_SHARED_BINARY"
        rm -rf "$temp"
        return 0
    fi
    echo "[!] Không thể lấy MinecraftClient. Dùng gói cài đặt có sẵn hoặc cài .NET SDK để tự build." >&2
    return 1
}

install_binary
chmod +x "$MCC_SHARED_BINARY"

# --- Cài wrapper lệnh 'bot' (tự tìm project, không cần cứng đường dẫn) ---
SHARE_DIR="$HOME/.local/share/bot-afk"
REG_DIR="$MCC_SHARED_DIR"
mkdir -p "$SHARE_DIR/bin" "$SHARE_DIR/completions" "$HOME/.local/bin" "$REG_DIR"
cp "$INSTALLER_DIR/install.sh" "$SHARE_DIR/install.sh"
[ -f "$INSTALLER_DIR/config.ini" ] && cp "$INSTALLER_DIR/config.ini" "$SHARE_DIR/config.ini"
for helper in bot bot_tmux_run.sh bot_tmux_log.sh bot_cycle_log.py; do
    if [ -f "$INSTALLER_DIR/bin/$helper" ]; then
        cp "$INSTALLER_DIR/bin/$helper" "$SHARE_DIR/bin/$helper"
    elif [ "$helper" = bot ]; then
        fetch "$REPO_RAW/bin/bot" "$SHARE_DIR/bin/bot" || true
    fi
done
[ -f "$INSTALLER_DIR/bots/bot-completion.bash" ] \
    && cp "$INSTALLER_DIR/bots/bot-completion.bash" "$SHARE_DIR/completions/bot.bash"
[ -f "$INSTALLER_DIR/bots/_bot" ] \
    && cp "$INSTALLER_DIR/bots/_bot" "$SHARE_DIR/completions/_bot"

# Wrapper tại ~/.local/bin/bot — tự tìm thư mục project chứa bin/bot + install.sh
cat > "$HOME/.local/bin/bot" <<'WRAPPER_EOF'
#!/usr/bin/env bash
# Wrapper tự tìm thư mục project chứa bin/bot và install.sh
PROJECT_DIR=""
for d in "$HOME/geasf" "$HOME/.local/share/bot-afk"; do
    if [ -f "$d/bin/bot" ] && { [ -f "$d/install.sh" ] || [ -f "$d/install/install.sh" ]; }; then
        PROJECT_DIR="$d"; break
    fi
done
if [ -z "$PROJECT_DIR" ]; then
    WRAPPER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    for d in "$WRAPPER_DIR/.." "$WRAPPER_DIR/../.."; do
        if [ -f "$d/bin/bot" ] && { [ -f "$d/install.sh" ] || [ -f "$d/install/install.sh" ]; }; then
            PROJECT_DIR="$(cd "$d" && pwd)"; break
        fi
    done
fi
if [ -z "$PROJECT_DIR" ]; then
    d="$HOME"
    for i in 1 2 3 4 5; do
        d="$(cd "$d/.." 2>/dev/null && pwd)"
        if [ -f "$d/bin/bot" ] && { [ -f "$d/install.sh" ] || [ -f "$d/install/install.sh" ]; }; then
            PROJECT_DIR="$d"; break
        fi
    done
fi

if [ -z "$PROJECT_DIR" ]; then
    echo "Không tìm thấy thư mục project chứa bin/bot và install.sh." >&2
    echo "  Hãy cài đặt lại bằng: ./install/install.sh" >&2
    exit 1
fi

exec "$PROJECT_DIR/bin/bot" "$@"
WRAPPER_EOF
chmod +x "$HOME/.local/bin/bot"

# Thêm PATH
path_line='export PATH="$HOME/.local/bin:$PATH"'
touch "$HOME/.profile" "$HOME/.bashrc"
grep -Fqx "$path_line" "$HOME/.profile" || printf '\n%s\n' "$path_line" >> "$HOME/.profile"
grep -Fqx "$path_line" "$HOME/.bashrc" || printf '\n%s\n' "$path_line" >> "$HOME/.bashrc"

# Hoàn thành hỗ trợ tự hoàn chỉnh lệnh
completion_line='[ -f "$HOME/.local/share/bot-afk/completions/bot.bash" ] && source "$HOME/.local/share/bot-afk/completions/bot.bash"'
if [ -f "$SHARE_DIR/completions/bot.bash" ]; then
    grep -Fqx "$completion_line" "$HOME/.bashrc" || printf '%s\n' "$completion_line" >> "$HOME/.bashrc"
fi

# Đăng ký vào danh sách bot (bots.conf) — làm đầu tiên trước khi tạo file bot khác
awk -F'|' -v name="$BOT_NAME" '$1 != name' "$REG_FILE" > "$REG_FILE.tmp"
printf '%s|%s\n' "$BOT_NAME" "$TARGET_DIR/bots" >> "$REG_FILE.tmp"
mv "$REG_FILE.tmp" "$REG_FILE"

echo ""
echo "=== Cài đặt xong ==="
echo "Thư mục: $TARGET_DIR"
echo "Bot: $BOT_NAME ($BOT_ACCOUNT)"
echo "Server: $BOT_SERVER"
echo "Lệnh chạy: bot start $BOT_NAME"
echo "Lệnh dừng: bot stop $BOT_NAME"
echo "Lưu ý: Tự khởi động mặc định là TẮT. Dùng 'bot autostart on $BOT_NAME' nếu muốn bật."
