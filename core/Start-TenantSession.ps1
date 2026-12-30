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

$connectExchange = {
    # Signs in to Exchange Online with the account of this session. Returns the problem if there is one, or a warning about the account.
    param([hashtable]$Module, [string[]]$Commands, [string]$Folder, [string]$Account, [string]$TenantId, [string[]]$Domains, [string]$Access)
    $ErrorActionPreference = 'Stop'
    if (!(Get-Module -ListAvailable $Module.Name | Where-Object Version -GE $Module.Version)) {
        return @{ Happened = "$($Module.Name) $($Module.Version) or later is not installed."; Action = "In PowerShell, run: Install-PSResource -Name $($Module.Name) -Version $($Module.Version). Then run the module again." }
    }
    try {
        if (!(Get-Module $Module.Name)) { Import-Module $Module.Name -MinimumVersion $Module.Version }
        # An earlier sign-in was stopped, or it did not load the commands that this module needs.
        if (Get-ConnectionInformation) { Disconnect-ExchangeOnline -Confirm:$false *>&1 | Out-Null }
        # Microsoft's module writes the commands of this account to a temporary folder. In a folder of our own, Flight Deck can delete them after a forced stop.
        [void][IO.Directory]::CreateDirectory($Folder)
        # The Get-EXO commands are part of the PowerShell module, so they are not loaded by name.
        $load = @($Commands | Where-Object { $_ -notlike 'Get-EXO*' })
        Connect-ExchangeOnline -UserPrincipalName $Account -CommandName $load -EXOModuleBasePath ($Folder + [IO.Path]::DirectorySeparatorChar) -ShowBanner:$false *>&1 | Out-Null
        $connection = @(Get-ConnectionInformation)
        if (!$connection) { throw 'There is no connection.' }
    }
    catch { return @{ Happened = 'The sign-in to Exchange Online did not work.'; Action = "Run the module again, and sign in as $Account."; Detail = $_.Exception.Message } }

    # Nothing runs unless this is the tenant and the account of the first sign-in.
    $close = @{ Happened = 'Exchange Online opened a different tenant or account.'; Action = "Sign in again, and use the same account in both Microsoft windows. Nothing was read."; Close = 'The session was closed, because Exchange Online opened a different tenant or account. Sign in again, and use the same account in both Microsoft windows.' }
    if ($connection.Count -ne 1 -or "$($connection[0].TenantID)" -ne $TenantId -or "$($connection[0].UserPrincipalName)" -ne $Account) { return $close }
    try { $accepted = @(Get-AcceptedDomain -ErrorAction Stop | ForEach-Object { "$($_.DomainName)" }) }
    catch { return @{ Happened = 'Flight Deck could not check the tenant in Exchange Online.'; Action = 'Use a Global Reader account for reports, or an Exchange Administrator to make changes. Then run the module again.'; Detail = $_.Exception.Message } }
    if (!$accepted -or ($accepted | Where-Object { $_ -notin $Domains })) { return $close }

    # Exchange Online has no read-only sign-in, and it also gives a reader some commands that make changes, for their own mailbox.
    # So look at the roles, and not at the commands.
    $warning = ''
    if ($Access -ne 'Change') {
        try {
            $roles = @(Get-ManagementRoleAssignment -RoleAssignee $Account -ErrorAction Stop | ForEach-Object { "$($_.Role)" } | Sort-Object -Unique)
            if (!$roles) { throw 'No roles were returned.' }
            $changing = @($roles | Where-Object { $_ -notlike 'View-Only *' })
            if ($changing) { $warning = "This account can make changes in Exchange Online ($(@($changing | Select-Object -First 3) -join ', ')$($changing.Count -gt 3 ? " and $($changing.Count - 3) more" : '')). Use a Global Reader account for reports." }
        }
        catch { $warning = 'Flight Deck could not check whether this account can make changes in Exchange Online. Use a Global Reader account for reports.' }
    }
    @{ Warning = $warning }
}

