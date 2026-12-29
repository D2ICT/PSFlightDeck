# Building blocks for the web pages. Start-WebServer.ps1 puts them together.

function Get-SharedItem {
    # Pode keeps one copy of these in memory for every page: session, config and published.
    param([Parameter(Mandatory)][ValidateSet('session', 'config', 'published')][string]$Name)
    Get-PodeState -Name $Name
}

function Invoke-PageContent {
    # Builds one page at a time. Two pages opened together would both try to add the same buttons, which Pode refuses.
    param([Parameter(Mandatory)][scriptblock]$Content)
    $session = Get-SharedItem 'session'
    $config = Get-SharedItem 'config'
    [Threading.Monitor]::Enter($config.SyncRoot)
    try {
        Update-TenantSession -Session $session -IdleMinutes $config.IdleMinutes
        $session.LastActivity = Get-Date
        New-TenantBar
        & $Content
    }
    finally { [Threading.Monitor]::Exit($config.SyncRoot) }
}

function Get-ModuleCheck {
    param([Parameter(Mandatory)]$Module)
    Get-ModuleHashStatus -Module $Module -PublishedHash (Get-SharedItem 'published').Rows
}

function Get-ActiveRunId {
    (Get-SharedItem 'session').Run.Id
}

#region Tenant bar and dialogs

$script:NoTenantChosen = 'None'

function New-TenantBar {
    # At the top of every page: the connected tenant, or ReadOnly Login.
    $session = Get-SharedItem 'session'
    $idle = (Get-SharedItem 'config').IdleMinutes
    New-PodeWebContainer -Id 'tenant-bar' -NoBackground -Content @(
        switch ($session.Status) {
            'Connected' {
                New-PodeWebRaw -Value "<span class='fd-tenant'>$(ConvertTo-SafeHtml $session.TenantName)</span><span class='fd-access'>$(ConvertTo-SafeHtml $session.Tenant). <strong>Read-only.</strong> Closes after $idle minutes idle.</span>"
                New-PodeWebButton -Name 'Switch tenant' -Id 'switch-tenant' -Colour Light -ScriptBlock { Open-TenantDialog }
                New-PodeWebButton -Name 'Close session' -Id 'close-session' -Colour Light -ScriptBlock { Close-TenantSession -Session (Get-SharedItem 'session'); Reset-PodeWebPage }
            }
            'SigningIn' {
                $target = $session.Tenant ? "<span class='fd-tenant'>$(ConvertTo-SafeHtml $session.Tenant)</span>" : ''
                New-PodeWebRaw -Value "$target<span class='fd-access'><strong>Waiting for Credentials.</strong> The sign-in window may be hidden behind this one.</span>"
                New-PodeWebButton -Name 'Cancel' -Id 'cancel-sign-in' -Colour Light -ScriptBlock { Close-TenantSession -Session (Get-SharedItem 'session'); Reset-PodeWebPage }
                New-PodeWebTimer -Id 'sign-in-timer' -Interval 2 -ScriptBlock { Watch-SignIn }
            }
            default {
                New-PodeWebRaw -Value "<span class='fd-access'><strong>Not connected to a tenant.</strong> Sign in with a Global Reader account to access reports.</span>"
                New-PodeWebButton -Name 'ReadOnly Login' -Id 'readonly-login' -ScriptBlock { (Get-SharedItem 'session').Pending = $null; Connect-Tenant }
                New-PodeWebButton -Name 'Customer tenant' -Id 'customer-tenant' -Colour Light -ScriptBlock { Open-TenantDialog }
            }
        }
    ) | Add-PodeWebClass -Value ($session.Status -eq 'None' ? 'fd-disconnected' : 'fd-connected')
    if ($session.Status -eq 'Connected' -and $session.Warning) { New-PodeWebRaw -Value "<div class='fd-strip' role='status'>$(ConvertTo-SafeHtml $session.Warning) Flight Deck will still run report-only.</div>" }
    if ($session.Status -eq 'None' -and $session.Message) { New-PodeWebRaw -Value "<div class='fd-strip' role='status'>$(ConvertTo-SafeHtml $session.Message)</div>" }
    if ($session.Status -eq 'Connected' -and $session.Pending.OtherTenant) {
        # New Run was used on a run for one tenant, but the tech signed in to another. Ask before running.
        New-PodeWebContainer -Id 'other-tenant' -NoBackground -Content @(
            New-PodeWebRaw -Value "<span>You signed in to $(ConvertTo-SafeHtml $session.Tenant), but the run you repeated was for $(ConvertTo-SafeHtml $session.Pending.OtherTenant). Nothing has run yet.</span>"
            New-PodeWebButton -Name 'Run on this tenant' -Id 'run-other-tenant' -ScriptBlock {
                $pending = (Get-SharedItem 'session').Pending
                if ($pending) { Invoke-NewRun -Name $pending.Name -Options $pending.Options }
            }
            New-PodeWebButton -Name 'Do not run' -Id 'skip-other-tenant' -Colour Light -ScriptBlock { (Get-SharedItem 'session').Pending = $null; Reset-PodeWebPage }
        ) | Add-PodeWebClass -Value 'fd-strip'
    }

    $known = @(Get-FlightDeckRun | Select-Object -ExpandProperty Tenant -Unique | Sort-Object)
    New-PodeWebModal -Name 'ReadOnly Login' -Id 'tenant-modal' -AsForm -SubmitText 'ReadOnly Login' -CloseText 'Cancel' -Content @(
        New-PodeWebRaw -Value '<p>Sign in with a Global Reader account. Flight Deck opens the tenant that the account belongs to.</p><p>If you use a partner or guest account, enter the customer tenant below. Otherwise leave it empty.</p><p>Sign-in tokens stay in memory and are deleted when you close the session.</p>'
        New-PodeWebSelect -Name 'Used' -DisplayName 'Customer tenants used before (optional)' -Options @(New-PodeWebOption -Name $script:NoTenantChosen; $known | ForEach-Object { New-PodeWebOption -Name (ConvertTo-SafeHtml $_) })
        New-PodeWebTextbox -Name 'Domain' -Id 'tenant-domain' -DisplayName 'Or type a customer domain (optional)'
    ) -ScriptBlock { Connect-Tenant -Domain $WebEvent.Data.Domain -Used $WebEvent.Data.Used }
}

