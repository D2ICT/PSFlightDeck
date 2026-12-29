#Requires -Version 7.6
<#
.SYNOPSIS
  Holds one tenant session: signs in, runs modules, and signs out. Flight Deck starts it. Do not run it yourself.
.DESCRIPTION
  This is a separate PowerShell process, so the sign-in tokens exist only in its memory and go when it ends.
  Flight Deck sends one JSON command per line on standard input: connect, run, stop or close.
  This script answers with lines that start with "FlightDeck:". If Flight Deck itself ends, the input closes and this
  script signs out and stops.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'FlightDeck.psm1')

# Sign-in and modules run in their own runspace. That leaves this script free to listen for Stop run and Close session.
$setup = [initialsessionstate]::CreateDefault()
[void]$setup.ImportPSModule((Join-Path $PSScriptRoot 'FlightDeck.psm1'))
$runspace = [runspacefactory]::CreateRunspace($setup)
$runspace.ThreadOptions = 'ReuseThread'
if ($IsWindows) { $runspace.ApartmentState = 'STA' }
$runspace.Open()

$writer = [IO.StreamWriter]::new([Console]::OpenStandardOutput(), [Text.UTF8Encoding]::new($false))
$writer.AutoFlush = $true

function Send-Message {
    param([hashtable]$Message)
    $writer.WriteLine("FlightDeck:$($Message | ConvertTo-Json -Compress -Depth 4)")
}

function Start-Work {
    param([string]$Name, [scriptblock]$Script, [hashtable]$Parameters, [string]$RunPath, [string]$Mode)
    $shell = [powershell]::Create()
    $shell.Runspace = $runspace
    [void]$shell.AddScript($Script.ToString()).AddParameters($Parameters)
    @{ Name = $Name; Shell = $shell; Handle = $shell.BeginInvoke(); RunPath = $RunPath; Mode = $Mode; StopTime = $null }
}

$connect = {
    param([string]$Tenant, [string]$TenantId, [string]$Access, [string[]]$Scopes, [hashtable]$GraphModule)
    $ErrorActionPreference = 'Stop'
    $install = "Install-PSResource -Name $($GraphModule.Name) -Version $($GraphModule.Version)"
    if (!(Get-Module -ListAvailable $GraphModule.Name | Where-Object Version -GE $GraphModule.Version)) { throw "$($GraphModule.Name) is not installed. In PowerShell, run: $install" }
    Import-Module $GraphModule.Name -MinimumVersion $GraphModule.Version
    # Process scope keeps the tokens in memory only.
    # With no tenant given, Microsoft opens the one that the account belongs to.
    $target = $Tenant ? @{ TenantId = $Tenant } : @{}
    Connect-MgGraph @target -Scopes $Scopes -ContextScope Process -NoWelcome | Out-Null

    $organisation = @(Get-FlightDeckGraphData -Uri 'v1.0/organization?$select=id,displayName,verifiedDomains')[0]
    $domains = @($organisation.verifiedDomains | Where-Object { $_.name })
    if (!$domains) { throw 'This account does not belong to a Microsoft 365 tenant. Use a work account.' }
    if ($Tenant -and $Tenant -notin $domains.name) { throw "The sign-in was for a different tenant, not $Tenant." }
    # A sign-in to make changes is locked to the tenant of the report, by its ID as well.
    if ($TenantId -and $TenantId -ne $organisation.id) { throw "The sign-in was for a different tenant, not $Tenant." }
    Set-TenantBrand -Name "$($organisation.displayName)" -Logo "$(Get-TenantLogo -TenantId $organisation.id)"
    $context = Get-MgContext
    $missing = @($Scopes | Where-Object { $_ -notin $context.Scopes })

    # Permissions alone do not show what a session can do, because the account's role limits them. So check the roles.
    $readOnlyRoles = @{
        'f2ef992c-3afb-46b9-b7cf-a126ee74c451' = 'Global Reader'
        '5d6b6bb7-de71-4623-b4af-96380a352509' = 'Security Reader'
        '88d8e3e3-8f55-4a1e-953a-9b9898b8876b' = 'Directory Readers'
        '4a5d8f65-41da-4de4-8968-e035b65339cf' = 'Reports Reader'
    }
    $warning = ''
    # A session that makes changes needs an account that can, so there is nothing to warn about.
    if ($Access -ne 'Change') {
        try {
            $roles = @(Get-FlightDeckGraphData -Uri 'v1.0/me/transitiveMemberOf' | Where-Object '@odata.type' -EQ '#microsoft.graph.directoryRole')
            if ($roles | Where-Object { !$_.roleTemplateId }) { throw 'The role details were not returned.' }
            $changing = @($roles | Where-Object { !$readOnlyRoles.ContainsKey($_.roleTemplateId) } | ForEach-Object displayName | Sort-Object)
            if ($changing) { $warning = "This account can make changes ($($changing -join ', ')). Use a Global Reader account for reports." }
        }
        catch { $warning = 'Flight Deck could not check whether this account can make changes. Use a Global Reader account for reports.' }
    }
    $main = @(@($domains | Where-Object isDefault) + $domains)[0].name
    @{
        Account = "$($context.Account)"; Tenant = $main; TenantId = "$($organisation.id)"; Domains = @($domains.name)
        TenantName = $organisation.displayName ? $organisation.displayName : $main
        Warning = $warning; Missing = $missing
    }
}

