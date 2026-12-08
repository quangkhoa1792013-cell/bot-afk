param(
    [Parameter(Position=0)][string]$Command = 'list',
    [Parameter(Position=1)][string]$Name,
    [Parameter(Position=2)][string]$Option
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'bot-tasks.ps1')

if ($Command -eq 'add') {
    & (Join-Path $PSScriptRoot 'install.ps1') -Native
    exit $LASTEXITCODE
}
if ($Command -in @('help', '-h', '--help')) {
    Write-Host 'bot list | add | start NAME | stop NAME | restart NAME | status [NAME] | logs NAME | autostart on|off NAME | remove NAME'
    return
}

$prefix = Get-BotTaskPrefix
$autostart = @{Name='Autostart'; Expression={ [bool]($_.Triggers | Where-Object { $_.Enabled }) }}
if ($Command -in @('list', 'ls') -or ($Command -eq 'status' -and -not $Name)) {
    Get-ScheduledTask -TaskPath '\' -TaskName "$prefix*" -ErrorAction SilentlyContinue |
        Select-Object @{Name='Bot'; Expression={$_.TaskName.Substring($prefix.Length)}},
            State, $autostart |
        Format-Table -AutoSize
    return
}

if ($Command -eq 'autostart') {
    $mode = $Name
    $Name = $Option
    if ($mode -notin @('on', 'off')) { throw 'Use bot autostart on|off NAME.' }
}
$taskName = Get-BotTaskName $Name
$task = Get-ScheduledTask -TaskPath '\' -TaskName $taskName
switch ($Command) {
    'start' { Start-ScheduledTask -InputObject $task }
    'stop' { Stop-ScheduledTask -InputObject $task }
    'remove' {
        if ($task.State -eq 'Running') { throw "Stop $Name first." }
        Unregister-ScheduledTask -InputObject $task -Confirm
    }
    'restart' {
        if ($task.State -eq 'Running') {
            Stop-ScheduledTask -InputObject $task
            $deadline = (Get-Date).AddSeconds(10)
            while ((Get-ScheduledTask -TaskPath '\' -TaskName $taskName).State -eq 'Running') {
                if ((Get-Date) -ge $deadline) { throw "Timed out stopping $Name." }
                Start-Sleep -Milliseconds 200
            }
        }
        Start-ScheduledTask -TaskPath '\' -TaskName $taskName
    }
    'status' {
        $task | Select-Object State, $autostart,
            @{Name='Folder'; Expression={$_.Actions[0].WorkingDirectory}} | Format-List
    }
    'logs' {
        $logDir = Join-Path $task.Actions[0].WorkingDirectory 'logs'
        $log = Get-ChildItem -LiteralPath $logDir -Filter "${Name}_*.log" -File |
            Sort-Object Name -Descending | Select-Object -First 1
        if (-not $log) { throw "No log yet for $Name." }
        Get-Content -LiteralPath $log.FullName -Tail 80
    }
    'autostart' {
        switch ($mode) {
            'on' {
                $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
                Set-ScheduledTask -InputObject $task -Trigger (New-ScheduledTaskTrigger -AtLogOn -User $user) | Out-Null
            }
            'off' {
                if ($task.Triggers) {
                    foreach ($trigger in $task.Triggers) { $trigger.Enabled = $false }
                    Set-ScheduledTask -InputObject $task -Trigger $task.Triggers | Out-Null
                }
            }
        }
    }
    default { throw 'Unknown command. Use bot help.' }
}