function Open-TenantDialog {
    # Opened from the tenant bar, so there is no run waiting for the sign-in.
    (Get-SharedItem 'session').Pending = $null
    Show-PodeWebModal -Id 'tenant-modal'
}

function Connect-Tenant {
    # With no domain, the account's own tenant opens. A partner or guest account needs the customer's domain.
    param([string]$Domain, [string]$Used)
    if ($Used -eq $script:NoTenantChosen) { $Used = '' }
    $tenant = "$($Domain ? $Domain : $Used)".Trim().ToLowerInvariant()
    if ($tenant -and $tenant -notmatch '^[a-z0-9][a-z0-9-]*(\.[a-z0-9-]+)+$') { Show-PodeWebValidation -Name 'Domain' -Message 'Type a domain such as contoso.com'; return }
    $config = Get-SharedItem 'config'
    # Ask once for what every module needs to read, so that the tech signs in only once.
    # Drafts are left out, so that a mistake in an unfinished module cannot stop the sign-in for all the others.
    $scopes = @(@($config.ReadPermissions) + @(Get-FlightDeckModule | Where-Object { !$_.Problem -and !$_.Draft } | ForEach-Object ReadPermissions) | Sort-Object -Unique)
    Start-TenantSession -Session (Get-SharedItem 'session') -Tenant $tenant -Scopes $scopes -GraphModule ($config.RequiredModules | Where-Object Name -EQ 'Microsoft.Graph.Authentication')
    Hide-PodeWebModal -Id 'tenant-modal'
    Reset-PodeWebPage
}

