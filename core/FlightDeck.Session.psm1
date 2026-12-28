# Starts and controls the tenant session process, core/Start-TenantSession.ps1.
# $Session is one synchronised table, shared by every page. It is kept in memory and never saved.

function New-TenantSession {
    [hashtable]::Synchronized(@{ Status = 'None'; Tenant = ''; TenantName = ''; TenantId = ''; Domains = @(); Account = ''; Warning = ''; Message = ''; Process = $null; Reader = $null; Run = $null; Pending = $null; LastActivity = Get-Date })
}

function Send-SessionCommand {
    param([hashtable]$Session, [hashtable]$Command)
    $Session.Process.StandardInput.WriteLine(($Command | ConvertTo-Json -Compress -Depth 5))
    $Session.Process.StandardInput.Flush()
}

function Start-TenantSession {
    # With no $Tenant, the session opens the tenant that the account belongs to.
    param([Parameter(Mandatory)][hashtable]$Session, [string]$Tenant, [Parameter(Mandatory)][string[]]$Scopes, [Parameter(Mandatory)][hashtable]$GraphModule)
    [Threading.Monitor]::Enter($Session.SyncRoot)
    try {
        $pending = $Session.Pending
        Close-TenantSession -Session $Session
        $start = [Diagnostics.ProcessStartInfo]::new([Environment]::ProcessPath)
        '-NoLogo', '-NoProfile', '-File', (Join-Path $PSScriptRoot 'Start-TenantSession.ps1') | ForEach-Object { $start.ArgumentList.Add($_) }
        # The process shares this PowerShell window, because the Microsoft sign-in window needs one to open from.
        $start.UseShellExecute = $false
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        # Without this, Windows uses an older encoding and names such as Zoë are damaged.
        $start.StandardInputEncoding = $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
        $Session.Process = [Diagnostics.Process]::Start($start)
        $Session.Reader = $Session.Process.StandardOutput.ReadLineAsync()
        $Session.Status = 'SigningIn'
        $Session.Tenant = $Tenant
        $Session.Pending = $pending
        $Session.LastActivity = Get-Date
        Send-SessionCommand -Session $Session -Command @{ action = 'connect'; tenant = $Tenant; scopes = $Scopes; graphModule = $GraphModule }
    }
    finally { [Threading.Monitor]::Exit($Session.SyncRoot) }
}

function Update-TenantSession {
    # Reads what the session process has reported. Runs every second, and before each page is shown.
    param([Parameter(Mandatory)][hashtable]$Session, [int]$IdleMinutes = 60)
    [Threading.Monitor]::Enter($Session.SyncRoot)
    try {
        if (!$Session.Process) { return }
        while ($Session.Reader -and $Session.Reader.IsCompleted) {
            $line = $Session.Reader.IsCompletedSuccessfully ? $Session.Reader.Result : $null
            if ($null -eq $line) { $Session.Reader = $null; break }
            $Session.Reader = $Session.Process.StandardOutput.ReadLineAsync()
            # Anything else on standard output comes from a module and is not a message.
            if (!$line.StartsWith('FlightDeck:')) { continue }
            $message = $line.Substring(11) | ConvertFrom-Json
            switch ($message.type) {
                'connected' {
                    $Session.Status = 'Connected'
                    $Session.Account = $message.account
                    # The tenant's own details replace whatever was typed, so one tenant always has one name.
                    $Session.Tenant = $message.tenant
                    $Session.TenantName = $message.tenantName
                    $Session.TenantId = $message.tenantId
                    $Session.Domains = @($message.domains)
                    $Session.Warning = $message.warning
                    if ($message.missing) { $Session.Warning = "$($message.warning) These permissions were not granted: $($message.missing -join ', ').".Trim() }
                    $Session.LastActivity = Get-Date
                }
                'failed' {
                    $Session.Message = "$($Session.Tenant ? "Sign-in to $($Session.Tenant)" : 'Sign-in') failed. $($message.message)"
                    $Session.Pending = $null
                    $Session.Status = 'Failed'
                }
                'runDone' { $Session.Run = $null; $Session.LastActivity = Get-Date }
            }
        }
        if (!$Session.Reader -or $Session.Process.HasExited) {
            $message = $Session.Message ? $Session.Message : "The $($Session.Tenant ? "session for $($Session.Tenant)" : 'sign-in') ended unexpectedly. Sign in again to continue."
            Close-TenantSession -Session $Session
            $Session.Message = $message
        }
        elseif ($Session.Status -eq 'Connected' -and !$Session.Run -and (Get-Date) -gt $Session.LastActivity.AddMinutes($IdleMinutes)) {
            $message = "The session for $($Session.Tenant) was closed after $IdleMinutes minutes idle."
            Close-TenantSession -Session $Session
            $Session.Message = $message
        }
    }
    finally { [Threading.Monitor]::Exit($Session.SyncRoot) }
}

