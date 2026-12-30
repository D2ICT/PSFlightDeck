# Starts and controls the tenant session process, core/Start-TenantSession.ps1.
# $Session is one synchronised table, shared by every page. It is kept in memory and never saved.

function New-TenantSession {
    # Access is Read or Change. Checked is $true once the tenant is known on this PC, or the tech said that it is the right one.
    # Report is the last finished report of this session. Preview is the last finished preview, with the changes that it lists.
    [hashtable]::Synchronized(@{ Access = 'Read'; Checked = $false; ChangeModule = ''; Report = $null; Preview = $null; Status = 'None'; Tenant = ''; TenantName = ''; TenantId = ''; Domains = @(); Account = ''; Warning = ''; Message = ''; Process = $null; Reader = $null; Run = $null; Pending = $null; ExchangeFolder = ''; LastActivity = Get-Date })
}

function Send-SessionCommand {
    param([hashtable]$Session, [hashtable]$Command)
    $Session.Process.StandardInput.WriteLine(($Command | ConvertTo-Json -Compress -Depth 5))
    $Session.Process.StandardInput.Flush()
}

function Start-TenantSession {
    # With no $Tenant, the session opens the tenant that the account belongs to.
    # With $ChangeModule, the session can make changes: for that module only, and only in the tenant of its last report.
    param([Parameter(Mandatory)][hashtable]$Session, [string]$Tenant, [Parameter(Mandatory)][string[]]$Scopes, [Parameter(Mandatory)][hashtable]$GraphModule, [string]$ChangeModule)
    [Threading.Monitor]::Enter($Session.SyncRoot)
    try {
        $pending = $Session.Pending
        $report = $null
        if ($ChangeModule) {
            $report = $Session.Report
            if (!$report -or $report.Module -ne $ChangeModule) { throw 'Run the report first.' }
            $Tenant = $report.Tenant
        }
        Close-TenantSession -Session $Session
        if ($report) {
            $Session.Access = 'Change'
            $Session.ChangeModule = $ChangeModule
            $Session.Report = $report
        }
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
        Send-SessionCommand -Session $Session -Command @{ action = 'connect'; tenant = $Tenant; tenantId = "$($report.TenantId)"; access = $Session.Access; scopes = $Scopes; graphModule = $GraphModule }
    }
    finally { [Threading.Monitor]::Exit($Session.SyncRoot) }
}

function Update-TenantSession {
    # Reads what the session process has reported. Runs every second, and before each page is shown.
    param([Parameter(Mandatory)][hashtable]$Session, [int]$IdleMinutes = 60, [int]$ChangeIdleMinutes = 15)
    [Threading.Monitor]::Enter($Session.SyncRoot)
    try {
        if (!$Session.Process) { return }
        $limit = $Session.Access -eq 'Change' ? $ChangeIdleMinutes : $IdleMinutes
        while ($Session.Reader -and $Session.Reader.IsCompleted) {
            $line = $Session.Reader.IsCompletedSuccessfully ? $Session.Reader.Result : $null
            if ($null -eq $line) { $Session.Reader = $null; break }
            $Session.Reader = $Session.Process.StandardOutput.ReadLineAsync()
            # Anything else on standard output comes from a module and is not a message.
            if (!$line.StartsWith('FlightDeck:')) { continue }
            $message = $line.Substring(11) | ConvertFrom-Json -DateKind String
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
                    # A tenant with a saved run was used on this PC before. A session that can make changes always asks.
                    $Session.Checked = $Session.Access -eq 'Read' -and [bool](Get-FlightDeckRun | Where-Object Tenant -In $Session.Domains | Select-Object -First 1)
                    $Session.LastActivity = Get-Date
                }
                'failed' {
                    $Session.Message = "$($Session.Tenant ? "Sign-in to $($Session.Tenant)" : 'Sign-in') failed. $($message.message)"
                    $Session.Pending = $null
                    $Session.Status = 'Failed'
                }
                'exchange' { if ($message.warning) { $Session.Warning = "$($Session.Warning) $($message.warning)".Trim() } }
                'runDone' {
                    Complete-SessionRun -Session $Session -Result $message.result -Change @($message.changes)
                    # The Exchange Online sign-in was for another tenant or account, so this session must not be used again.
                    if ($message.closeReason) { $Session.CloseReason = $message.closeReason }
                }
            }
        }
        if (!$Session.Reader -or $Session.Process.HasExited) {
            $message = $Session.Message ? $Session.Message : "The $($Session.Tenant ? "session for $($Session.Tenant)" : 'sign-in') ended unexpectedly. Sign in again to continue."
            # After a sign-in that failed, the tech can try again without a new report.
            Close-TenantSession -Session $Session -KeepReport:($Session.Access -eq 'Change' -and $Session.Status -ne 'Connected')
            $Session.Message = $message
        }
        elseif ($Session.Status -eq 'Connected' -and $Session.CloseReason) {
            # The changes are finished, so nothing needs this sign-in any more.
            $message = $Session.CloseReason
            Close-TenantSession -Session $Session
            $Session.Message = $message
        }
        elseif ($Session.Status -eq 'Connected' -and !$Session.Run -and (Get-Date) -gt $Session.LastActivity.AddMinutes($limit)) {
            $message = "The session for $($Session.Tenant) was closed after $limit minutes idle."
            Close-TenantSession -Session $Session
            $Session.Message = $message
        }
    }
    finally { [Threading.Monitor]::Exit($Session.SyncRoot) }
}