$runModule = {
    # Returns Pass, Pass with warnings or Fail. The reason for a failure goes in the log.
    param([string]$Script, [hashtable]$Parameters, [string]$LogPath, [object[]]$RequiredModules, [string]$Mode, [object[]]$Approved, [string[]]$ExchangeCommands)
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
    # Exchange Online leaves out the commands that the account's role does not allow.
    $absent = @($ExchangeCommands | Where-Object { $_ -and !(Get-Command $_ -ErrorAction Ignore) })
    if ($absent) {
        Write-RunFailure -LogPath $LogPath -Happened "This account cannot use $($absent -join ', ') in Exchange Online." -Action 'Sign in with an account that has the role in the README of this module.'
        return 'Fail'
    }
    # The commands of Exchange Online read this setting from the session, not from the script. Without it, a script would carry on after an error.
    $global:ErrorActionPreference = $ExchangeCommands ? 'Stop' : 'Continue'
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
    # If one service gives an error, the other one is still signed out.
    try { if ((Get-Module ExchangeOnlineManagement) -and (Get-ConnectionInformation)) { Disconnect-ExchangeOnline -Confirm:$false *>&1 | Out-Null } } catch { Write-Verbose 'Exchange Online was not signed out. Ending the process removes its tokens.' }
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
        $script:account = @{ Account = $details.Account; TenantId = $details.TenantId; Domains = $details.Domains }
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

function Complete-ExchangeSignIn {
    # Returns $true when the module can start. If not, the run ends here with the reason in its log.
    param([hashtable]$Work)
    $LogPath = Join-Path $Work.RunPath 'log.txt'
    try { $answer = @($Work.Shell.EndInvoke($Work.Handle))[-1] }
    catch { $answer = @{ Happened = 'The sign-in to Exchange Online did not work.'; Action = 'Run the module again.'; Detail = Get-ErrorText $_ } }
    $Work.Shell.Dispose()
    if ($Work.StopTime) { $answer = @{ Happened = 'Stopped by the tech.' } }
    if ($answer -and !$answer.Happened) {
        Write-FlightDeckLog -LogPath $LogPath -Message 'Signed in to Exchange Online'
        if ($answer.Warning) { Write-FlightDeckLog -LogPath $LogPath -Level Warning -Message $answer.Warning }
        Send-Message @{ type = 'exchange'; warning = "$($answer.Warning)" }
        return $true
    }
    Write-RunFailure -LogPath $LogPath -Happened ($answer.Happened ?? 'The sign-in to Exchange Online did not work.') -Action "$($answer.Action)" -Detail "$($answer.Detail)"
    Complete-FlightDeckRun -RunPath $Work.RunPath -RunResult 'Fail'
    Send-Message @{ type = 'runDone'; result = 'Fail'; changes = @(); closeReason = "$($answer.Close)" }
    return $false
}

$reader = [IO.StreamReader]::new([Console]::OpenStandardInput())
$next = $reader.ReadLineAsync()
$work = $null
$account = @{}
# The commands that the last sign-in to Exchange Online asked for. It happens when the first module needs it, and once for each session.
$loaded = @()
$exchangeFolder = ''
$waiting = $null
$open = $true
while ($open) {
    if ($next.Wait(200)) {
        $line = $next.Result
        if ($null -eq $line) { break }
        $next = $reader.ReadLineAsync()
        # DateKind keeps a value that looks like a date as it was typed or read.
        $command = $line | ConvertFrom-Json -AsHashtable -DateKind String
        switch ($command.action) {
            'connect' {
                $access = $command.access
                $work = Start-Work -Name 'connect' -Script $connect -Parameters @{ Tenant = $command.tenant; TenantId = $command.tenantId; Access = $command.access; Scopes = $command.scopes; GraphModule = $command.graphModule }
            }
            'run' {
                $parameters = @{ Script = $command.script; Parameters = $command.parameters; LogPath = (Join-Path $command.runPath 'log.txt'); RequiredModules = @($command.requiredModules); Mode = $command.mode; Approved = @($command.approved); ExchangeCommands = @($command.exchange.needed) }
                $waiting = @{ Name = 'run'; Script = $runModule; Parameters = $parameters; RunPath = $command.runPath; Mode = $command.mode }
                if ($command.exchange -and ($command.exchange.needed | Where-Object { $_ -notin $loaded })) {
                    $loaded = @()
                    $exchangeFolder = $command.exchange.folder
                    Write-FlightDeckLog -LogPath $parameters.LogPath -Message "Signing in to Exchange Online as $($account.Account). The Microsoft window can be behind your browser"
                    $signIn = $account + @{ Module = $command.exchange.module; Commands = $command.exchange.commands; Folder = $command.exchange.folder; Access = $access }
                    $work = Start-Work -Name 'exchange' -Script $connectExchange -Parameters $signIn -RunPath $command.runPath -Mode $command.mode
                    $asked = @($command.exchange.commands)
                }
                else { $work = Start-Work @waiting }
            }
            'stop' {
                if ($work -and $work.Name -ne 'connect' -and !$work.StopTime) {
                    $work.StopTime = Get-Date
                    [void]$work.Shell.BeginStop($null, $null)
                }
            }
            'close' { $open = $false }
        }
    }
    if ($work -and $work.Handle.IsCompleted) {
        $finished = $work
        $work = $null
        if ($finished.Name -eq 'exchange') {
            if (Complete-ExchangeSignIn $finished) { $loaded = $asked; $work = Start-Work @waiting }
        }
        elseif (!(Complete-Work $finished)) { $open = $false }
    }
    # A script that will not stop is ended with its process. That also ends the session.
    if ($work -and $work.StopTime -and (Get-Date) -gt $work.StopTime.AddSeconds(15)) { $open = $false }
}

# Flight Deck ends this process 12 seconds after Close session.
$limit = (Get-Date).AddSeconds(10)
if ($work -and $work.Name -ne 'connect') {
    if (!$work.StopTime) { $work.StopTime = Get-Date }
    $stopping = $work.Shell.BeginStop($null, $null)
    if ($stopping.AsyncWaitHandle.WaitOne(5000)) { [void]($work.Name -eq 'exchange' ? (Complete-ExchangeSignIn $work) : (Complete-Work $work)); $work = $null }
}
if (!$work) {
    # Sign out properly when nothing is running. Otherwise ending the process removes the tokens.
    $shell = [powershell]::Create()
    $shell.Runspace = $runspace
    $handle = $shell.AddScript($signOut.ToString()).BeginInvoke()
    [void]$handle.AsyncWaitHandle.WaitOne([int][math]::Max(1000, ($limit - (Get-Date)).TotalMilliseconds))
}
# Flight Deck deletes this folder too, after it ends this process. This is for when Flight Deck itself has ended.
if ($exchangeFolder -and [IO.Directory]::Exists($exchangeFolder)) {
    try { [IO.Directory]::Delete($exchangeFolder, $true) } catch { Write-Verbose 'The temporary folder is still in use.' }
}
[Environment]::Exit(0)
