$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$testDir = Join-Path $env:RUNNER_TEMP 'bot installer test'
New-Item -ItemType Directory -Force -Path $testDir | Out-Null
Copy-Item (Join-Path $root 'out/MinecraftClient.exe') (Join-Path $testDir 'MinecraftClient.exe')
Copy-Item (Join-Path $root 'config.ini') (Join-Path $testDir 'config.ini')
Add-Content (Join-Path $testDir 'config.ini') '# installer-template-marker'
$installer = Join-Path $root 'install/install.ps1'
Copy-Item (Join-Path $root 'out/MinecraftClient.exe') (Join-Path $root 'install/MinecraftClient.exe')
$env:LOCALAPPDATA = Join-Path $testDir 'local application data'
foreach ($script in Get-ChildItem (Join-Path $root 'install') -Filter '*.ps1') {
    $tokens = $null
    $errors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($script.FullName, [ref]$tokens, [ref]$errors) | Out-Null
    if ($errors.Count) { throw ($errors | Out-String) }
}
$info = New-Object System.Diagnostics.ProcessStartInfo
$info.FileName = 'powershell.exe'
$info.Arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "' + $installer + '" -Native'
$info.UseShellExecute = $false
$info.RedirectStandardInput = $true
$info.RedirectStandardOutput = $true
$info.RedirectStandardError = $true
$info.CreateNoWindow = $true
$process = New-Object System.Diagnostics.Process
$process.StartInfo = $info
if (-not $process.Start()) { throw 'Cannot start installer test' }
$stdout = $process.StandardOutput.ReadToEndAsync()
$stderr = $process.StandardError.ReadToEndAsync()
@('DemoBot', 'localhost', $testDir, '', 'n', 'n', 'y', '') | ForEach-Object { $process.StandardInput.WriteLine($_) }
$process.StandardInput.Close()
if (-not $process.WaitForExit(60000)) { $process.Kill(); throw 'Installer test timed out' }
if ($process.ExitCode -ne 0) { throw ("Installer failed: " + $stdout.Result + $stderr.Result) }
$ini = Join-Path $testDir 'bots/DemoBot.ini'
$runner = Join-Path $testDir 'bots/DemoBot.ps1'
$loginScript = Join-Path $testDir 'scripts/login_DemoBot.txt'
foreach ($file in @($ini, $runner, $loginScript)) {
    if (-not (Test-Path $file)) { throw "Installer did not create $file" }
}
$runnerBytes = [IO.File]::ReadAllBytes($runner)
if ($runnerBytes.Length -lt 3 -or $runnerBytes[0] -ne 0xEF -or $runnerBytes[1] -ne 0xBB -or $runnerBytes[2] -ne 0xBF) {
    throw 'Runner must use UTF-8 BOM for Windows PowerShell 5.1'
}
$text = [IO.File]::ReadAllText($ini)
if ($text -notmatch 'installer-template-marker') { throw 'Installer did not copy config.ini from the selected directory' }
if ($text -notmatch '(?ms)\[ChatBot\.ScriptScheduler\]\s*Enabled\s*=\s*true') { throw 'Script scheduler was not enabled' }
if ($text -notmatch 'Action\s*=\s*"script scripts/login_DemoBot\.txt"') { throw 'Login script path is incorrect' }
if ($text -notmatch '(?ms)\[ChatBot\.AutoRelog\]\s*Enabled\s*=\s*false') { throw 'Runner must own reconnects' }
if ($text -notmatch 'EnableSentry\s*=\s*false') { throw 'Privacy default was not applied' }
Write-Host 'Windows installer smoke test passed'
. (Join-Path $root 'install/bot-tasks.ps1')
$taskName = Get-BotTaskName 'DemoBot'
try {
    $task = Get-ScheduledTask -TaskPath '\' -TaskName $taskName
    if ($task.Triggers -or $task.Actions[0].WorkingDirectory -ne $testDir) { throw 'Incorrect default task settings' }
    $manager = Join-Path $root 'install/bot.ps1'
    & $manager autostart on DemoBot
    if (-not (Get-ScheduledTask -TaskName $taskName).Triggers) { throw 'Autostart did not turn on' }
    & $manager autostart off DemoBot
    if ((Get-ScheduledTask -TaskName $taskName).Triggers | Where-Object { $_.Enabled }) { throw 'Autostart did not turn off' }
} finally {
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
}