function Complete-SessionRun {
    # Remembers what the next step needs: a report before a sign-in to make changes, and a preview before Apply changes.
    param([Parameter(Mandatory)][hashtable]$Session, [string]$Result, [AllowEmptyCollection()][object[]]$Change)
    $run = $Session.Run
    $Session.Run = $null
    $Session.LastActivity = Get-Date
    if ($run.Mode -eq 'Applied') {
        $Session.CloseReason = $Result -eq 'Fail' ? 'The run stopped, so the admin sign-in was closed.' : 'The changes are finished, so the admin sign-in was closed.'
        return
    }
    if ($Result -eq 'Fail') { return }
    $finished = @{ Id = $run.Id; Module = $run.Module; Options = $run.Options; Tenant = $Session.Tenant; TenantId = $Session.TenantId }
    if ($run.Mode -eq 'Preview') { $Session.Preview = $finished + @{ Files = $run.Files; Changes = @($Change | Where-Object { $_ }) } }
    else { $Session.Report = $finished }
}

function Confirm-SessionTenant {
    # The tech said that this is the right tenant.
    param([Parameter(Mandatory)][hashtable]$Session)
    if ($Session.Status -eq 'Connected') { $Session.Checked = $true }
}

function Get-ChangeProblem {
    # Why a module cannot make changes, or nothing when it can.
    param([Parameter(Mandatory)]$Module, [Parameter(Mandatory)]$HashStatus)
    if ($Module.Mode -ne 'Update') { return 'This module only reports. It cannot make changes.' }
    if ($Module.Draft) { return 'This module is a draft, so Flight Deck does not make changes with it. Finish the module first.' }
    if ($HashStatus.Status -eq 'Changed') { return 'This script differs from the version published on GitHub, so Flight Deck does not make changes with it. Install the published version on the Updates page, or ask who changed it.' }
    # An older module does not follow the approved list.
    if (!($Module.MinimumCore -as [version]) -or [version]$Module.MinimumCore -lt [version]'0.4.0') { return 'This module was made for an older Flight Deck and does not follow the approved list of changes. Its author must update it for core 0.4.0.' }
}

function Test-ExchangeModule {
    # True when the module uses Exchange Online.
    param([Parameter(Mandatory)]$Module)
    [bool]@(@($Module.ExchangeReadCommands) + @($Module.ExchangeUpdateCommands) | Where-Object { $_ })
}

function Get-ExchangeProblem {
    # Why the connected account cannot use a module that needs Exchange Online, or nothing when it can.
    param([Parameter(Mandatory)][hashtable]$Session, [Parameter(Mandatory)]$Module)
    if (!(Test-ExchangeModule $Module)) { return }
    # A partner or guest account belongs to another tenant, so its domain is not one of this tenant. Nobody has tested that with Exchange Online yet.
    $domain = "$($Session.Account)".Split('@')[-1]
    if ($Session.Account -like '*#EXT#*' -or $domain -notin $Session.Domains) { return 'This module uses Exchange Online, and Flight Deck cannot do that with a partner or guest account yet. Sign in with an account that belongs to this tenant.' }
}