function Watch-SignIn {
    # Runs every 2 seconds while signing in. Starts the waiting run once the tenant is connected.
    $session = Get-SharedItem 'session'
    Update-TenantSession -Session $session
    if ($session.Status -eq 'SigningIn') { return }
    if ($session.Status -eq 'Connected' -and $session.Pending) {
        $pending = $session.Pending
        if ($pending.Tenant -and $pending.Tenant -notin $session.Domains) { $pending.OtherTenant = $pending.Tenant; return Reset-PodeWebPage }
        if ((Get-ModuleCheck (Get-FlightDeckModule -Name $pending.Name)).Status -ne 'Changed') { return Invoke-NewRun -Name $pending.Name -Options $pending.Options }
    }
    Reset-PodeWebPage
}

function New-ChangedScriptDialog {
    param([Parameter(Mandatory)]$Module, [string[]]$Files)
    $list = ConvertTo-SafeHtml ($Files -join "`n")
    New-PodeWebModal -Name 'This script has been changed' -Id "changed-$($Module.Name)" -SubmitText 'Accept risk and run' -CloseText 'Do not run' -ArgumentList $Module.Name -Content @(
        New-PodeWebRaw -Value "<p>It does not match the version published on GitHub. Only run it if you know who changed it and why. Your choice is written to the log.</p><pre class='fd-code'>$list</pre>"
    ) -ScriptBlock {
        param($Name)
        $pending = (Get-SharedItem 'session').Pending
        Hide-PodeWebModal
        Invoke-NewRun -Name $Name -Options ($pending.Options ?? @{}) -RiskAccepted
    } | Add-PodeWebClass -Value 'fd-risk'
}

#endregion

#region Running a module

function Invoke-NewRun {
    # Starts a run, or opens the dialog that is needed first: sign in, or accept a changed script.
    param([Parameter(Mandatory)][string]$Name, [hashtable]$Options = @{}, [switch]$RiskAccepted, [string]$LastTenant)
    $session = Get-SharedItem 'session'
    Update-TenantSession -Session $session
    $module = Get-FlightDeckModule -Name $Name
    if (!$module -or $module.Problem) { return Show-PodeWebToast -Title 'Cannot run' -Message 'This module is missing or its config has a problem.' }
    if ($session.Status -eq 'SigningIn') { return Show-PodeWebToast -Title 'Signing in' -Message 'Finish signing in first.' }
    $session.Pending = @{ Name = $Name; Options = $Options; Tenant = $LastTenant }
    if ($session.Status -ne 'Connected') {
        # Opening the dialog clears its boxes, so fill in the tenant afterwards.
        Show-PodeWebModal -Id 'tenant-modal'
        if ($LastTenant) { Update-PodeWebTextbox -Id 'tenant-domain' -Value $LastTenant }
        return
    }
    if ($session.Run) { return Show-PodeWebToast -Title 'Already running' -Message 'Wait for the current script to finish, or stop it.' }
    $check = Get-ModuleCheck $module
    if ($check.Status -eq 'Changed' -and !$RiskAccepted) { return Show-PodeWebModal -Id "changed-$Name" }
    $run = Start-SessionRun -Session $session -Module $module -HashStatus $check -Options $Options -RiskAccepted:$RiskAccepted
    $session.Pending = $null
    Move-PodeWebUrl -Url (Get-RunUrl $run.Id)
}

function ConvertTo-ModuleOption {
    # Turns the form values into the parameters that the module's config lists. Anything else is ignored.
    param([Parameter(Mandatory)]$Module, [AllowNull()]$Data)
    $options = @{}
    foreach ($parameter in $Module.Parameters) {
        $value = "$($Data.($parameter.Name))"
        $options[$parameter.Name] = $parameter.Type -eq 'Switch' ? ($value -eq 'true') : $value.Trim()
    }
    $options
}

function Get-RunUrl {
    param([string]$Id)
    "/run?value=$([uri]::EscapeDataString($Id))"
}