$runModule = {
    # Returns Pass, Pass with warnings or Fail. The reason for a failure goes in the log.
    param([string]$Script, [hashtable]$Parameters, [string]$LogPath, [object[]]$RequiredModules, [string]$Mode, [object[]]$Approved)
    $ErrorActionPreference = 'Stop'
    Clear-FlightDeckFailedItem
    Clear-FlightDeckChange
    foreach ($required in $RequiredModules) {
        if (!(Get-Module -ListAvailable $required.Name | Where-Object Version -GE $required.Version)) {
            Write-RunFailure -LogPath $LogPath -Happened "$($required.Name) $($required.Version) or later is not installed." -Action "In PowerShell, run: Install-PSResource -Name $($required.Name) -Version $($required.Version). Then run the module again."
            return 'Fail'
        }
        $loaded = Get-Module $required.Name | Sort-Object Version -Descending | Select-Object -First 1
        # Modules share one session, and PowerShell cannot swap a loaded version. Say so instead of running with the wrong one.
        if ($loaded -and $loaded.Version -lt [version]$required.Version) {
            Write-RunFailure -LogPath $LogPath -Happened "An older version of $($required.Name) is already in use in this session." -Action 'Close the session, sign in again, then run this module first.'
            return 'Fail'
        }
        if (!$loaded) { Import-Module $required.Name -MinimumVersion $required.Version }
    }
    $firstError = $null
    # -WhatIf is always passed, unless the tech approved the changes of a preview. Only those changes can then be made.
    $safety = @{ WhatIf = $true }
    if ($Mode -eq 'Applied') {
        Approve-FlightDeckChange -Change $Approved
        $safety = @{ Confirm = $false }
    }
    try {
        & $Script @Parameters @safety *>&1 | ForEach-Object {
            $level = switch ($_) { { $_ -is [Management.Automation.ErrorRecord] } { 'Error'; break } { $_ -is [Management.Automation.WarningRecord] } { 'Warning'; break } default { 'Info' } }
            if ($level -eq 'Error' -and !$firstError) { $firstError = $_ }
            Write-FlightDeckLog -LogPath $LogPath -Level $level -Message "$_"
        }
    }
    catch { $firstError = $_ }
    if ($firstError) {
        $failure = Get-FailureText -ErrorRecord $firstError -ModulePath (Split-Path $Script)
        Write-RunFailure -LogPath $LogPath @failure
        return 'Fail'
    }
    @(Get-FlightDeckFailedItem).Count ? 'Pass with warnings' : 'Pass'
}

$signOut = {
    if ((Get-Module Microsoft.Graph.Authentication) -and (Get-MgContext)) { Disconnect-MgGraph | Out-Null }
}

function Get-ErrorText {
    param($ErrorRecord)
    $exception = $ErrorRecord.Exception
    while ($exception -is [Management.Automation.MethodInvocationException] -and $exception.InnerException) { $exception = $exception.InnerException }
    $exception.Message
}