function Get-ExchangeCommand {
    # The commands to load at the sign-in to Exchange Online. A read-only session loads what every module needs to read, so that
    # the tech signs in once. A session that can make changes loads only the commands of its own module.
    param([Parameter(Mandatory)][hashtable]$Session, [Parameter(Mandatory)]$Module)
    $commands = @((Get-FlightDeckConfig).ExchangeReadCommands) + @($Module.ExchangeReadCommands)
    $commands += $Session.Access -eq 'Change' ? @($Module.ExchangeUpdateCommands) : @(Get-FlightDeckModule | Where-Object { !$_.Problem -and !$_.Draft } | ForEach-Object ExchangeReadCommands)
    @($commands | Where-Object { $_ } | Sort-Object -Unique)
}

function Get-FileSnapshot {
    # The module's files as one text, to see if a file changed between the preview and Apply changes.
    param([Parameter(Mandatory)]$Module)
    @((Get-FolderHash -Path $Module.Path).GetEnumerator() | Sort-Object Key | ForEach-Object { "$($_.Key) $($_.Value)" }) -join "`n"
}

function Close-TenantSession {
    # Signs out and ends the process. If it does not end by itself, it is stopped, which removes the tokens too.
    param([Parameter(Mandatory)][hashtable]$Session, [switch]$KeepReport)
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
        # After a forced stop, the temporary module of the Exchange Online sign-in is still there. The folder belongs to this session only.
        if ($Session.ExchangeFolder -and (Test-Path -LiteralPath $Session.ExchangeFolder)) {
            try { Remove-Item -LiteralPath $Session.ExchangeFolder -Recurse -Force -ErrorAction Stop } catch { Write-Warning "Could not delete the temporary folder $($Session.ExchangeFolder). It holds Microsoft's Exchange commands, and no sign-in. You can delete it." }
        }
        if ($Session.Run) {
            $record = Read-SharedFile (Join-Path $Session.Run.Path 'run.json') | ConvertFrom-Json
            if (!$record.result) {
                Write-FlightDeckLog -LogPath (Join-Path $Session.Run.Path 'log.txt') -Level Error -Message 'The session ended before the script finished.'
                Complete-FlightDeckRun -RunPath $Session.Run.Path -RunResult Fail
            }
        }
        foreach ($name in 'Tenant', 'TenantName', 'TenantId', 'Account', 'Warning', 'Message', 'ChangeModule', 'CloseReason', 'ExchangeFolder') { $Session[$name] = '' }
        $Session.Domains = @()
        $Session.Access = 'Read'
        $Session.Checked = $false
        if (!$KeepReport) { $Session.Report = $null }
        foreach ($name in 'Process', 'Reader', 'Run', 'Pending', 'Preview') { $Session[$name] = $null }
        $Session.Status = 'None'
    }
    finally { [Threading.Monitor]::Exit($Session.SyncRoot) }
}