function Get-RunProgress {
    # Uses the last "25 of 200" in the log. Until there is one, the bar shows a small amount.
    param([string]$Log)
    $counts = [regex]::Matches($Log, '(\d+) of (\d+)')
    if (!$counts.Count) { return 10 }
    $done, $total = $counts[-1].Groups[1].Value, $counts[-1].Groups[2].Value
    [int][math]::Clamp(10 + 85 * [double]$done / [math]::Max(1, [double]$total), 10, 95)
}

#endregion

#region Small elements

function New-ResultBadge {
    param([string]$Result)
    New-PodeWebBadge -Value $Result -Colour (@{ Pass = 'Green'; 'Pass with warnings' = 'Yellow'; Fail = 'Red' }[$Result] ?? 'Blue')
}

function Get-FailureHtml {
    # The red box at the top of a failed run.
    param([string]$Log)
    $failure = Get-RunFailure -Log $Log
    $lines = @("<p><strong>What happened</strong> $(ConvertTo-SafeHtml $failure.Happened)</p>")
    if ($failure.Action) { $lines += "<p><strong>What to do</strong> $(ConvertTo-SafeHtml $failure.Action)</p>" }
    if ($failure.Detail) { $lines += "<p><strong>PowerShell error</strong> $(ConvertTo-SafeHtml $failure.Detail)</p>" }
    "<div class='fd-note fd-changed fd-failure' role='alert'>$(-join $lines)<p><a href='#run-log'>Go to the log</a></p></div>"
}

function Get-CheckLabel {
    param([string]$Status)
    @{ Verified = 'Verified'; Changed = 'Changed'; Unlisted = 'Unlisted'; Unavailable = 'Not checked' }[$Status]
}

function New-CheckBadge {
    param([string]$Status)
    New-PodeWebBadge -Value (Get-CheckLabel $Status) -Colour (@{ Verified = 'Green'; Changed = 'Red' }[$Status] ?? 'Grey')
}

function Get-RunLog {
    param([Parameter(Mandatory)]$Run)
    $LogPath = Join-Path $Run.Path 'log.txt'
    if (Test-Path $LogPath) { (Read-SharedFile $LogPath).TrimEnd() }
}

function ConvertTo-LogHtml {
    # Encodes the log, then makes the times grey.
    param([string]$Log)
    (ConvertTo-SafeHtml $Log) -replace '(?m)^\d\d:\d\d:\d\d', '<span class="fd-time">$0</span>'
}

function New-LogBlock {
    param([string]$Log)
    $block = New-PodeWebCodeBlock -Id 'run-log' -Value ' ' -NoHighlight
    $block.Value = ConvertTo-LogHtml $Log
    $block
}

function Update-LogBlock {
    # Update-PodeWebCodeBlock encodes the text again, which would show our time colours as code. This sends the already encoded text instead.
    param([string]$Log)
    @{ Operation = 'Update'; ObjectType = 'CodeBlock'; ID = 'run-log'; Value = ConvertTo-LogHtml $Log }
}

function New-Breadcrumb {
    # Works around a fault in Pode.Web 1.0.0-rc1: Set-PodeWebBreadcrumb looks for 'BreadcrumbItem', but the items are named 'Breadcrumb-Item'.
    param([string]$Name, [string]$Url, [switch]$Active)
    $item = New-PodeWebBreadcrumbItem -Name $Name -Url $Url -Active:$Active
    $item.Reference = @{ ObjectType = 'BreadcrumbItem' }
    $item
}

function Get-FactHtml {
    param([Collections.Specialized.OrderedDictionary]$Facts)
    "<dl class='fd-facts'>$(-join ($Facts.GetEnumerator() | ForEach-Object { "<div><dt>$(ConvertTo-SafeHtml $_.Key)</dt><dd>$(ConvertTo-SafeHtml $_.Value)</dd></div>" }))</dl>"
}

#endregion

Export-ModuleMember -Function *
