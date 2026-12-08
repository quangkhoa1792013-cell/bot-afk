function Get-BotTaskPrefix {
    return 'BotAFK-' + [Security.Principal.WindowsIdentity]::GetCurrent().User.Value + '-'
}

function Get-BotTaskName([string]$Name) {
    if ($Name -notmatch '^[A-Za-z0-9_]{1,16}$' -or $Name -match '^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])$') {
        throw 'Invalid bot name. Use 1 to 16 letters, digits, or underscores.'
    }
    return (Get-BotTaskPrefix) + $Name
}