function Start-SessionRun {
    # Creates the run folder, writes the opening log lines, and asks the session to run the module.
    # In a session that can make changes, a run is a preview. With -Apply, it makes the changes of the last preview, and
    # $Approval must be the tenant's domain, typed by the tech.
    param([Parameter(Mandatory)][hashtable]$Session, [Parameter(Mandatory)]$Module, [Parameter(Mandatory)]$HashStatus, [hashtable]$Options = @{}, [switch]$RiskAccepted, [switch]$Apply, [string]$Approval)
    [Threading.Monitor]::Enter($Session.SyncRoot)
    try {
        if ($Session.Status -ne 'Connected') { throw 'No tenant is connected.' }
        if ($Session.Run -or $Session.CloseReason) { throw 'A script is already running in this session.' }
        if (!$Session.Checked) { throw 'Confirm that this is the right tenant first.' }
        $mode = 'ReportOnly'
        $approved = @()
        if ($Session.Access -eq 'Change') {
            if ($Module.Name -ne $Session.ChangeModule) { throw "This sign-in is for $($Session.ChangeModule) only." }
            $problem = Get-ChangeProblem -Module $Module -HashStatus $HashStatus
            if ($problem) { throw $problem }
            $mode = 'Preview'
            $files = Get-FileSnapshot -Module $Module
        }
        if ($Apply) {
            $preview = $Session.Preview
            if ($mode -ne 'Preview' -or !$preview.Changes) { throw 'There is no preview with changes to apply.' }
            if ($Approval.Trim() -ne $Session.Tenant) { throw 'The typed domain does not match the tenant.' }
            if ($preview.Files -cne $files) { throw 'The files of this module changed after the preview. Run the preview again.' }
            $mode = 'Applied'
            $approved = $preview.Changes
            $Options = $preview.Options
        }
        $problem = Get-ExchangeProblem -Session $Session -Module $Module
        if ($problem) { throw $problem }
        if ($HashStatus.Status -eq 'Changed' -and !$RiskAccepted) { throw 'This script has been changed, and the risk was not accepted.' }

        # The page checks this too, to show the message next to the option. This is the check that counts.
        $values = @{}
        foreach ($parameter in $Module.Parameters) {
            $values[$parameter.Name] = $Options[$parameter.Name] ?? $parameter.Default
            $problem = Test-OptionValue -Option $parameter -Value "$($values[$parameter.Name])"
            if ($problem) { throw "$($parameter.Label): $problem" }
        }

        $run = New-FlightDeckRun -Module $Module -Tenant $Session.Tenant -HashVerified ($HashStatus.Status -eq 'Verified') -Mode $mode
        $LogPath = Join-Path $run.Path 'log.txt'
        $parameters = @{ Tenant = $Session.Tenant; LogPath = $LogPath; ReportPath = (Join-Path $run.Path 'report.html') }
        foreach ($name in $values.Keys) { $parameters[$name] = $values[$name] }

        $check = @{ Verified = 'Verified'; Changed = 'Changed, risk accepted'; Unlisted = 'Not listed'; Unavailable = 'Not checked. No published list was available' }[$HashStatus.Status]
        $first = @("$($Module.Name) $($Module.Version)", "Checked files: $check")
        if ($HashStatus.Files) { $first += "Files that differ: $($HashStatus.Files -join ', ')" }
        $first += "Connected to $($Session.Tenant) as $($Session.Account)"
        foreach ($parameter in $Module.Parameters) { $first += "$($parameter.Label): $($parameters[$parameter.Name])" }
        $first += switch ($mode) {
            'ReportOnly' { 'Running report-only with -WhatIf. Nothing will be changed' }
            'Preview' { 'Preview with -WhatIf. Nothing will be changed' }
            'Applied' { "Changes approved by $($Session.Account) for $($Session.Tenant): $($approved.Count), from the preview $($Session.Preview.Id)"; 'Applying the approved changes only' }
        }
        $first | ForEach-Object { Write-FlightDeckLog -LogPath $LogPath -Message $_ }
        if ($Session.Warning) { Write-FlightDeckLog -LogPath $LogPath -Level Warning -Message $Session.Warning }

        $Session.Run = @{ Id = $run.Id; Path = $run.Path; Mode = $mode; Module = $Module.Name; Options = $Options; Files = $files }
        # A preview is used once. After it, and after any new run, the tech must see a new list.
        $Session.Preview = $null
        $Session.LastActivity = Get-Date
        $exchange = $null
        if (Test-ExchangeModule $Module) {
            if (!$Session.ExchangeFolder) { $Session.ExchangeFolder = Join-Path ([IO.Path]::GetTempPath()) "FlightDeck-$([guid]::NewGuid().ToString('n'))" }
            # Needed is what this run must have. A report needs only the commands that read, also in a module that makes changes.
            $needed = @($Module.ExchangeReadCommands) + @($Session.Access -eq 'Change' ? $Module.ExchangeUpdateCommands : @()) | Where-Object { $_ }
            $exchange = @{ module = (Get-FlightDeckConfig).ExchangeModule; commands = @(Get-ExchangeCommand -Session $Session -Module $Module); needed = @($needed); folder = $Session.ExchangeFolder }
        }
        Send-SessionCommand -Session $Session -Command @{ action = 'run'; exchange = $exchange; script = $Module.Script; runPath = $run.Path; parameters = $parameters; requiredModules = $Module.RequiredModules; mode = $mode; approved = $approved }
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