function Get-PlannedChange {
    $shell = [powershell]::Create()
    $shell.Runspace = $runspace
    try { $shell.AddCommand('Get-FlightDeckPlannedChange').Invoke() } finally { $shell.Dispose() }
}

function Complete-Work {
    param([hashtable]$Work)
    $failure = ''
    try { $result = $Work.Shell.EndInvoke($Work.Handle) } catch { $failure = Get-ErrorText $_ }
    $Work.Shell.Dispose()
    if ($Work.Name -eq 'connect') {
        if ($failure) { Send-Message @{ type = 'failed'; message = $failure }; return $false }
        $details = $result[0]
        Send-Message @{ type = 'connected'; account = $details.Account; tenant = $details.Tenant; tenantName = $details.TenantName; tenantId = $details.TenantId; domains = $details.Domains; warning = $details.Warning; missing = $details.Missing }
        return $true
    }
    $LogPath = Join-Path $Work.RunPath 'log.txt'
    $runResult = "$(@($result)[-1])"
    if ($Work.StopTime) { Write-RunFailure -LogPath $LogPath -Happened 'Stopped by the tech.' }
    elseif ($failure) { Write-RunFailure -LogPath $LogPath -Happened 'The script stopped unexpectedly.' -Detail $failure }
    if ($Work.StopTime -or $failure -or !$runResult) { $runResult = 'Fail' }
    Complete-FlightDeckRun -RunPath $Work.RunPath -RunResult $runResult
    # The changes that a preview lists go back to Flight Deck, in memory only, so that the tech can approve them.
    $changes = $Work.Mode -eq 'Preview' -and $runResult -ne 'Fail' ? @(Get-PlannedChange) : @()
    Send-Message @{ type = 'runDone'; result = $runResult; changes = $changes }
    return $true
}

$reader = [IO.StreamReader]::new([Console]::OpenStandardInput())
$next = $reader.ReadLineAsync()
$work = $null
$open = $true
while ($open) {
    if ($next.Wait(200)) {
        $line = $next.Result
        if ($null -eq $line) { break }
        $next = $reader.ReadLineAsync()
        # DateKind keeps a value that looks like a date as it was typed or read.
        $command = $line | ConvertFrom-Json -AsHashtable -DateKind String
        switch ($command.action) {
            'connect' { $work = Start-Work -Name 'connect' -Script $connect -Parameters @{ Tenant = $command.tenant; TenantId = $command.tenantId; Access = $command.access; Scopes = $command.scopes; GraphModule = $command.graphModule } }
            'run' {
                $parameters = @{ Script = $command.script; Parameters = $command.parameters; LogPath = (Join-Path $command.runPath 'log.txt'); RequiredModules = @($command.requiredModules); Mode = $command.mode; Approved = @($command.approved) }
                $work = Start-Work -Name 'run' -Script $runModule -Parameters $parameters -RunPath $command.runPath -Mode $command.mode
            }
            'stop' {
                if ($work -and $work.Name -eq 'run' -and !$work.StopTime) {
                    $work.StopTime = Get-Date
                    [void]$work.Shell.BeginStop($null, $null)
                }
            }
            'close' { $open = $false }
        }
    }
    if ($work -and $work.Handle.IsCompleted) {
        if (!(Complete-Work $work)) { $open = $false }
        $work = $null
    }
    # A script that will not stop is ended with its process. That also ends the session.
    if ($work -and $work.StopTime -and (Get-Date) -gt $work.StopTime.AddSeconds(15)) { $open = $false }
}

if ($work -and $work.Name -eq 'run') {
    if (!$work.StopTime) { $work.StopTime = Get-Date }
    $stopping = $work.Shell.BeginStop($null, $null)
    if ($stopping.AsyncWaitHandle.WaitOne(5000)) { [void](Complete-Work $work); $work = $null }
}
if (!$work) {
    # Sign out properly when nothing is running. Otherwise ending the process removes the tokens.
    $shell = [powershell]::Create()
    $shell.Runspace = $runspace
    $handle = $shell.AddScript($signOut.ToString()).BeginInvoke()
    [void]$handle.AsyncWaitHandle.WaitOne(5000)
}
[Environment]::Exit(0)