function Close-TenantSession {
    # Signs out and ends the process. If it does not end by itself, it is stopped, which removes the tokens too.
    param([Parameter(Mandatory)][hashtable]$Session)
    [Threading.Monitor]::Enter($Session.SyncRoot)
    try {
        $process = $Session.Process
        if ($process) {
            try {
                if (!$process.HasExited) {
                    if ($Session.Status -eq 'Connected') {
                        Send-SessionCommand -Session $Session -Command @{ action = 'close' }
                        [void]$process.WaitForExit(12000)
                    }
                    if (!$process.HasExited) { $process.Kill($true); [void]$process.WaitForExit(5000) }
                }
            }
            catch [InvalidOperationException], [IO.IOException] { Write-Verbose 'The session process had already ended.' }
            $process.Dispose()
        }
        if ($Session.Run) {
            $record = Read-SharedFile (Join-Path $Session.Run.Path 'run.json') | ConvertFrom-Json
            if (!$record.result) {
                Write-FlightDeckLog -LogPath (Join-Path $Session.Run.Path 'log.txt') -Level Error -Message 'The session ended before the script finished.'
                Complete-FlightDeckRun -RunPath $Session.Run.Path -RunResult Fail
            }
        }
        foreach ($name in 'Tenant', 'TenantName', 'TenantId', 'Account', 'Warning', 'Message') { $Session[$name] = '' }
        $Session.Domains = @()
        foreach ($name in 'Process', 'Reader', 'Run', 'Pending') { $Session[$name] = $null }
        $Session.Status = 'None'
    }
    finally { [Threading.Monitor]::Exit($Session.SyncRoot) }
}

function Start-SessionRun {
    # Creates the run folder, writes the opening log lines, and asks the session to run the module.
    param([Parameter(Mandatory)][hashtable]$Session, [Parameter(Mandatory)]$Module, [Parameter(Mandatory)]$HashStatus, [hashtable]$Options = @{}, [switch]$RiskAccepted)
    [Threading.Monitor]::Enter($Session.SyncRoot)
    try {
        if ($Session.Status -ne 'Connected') { throw 'No tenant is connected.' }
        if ($Session.Run) { throw 'A script is already running in this session.' }
        if ($HashStatus.Status -eq 'Changed' -and !$RiskAccepted) { throw 'This script has been changed, and the risk was not accepted.' }

        $run = New-FlightDeckRun -Module $Module -Tenant $Session.Tenant -HashVerified ($HashStatus.Status -eq 'Verified')
        $LogPath = Join-Path $run.Path 'log.txt'
        $parameters = @{ Tenant = $Session.Tenant; LogPath = $LogPath; ReportPath = (Join-Path $run.Path 'report.html') }
        foreach ($parameter in $Module.Parameters) { $parameters[$parameter.Name] = $Options[$parameter.Name] ?? $parameter.Default }

        $check = @{ Verified = 'Verified'; Changed = 'Changed, risk accepted'; Unlisted = 'Not listed'; Unavailable = 'Not checked. No published list was available' }[$HashStatus.Status]
        $first = @("$($Module.Name) $($Module.Version)", "Checked files: $check")
        if ($HashStatus.Files) { $first += "Files that differ: $($HashStatus.Files -join ', ')" }
        $first += "Connected to $($Session.Tenant) as $($Session.Account)"
        foreach ($parameter in $Module.Parameters) { $first += "$($parameter.Label): $($parameters[$parameter.Name])" }
        $first += 'Running report-only with -WhatIf. Nothing will be changed'
        $first | ForEach-Object { Write-FlightDeckLog -LogPath $LogPath -Message $_ }
        if ($Session.Warning) { Write-FlightDeckLog -LogPath $LogPath -Level Warning -Message $Session.Warning }

        $Session.Run = @{ Id = $run.Id; Path = $run.Path }
        $Session.LastActivity = Get-Date
        Send-SessionCommand -Session $Session -Command @{ action = 'run'; script = $Module.Script; runPath = $run.Path; parameters = $parameters; requiredModules = $Module.RequiredModules }
        $run
    }
    finally { [Threading.Monitor]::Exit($Session.SyncRoot) }
}

function Stop-SessionRun {
    param([Parameter(Mandatory)][hashtable]$Session, [Parameter(Mandatory)][string]$Id)
    [Threading.Monitor]::Enter($Session.SyncRoot)
    try { if ($Session.Run -and $Session.Run.Id -eq $Id) { Send-SessionCommand -Session $Session -Command @{ action = 'stop' } } }
    finally { [Threading.Monitor]::Exit($Session.SyncRoot) }
}

Export-ModuleMember -Function *
