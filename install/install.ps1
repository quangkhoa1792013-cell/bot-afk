# Windows PowerShell 5.1+
param([switch]$Native)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'bot-tasks.ps1')

function Expand-PathWin($p) {
    if ($p -eq ".") { return (Get-Location).Path }
    if ($p -eq "~") { return $env:USERPROFILE }
    if ($p.StartsWith("~\")) { return Join-Path $env:USERPROFILE $p.Substring(2) }
    if ($p.StartsWith("~/")) { return Join-Path $env:USERPROFILE $p.Substring(2) }
    if ($p.StartsWith(".\")) { return Join-Path (Get-Location).Path $p.Substring(2) }
    if ($p.StartsWith("./")) { return Join-Path (Get-Location).Path $p.Substring(2) }
    if (-not [IO.Path]::IsPathRooted($p)) { return Join-Path (Get-Location).Path $p }
    return $p
}
function Ask($prompt, $def="") {
    if ($def) { $inp = Read-Host "$prompt [$def]" } else { $inp = Read-Host $prompt }
    if ([string]::IsNullOrWhiteSpace($inp)) { return $def } else { return $inp.Trim() }
}

Write-Host "=== Thiết lập bot cho Windows ==="
$repoDir = $PSScriptRoot
$botDef = "Player"; $srvDef = "localhost"
$botIn = Ask "Tên nhân vật của bạn là gì?" $botDef
if ([string]::IsNullOrWhiteSpace($botIn)) { $botName = $botDef } else { $botName = $botIn }
$taskName = Get-BotTaskName $botName
$srvIn = Ask "Địa chỉ server là gì?" $srvDef
if ([string]::IsNullOrWhiteSpace($srvIn)) { $botServer = $srvDef } else { $botServer = $srvIn }
if ($botServer -notmatch '^[A-Za-z0-9.\-:\[\]]+$') { throw 'Địa chỉ server không hợp lệ. Hãy kiểm tra và thử lại.' }

# Thư mục mặc định lưu bot của người dùng (he thong Windows)
$defaultBotDir = Join-Path $env:APPDATA "bot-mcc\bots"
$defaultTarget = Join-Path $defaultBotDir $botName
$targetRaw2 = Ask "Thư mục cài bot (bỏ trống = $defaultTarget)" ""
if ([string]::IsNullOrWhiteSpace($targetRaw2)) {
    $targetDir = $defaultTarget
} else {
    $targetDir = [IO.Path]::GetFullPath((Expand-PathWin $targetRaw2))
}
Write-Host "Bot sẽ được cài tại: $targetDir"

$scriptIn = Ask "Bạn có script đăng nhập sẵn không? Nhập đường dẫn hoặc để trống để tạo mới" ""
if (-not [string]::IsNullOrWhiteSpace($scriptIn) -and $scriptIn -ne "q") {
    $customPath = Expand-PathWin $scriptIn
    if (Test-Path -LiteralPath $customPath -PathType Leaf) {
        Write-Host "Sẽ dùng script: $customPath"
        $useCustom = $true; $customSrc = $customPath
    } else {
        Write-Host "[!] Không tìm thấy $customPath. Sẽ tạo file mới."
        $useCustom = $false
    }
} else { $useCustom = $false }

$needAlias = Ask "Bạn có muốn thêm lệnh 'bot' vào terminal không? (y/n)" "y"
$needTask = Ask "Bạn có muốn bot tự chạy khi đăng nhập Windows không? (y/n)" "n"

# --- BƯỚC: Hiển thị tóm tắt và xác nhận trước khi tạo ---
Write-Host ""
Write-Host "=== TÓM TẮT THÔNG TIN ĐÃ NHẬP ==="
Write-Host "Tên gọi nhớ:  $botName"
Write-Host "Tài khoản:    $botName"
Write-Host "Server:       $botServer"
Write-Host "Thư mục:      $targetDir"
Write-Host "Script login: $($(if ($useCustom) { $customSrc } else { "sẽ tạo mới" }))"
Write-Host "Lệnh 'bot':   $($(if ($needAlias -eq "y") { "cài" } else { "không cài" }))"
Write-Host "Tự khởi động: $($(if ($needTask -eq "y") { "bật" } else { "tắt" }))"
Write-Host ""
$confirm = Ask "Xác nhận tạo bot với thông tin trên? (y/n)" "n"
if ($confirm -ne "y" -and $confirm -ne "Y") {
    Write-Host "Đã hủy tạo bot."
    exit 0
}

# --- Kiểm tra trùng tên ---
$botBatExisting = Join-Path $targetDir "bots\$botName.bat"
$botPs1Existing = Join-Path $targetDir "bots\$botName.ps1"
$botIniExisting = Join-Path $targetDir "bots\$botName.ini"
if ((Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) -or
    (Test-Path -LiteralPath $botBatExisting) -or (Test-Path -LiteralPath $botPs1Existing) -or
    (Test-Path -LiteralPath $botIniExisting)) {
    Write-Host "[!] Bot '$botName' đã tồn tại tại $targetDir." -ForegroundColor Red
    exit 1
}

$sharedDir = Join-Path $env:LOCALAPPDATA 'BotAFK'
$sharedBinary = Join-Path $sharedDir 'MinecraftClient.exe'
$bundled = Join-Path $repoDir 'MinecraftClient.exe'
New-Item -ItemType Directory -Force -Path $sharedDir | Out-Null
if ((Test-Path -LiteralPath $bundled -PathType Leaf) -and (Test-Path -LiteralPath $sharedBinary -PathType Leaf)) {
    if ((Get-FileHash -LiteralPath $bundled).Hash -ne (Get-FileHash -LiteralPath $sharedBinary).Hash) {
        $stagedBinary = Join-Path $sharedDir ("MinecraftClient." + [guid]::NewGuid() + ".tmp")
        try {
            Copy-Item -LiteralPath $bundled -Destination $stagedBinary
            [IO.File]::Replace($stagedBinary, $sharedBinary, $null)
        } catch {
            throw "Không thể cập nhật MinecraftClient.exe. Hãy dừng các bot đang chạy rồi thử lại. $($_.Exception.Message)"
        } finally {
            if (Test-Path -LiteralPath $stagedBinary) { Remove-Item -LiteralPath $stagedBinary }
        }
    }
} elseif (Test-Path -LiteralPath $bundled -PathType Leaf) {
    Copy-Item -LiteralPath $bundled -Destination $sharedBinary
} elseif (-not (Test-Path -LiteralPath $sharedBinary -PathType Leaf)) {
    throw 'Thiếu MinecraftClient.exe. Hãy giải nén đầy đủ gói Windows x64.'
}

# --- 2) Tao cau truc ---
New-Item -ItemType Directory -Force -Path "$targetDir\bots","$targetDir\scripts","$targetDir\logs" | Out-Null
Set-Location -LiteralPath $targetDir

# Sao chep cau hinh mau cho tung bot
$botIni = "bots\$botName.ini"
$botScript = "scripts\login_$botName.txt"
Write-Host "Đang chuẩn bị cấu hình cho $botName..."
if (Test-Path $botIni) { throw "File $botIni đã tồn tại. Hãy chọn tên bot khác để giữ nguyên cấu hình cũ." }
$iniContent = $null
$templateCandidates = @(
    (Join-Path $targetDir 'config.ini'),
    (Join-Path $repoDir 'config.ini'),
    (Join-Path (Split-Path $repoDir -Parent) 'config.ini'),
    (Join-Path $targetDir 'MinecraftClient.ini'),
    (Join-Path $repoDir 'MinecraftClient.ini')
)
foreach ($template in $templateCandidates) {
    if (Test-Path -LiteralPath $template -PathType Leaf) {
        Copy-Item -LiteralPath $template -Destination $botIni -ErrorAction Stop
        break
    }
}
if (-not (Test-Path $botIni)) {
    $iniContent = @'
[Main.Advanced]
ExitOnFailure = true
CacheScript = true
BrandInfo = "vanilla"
MinecraftVersion = "1.21.11"
TerrainAndMovements = true
InventoryHandling = true
EntityHandling = true

[ChatBot.AutoRelog]
Enabled = false

[ChatBot.ScriptScheduler]
Enabled = true

[[ChatBot.ScriptScheduler.TaskList]]
Task_Name = "auto login __BOT__"
Trigger_On_Login = true
Trigger_On_Times = { Enable = false, Times = [] }
Trigger_On_Interval = { Enable = false, MinTime = 1.0, MaxTime = 10.0 }
Action = "script __SCRIPT__"
'@.Replace('__BOT__', $botName).Replace('__SCRIPT__', $botScript)
    $iniContent | Set-Content $botIni -Encoding ASCII
}
$configText = [IO.File]::ReadAllText((Join-Path $targetDir $botIni))
$configText = $configText -replace 'ExitOnFailure\s*=\s*false', 'ExitOnFailure = true'
$configText = $configText -replace 'TerrainAndMovements\s*=\s*false', 'TerrainAndMovements = true'
$configText = $configText -replace 'EnableSentry\s*=\s*true', 'EnableSentry = false'
# The task runner owns retries. Keep MCC from independently restarting.
$configText = [regex]::Replace($configText, '(?m)(^\[ChatBot\.AutoRelog\]\s*\r?\nEnabled\s*=\s*)true', '${1}false')
$configText = [regex]::Replace($configText, '(?ms)^\[ChatBot\.ScriptScheduler\].*?(?=^\[ChatBot\.(?!ScriptScheduler)|\z)', @'
[ChatBot.ScriptScheduler]
Enabled = true

[[ChatBot.ScriptScheduler.TaskList]]
Task_Name = "Login script"
Trigger_On_First_Login = false
Trigger_On_Login = true
Trigger_On_Times = { Enable = false, Times = [] }
Trigger_On_Interval = { Enable = false, MinTime = 1.0, MaxTime = 10.0 }
Action = "script __SCRIPT__"

'@.Replace('__SCRIPT__', $botScript.Replace('\', '/')))
[IO.File]::WriteAllText((Join-Path $targetDir $botIni), $configText, (New-Object System.Text.UTF8Encoding($false)))

# --- 2.1 Tao script login ---
if ($useCustom) {
    if (Test-Path $botScript) { throw "File $botScript đã tồn tại; script cũ sẽ được giữ nguyên." }
    Copy-Item -LiteralPath $customSrc -Destination $botScript
    Write-Host "Đã sao chép script vào $botScript."
} elseif (-not (Test-Path $botScript)) {
    Write-Host ""
    Write-Host "=== Script đăng nhập ==="
    $loginInput = Ask "Nhập lệnh đăng nhập server, hoặc để trống để tự sửa script sau" ""
    if ([string]::IsNullOrWhiteSpace($loginInput)) {
        $scriptText = @'
# Hay sua file nay - them lenh login cua ban
# Vi du:
# wait 140
# send /dn __BOT__
'@.Replace('__BOT__', $botName)
        [IO.File]::WriteAllText((Join-Path $targetDir $botScript), $scriptText, (New-Object System.Text.UTF8Encoding($false)))
        Write-Host "Đã tạo $botScript. Bạn có thể mở file này để thêm lệnh đăng nhập."
    } else {
        $scriptText = "send $loginInput"
        [IO.File]::WriteAllText((Join-Path $targetDir $botScript), $scriptText, (New-Object System.Text.UTF8Encoding($false)))
        Write-Host "Đã tạo script đăng nhập tại $botScript. Hãy giữ file này riêng tư."
    }
}

$botPs1 = Join-Path $targetDir "bots\$botName.ps1"
$psContent = @'
$ErrorActionPreference = 'Continue'
Set-Location -LiteralPath (Split-Path $PSScriptRoot -Parent)
$client = Join-Path $env:LOCALAPPDATA 'BotAFK\MinecraftClient.exe'
while ($true) {
    & $client 'bots\__BOT__.ini' '__BOT__' '-' '__SRV__' 'BasicIO' 2>&1 |
        ForEach-Object {
            $now = Get-Date
            $logFile = Join-Path 'logs' ('__BOT___' + $now.ToString('yyyy-MM-dd') + '.log')
            $line = '[{0:yyyy-MM-dd HH:mm:ss.fff}] {1}' -f $now, $_
            Add-Content -LiteralPath $logFile -Value $line -Encoding UTF8
        }
    Start-Sleep -Seconds 30
}
'@.Replace('__BOT__', $botName).Replace('__SRV__', $botServer)
[IO.File]::WriteAllText($botPs1, $psContent, (New-Object System.Text.UTF8Encoding($true)))

$action = New-ScheduledTaskAction -Execute "$PSHOME\powershell.exe" `
    -Argument ('-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $botPs1) -WorkingDirectory $targetDir
$user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
$task = @{
    TaskName = $taskName
    Action = $action
    Principal = $principal
    Settings = $settings
}
if ($needTask -eq 'y') { $task.Trigger = New-ScheduledTaskTrigger -AtLogOn -User $user }
Register-ScheduledTask @task | Out-Null

@"
@echo off
schtasks.exe /Run /TN "$taskName"
exit /b %ERRORLEVEL%
"@ | Set-Content -LiteralPath (Join-Path $targetDir "bots\$botName.bat") -Encoding ASCII

if ($needAlias -eq 'y') {
    $localBin = Join-Path $sharedDir 'bin'
    New-Item -ItemType Directory -Force -Path $localBin | Out-Null
    foreach ($name in @('bot.bat', 'bot.ps1', 'bot-tasks.ps1', 'install.ps1', 'config.ini')) {
        $source = Join-Path $repoDir $name
        $destination = Join-Path $localBin $name
        if ($source -ne $destination -and (Test-Path -LiteralPath $source -PathType Leaf)) {
            Copy-Item -LiteralPath $source -Destination $destination -Force
        }
    }
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (($userPath -split ';') -notcontains $localBin) {
        [Environment]::SetEnvironmentVariable('Path', (($userPath, $localBin | Where-Object { $_ }) -join ';'), 'User')
    }
}
Write-Host "Đã cài bot $botName tại $targetDir."
Write-Host "Mở bot.bat trong gói cài để quản lý, hoặc dùng lệnh bot trong terminal mới nếu đã thêm vào PATH."
