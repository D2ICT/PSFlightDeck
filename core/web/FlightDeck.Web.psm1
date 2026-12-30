# Building blocks for the web pages. Start-WebServer.ps1 puts them together.

function Get-SharedItem {
    # Pode keeps one copy of these in memory for every page: session, config, published and updates.
    param([Parameter(Mandatory)][ValidateSet('session', 'config', 'published', 'updates')][string]$Name)
    Get-PodeState -Name $Name
}

function Invoke-PageContent {
    # Builds one page at a time. Two pages opened together would both try to add the same buttons, which Pode refuses.
    param([Parameter(Mandatory)][scriptblock]$Content)
    $session = Get-SharedItem 'session'
    $config = Get-SharedItem 'config'
    [Threading.Monitor]::Enter($config.SyncRoot)
    try {
        Update-TenantSession -Session $session -IdleMinutes $config.IdleMinutes -ChangeIdleMinutes $config.ChangeIdleMinutes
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
    # At the top of every page: the connected tenant and its access, or the two buttons that sign in.
    $session = Get-SharedItem 'session'
    $config = Get-SharedItem 'config'
    $canChange = $session.Access -eq 'Change'
    $class = $session.Status -eq 'None' ? 'fd-disconnected' : ($canChange ? 'fd-can-change' : 'fd-connected')
    New-PodeWebContainer -Id 'tenant-bar' -NoBackground -Content @(
        switch ($session.Status) {
            'Connected' {
                $access = $canChange ? 'Can make changes, in this module only.' : 'Read-only.'
                $idle = $canChange ? $config.ChangeIdleMinutes : $config.IdleMinutes
                New-PodeWebRaw -Value "<span class='fd-tenant'>$(ConvertTo-SafeHtml $session.TenantName)</span><span class='fd-access'>$(ConvertTo-SafeHtml $session.Tenant). <strong>$access</strong> $(ConvertTo-SafeHtml $session.Account). Closes after $idle minutes idle.</span>"
                if (!$canChange) { New-PodeWebButton -Name 'Switch tenant' -Id 'switch-tenant' -Colour Light -ScriptBlock { Open-SignInDialog } }
                New-PodeWebButton -Name 'Close session' -Id 'close-session' -Colour Light -ScriptBlock { Close-TenantSession -Session (Get-SharedItem 'session'); Reset-PodeWebPage }
            }
            'SigningIn' {
                $target = $session.Tenant ? "<span class='fd-tenant'>$(ConvertTo-SafeHtml $session.Tenant)</span>" : ''
                New-PodeWebRaw -Value "$target<span class='fd-access'><strong>Waiting for Credentials.</strong> The sign-in window may be hidden behind this one.</span>"
                New-PodeWebButton -Name 'Cancel' -Id 'cancel-sign-in' -Colour Light -ScriptBlock {
                    $session = Get-SharedItem 'session'
                    Close-TenantSession -Session $session -KeepReport:($session.Access -eq 'Change')
                    Reset-PodeWebPage
                }
                New-PodeWebTimer -Id 'sign-in-timer' -Interval 2 -ScriptBlock { Watch-SignIn }
            }
            default {
                New-PodeWebRaw -Value "<span class='fd-access'><strong>Not connected to a tenant.</strong> Both buttons sign in read-only. Use a Global Reader account.</span>"
                New-PodeWebButton -Name 'Tenant Login' -Id 'tenant-login' -ScriptBlock { (Get-SharedItem 'session').Pending = $null; Connect-Tenant }
                New-PodeWebButton -Name 'Delegated Access' -Id 'delegated-access' -ScriptBlock { (Get-SharedItem 'session').Pending = $null; Open-DelegatedDialog }
            }
        }
    ) | Add-PodeWebClass -Value $class
    if ($session.Status -eq 'Connected' -and $session.Warning) { New-PodeWebRaw -Value "<div class='fd-strip' role='status'>$(ConvertTo-SafeHtml $session.Warning)$($canChange ? '' : ' Flight Deck will still run report-only.')</div>" }
    if ($session.Status -eq 'None' -and $session.Message) { New-PodeWebRaw -Value "<div class='fd-strip' role='status'>$(ConvertTo-SafeHtml $session.Message)</div>" }
    if ($session.Status -eq 'Connected' -and $session.Checked -and $session.Pending.OtherTenant) {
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

    if ($session.Status -eq 'Connected' -and !$session.Checked) { New-TenantCheckDialog }
    if (!$canChange) {
        # Opened by Run report, New Run and Switch tenant.
        New-PodeWebModal -Name 'Sign in' -Id 'sign-in' -CloseText 'Cancel' -ButtonType Close -Content @(
            New-PodeWebRaw -Value '<p>Both buttons sign in read-only. Use a Global Reader account.</p><p><strong>Tenant Login</strong> opens the tenant that your account belongs to. <strong>Delegated Access</strong> is for a partner or guest account, and asks for the customer.</p>'
            New-PodeWebButton -Name 'Tenant Login' -Id 'dialog-tenant-login' -ScriptBlock { Connect-Tenant }
            New-PodeWebButton -Name 'Delegated Access' -Id 'dialog-delegated-access' -ScriptBlock {
                Hide-PodeWebModal -Id 'sign-in'
                Open-DelegatedDialog
            }
        )
        $known = @(Get-FlightDeckRun | Select-Object -ExpandProperty Tenant -Unique | Sort-Object)
        New-PodeWebModal -Name 'Delegated Access' -Id 'delegated' -AsForm -SubmitText 'Sign in' -CloseText 'Cancel' -Content @(
            New-PodeWebRaw -Value '<p>Use this when your account belongs to another tenant, such as a partner or guest account. Choose the customer, then sign in. The sign-in is read-only.</p><p>Sign-in tokens stay in memory and are deleted when you close the session.</p>'
            New-PodeWebSelect -Name 'Used' -DisplayName 'Customer tenants used before' -Options @(New-PodeWebOption -Name $script:NoTenantChosen; $known | ForEach-Object { New-PodeWebOption -Name (ConvertTo-SafeHtml $_) })
            New-PodeWebTextbox -Name 'Domain' -Id 'tenant-domain' -DisplayName 'Or type a customer domain'
        ) -ScriptBlock { Connect-Customer -Domain $WebEvent.Data.Domain -Used $WebEvent.Data.Used }
    }
}

function New-TenantCheckDialog {
    # Asks if this is the right tenant. flightdeck.js opens it by itself, and "No" there clicks Close session.
    # Nothing can run before the answer, because Start-SessionRun refuses it.
    $session = Get-SharedItem 'session'
    $canChange = $session.Access -eq 'Change'
    $facts = [ordered]@{ Tenant = $session.TenantName; Domain = $session.Tenant; Account = $session.Account; Access = $canChange ? 'Can make changes, in this module only' : 'Read-only' }
    $text = $canChange ? 'The preview runs next, with -WhatIf. It changes nothing.' : 'This PC has not used this tenant before. Nothing has run yet.'
    New-PodeWebModal -Name 'Is this the right tenant?' -Id 'check-tenant' -SubmitText ($canChange ? 'Yes, run the preview' : 'Yes, continue') -CloseText 'No, close session' -Content @(
        New-PodeWebRaw -Value "$(Get-FactHtml $facts)<p class='fd-below'>$text</p>"
    ) -ScriptBlock {
        $session = Get-SharedItem 'session'
        Confirm-SessionTenant -Session $session
        Hide-PodeWebModal -Id 'check-tenant'
        Resume-PendingRun
    } | Add-PodeWebClass -Value ($canChange ? 'fd-risk' : 'fd-check-read')
}

function Open-SignInDialog {
    # Opened from the tenant bar, so there is no run waiting for the sign-in.
    (Get-SharedItem 'session').Pending = $null
    Show-PodeWebModal -Id 'sign-in'
}

function Open-DelegatedDialog {
    # Opening the dialog clears its boxes, so fill in the tenant of a repeated run afterwards.
    Show-PodeWebModal -Id 'delegated'
    $tenant = (Get-SharedItem 'session').Pending.Tenant
    if ($tenant) { Update-PodeWebTextbox -Id 'tenant-domain' -Value $tenant }
}

function Connect-Customer {
    # A partner or guest account needs the customer's domain. Without it, Microsoft would open the account's own tenant.
    param([string]$Domain, [string]$Used)
    if ($Used -eq $script:NoTenantChosen) { $Used = '' }
    $tenant = "$($Domain ? $Domain : $Used)".Trim().ToLowerInvariant()
    if (!$tenant) { return Show-PodeWebValidation -Name 'Domain' -Message 'Choose a customer, or type a domain such as contoso.com' }
    if ($tenant -notmatch '^[a-z0-9][a-z0-9-]*(\.[a-z0-9-]+)+$') { return Show-PodeWebValidation -Name 'Domain' -Message 'Type a domain such as contoso.com' }
    Connect-Tenant -Tenant $tenant
}

function Connect-Tenant {
    # Signs in read-only. With no tenant, the account's own tenant opens.
    param([string]$Tenant)
    $config = Get-SharedItem 'config'
    # Ask once for what every module needs to read, so that the tech signs in only once.
    # Drafts are left out, so that a mistake in an unfinished module cannot stop the sign-in for all the others.
    $scopes = @(@($config.ReadPermissions) + @(Get-FlightDeckModule | Where-Object { !$_.Problem -and !$_.Draft } | ForEach-Object ReadPermissions) | Sort-Object -Unique)
    Start-TenantSession -Session (Get-SharedItem 'session') -Tenant $Tenant -Scopes $scopes -GraphModule ($config.RequiredModules | Where-Object Name -EQ 'Microsoft.Graph.Authentication')
    Reset-PodeWebPage
}

function Watch-SignIn {
    # Runs every 2 seconds while signing in. Starts the waiting run once the tenant is connected and checked.
    $session = Get-SharedItem 'session'
    Update-TenantSession -Session $session
    if ($session.Status -eq 'SigningIn') { return }
    if ($session.Status -eq 'Connected' -and $session.Checked) { return Resume-PendingRun }
    Reset-PodeWebPage
}

function Resume-PendingRun {
    # Starts the run that waited for the sign-in, or shows what must be answered first.
    $session = Get-SharedItem 'session'
    $pending = $session.Pending
    if ($session.Status -ne 'Connected' -or !$pending) { return Reset-PodeWebPage }
    if ($pending.Tenant -and $pending.Tenant -notin $session.Domains) { $pending.OtherTenant = $pending.Tenant; return Reset-PodeWebPage }
    if ((Get-ModuleCheck (Get-FlightDeckModule -Name $pending.Name)).Status -ne 'Changed') { return Invoke-NewRun -Name $pending.Name -Options $pending.Options }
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
    # An update needs the same lock. Holding it here means that the files checked below are the files that run.
    [Threading.Monitor]::Enter($session.SyncRoot)
    try { Invoke-CheckedRun @PSBoundParameters } finally { [Threading.Monitor]::Exit($session.SyncRoot) }
}

function Invoke-CheckedRun {
    # The second half of Invoke-NewRun, which holds the lock.
    param([Parameter(Mandatory)][string]$Name, [hashtable]$Options = @{}, [switch]$RiskAccepted, [string]$LastTenant)
    $session = Get-SharedItem 'session'
    $module = Get-FlightDeckModule -Name $Name
    if (!$module -or $module.Problem) { return Show-PodeWebToast -Title 'Cannot run' -Message 'This module is missing or its config has a problem.' }
    # Before the sign-in, so that the tech does not sign in for a run that cannot start.
    $wrong = Get-WrongOption -Module $module -Options $Options
    if ($wrong) { return Show-PodeWebToast -Title 'Cannot run' -Message "$($wrong.Label): $($wrong.Problem) Set it on the page of the module." }
    if ($session.Status -eq 'SigningIn') { return Show-PodeWebToast -Title 'Signing in' -Message 'Finish signing in first.' }
    $session.Pending = @{ Name = $Name; Options = $Options; Tenant = $LastTenant }
    if ($session.Status -ne 'Connected') { return Show-PodeWebModal -Id 'sign-in' }
    if (!$session.Checked) { return Reset-PodeWebPage }
    if ($session.Access -eq 'Change' -and $Name -ne $session.ChangeModule) {
        $session.Pending = $null
        return Show-PodeWebToast -Title 'Not in this session' -Message "This sign-in can only be used for $($session.ChangeModule). Click Close session, then sign in again."
    }
    if ($session.Run) { return Show-PodeWebToast -Title 'Already running' -Message 'Wait for the current script to finish, or stop it.' }
    $problem = Get-ExchangeProblem -Session $session -Module $module
    if ($problem) {
        $session.Pending = $null
        return Show-PodeWebToast -Title 'Cannot run' -Message $problem -Duration 10000
    }
    $check = Get-ModuleCheck $module
    if ($session.Access -eq 'Change') {
        $problem = Get-ChangeProblem -Module $module -HashStatus $check
        if ($problem) { return Show-PodeWebToast -Title 'Cannot run' -Message $problem }
    }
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

function Get-WrongOption {
    # The first option with a text that the module does not allow, or nothing. An option that was not given has its default.
    param([Parameter(Mandatory)]$Module, [hashtable]$Options = @{})
    foreach ($parameter in $Module.Parameters) {
        $problem = Test-OptionValue -Option $parameter -Value "$($Options[$parameter.Name] ?? $parameter.Default)"
        if ($problem) { return [pscustomobject]@{ Name = $parameter.Name; Label = $parameter.Label; Problem = $problem } }
    }
    # Some modules need at least one of several texts. Without this, the tech would hear it only after a sign-in.
    $group = @($Module.Parameters | Where-Object { $_.Name -in $Module.AtLeastOne })
    if ($group -and !($group | Where-Object { "$($Options[$_.Name] ?? $_.Default)".Trim() })) {
        [pscustomobject]@{ Name = $group[0].Name; Label = $group[0].Label; Problem = "Type at least one of these: $($group.Label -join ', ')." }
    }
}

function Invoke-FormRun {
    # Run report on the module's page. A text that is not allowed shows a message below its box, and nothing starts.
    param([Parameter(Mandatory)][string]$Name, [AllowNull()]$Data)
    $module = Get-FlightDeckModule -Name $Name
    $options = ConvertTo-ModuleOption -Module $module -Data $Data
    $wrong = $module.Problem ? $null : (Get-WrongOption -Module $module -Options $options)
    if ($wrong) { return Show-PodeWebValidation -Name $wrong.Name -Message $wrong.Problem }
    Invoke-NewRun -Name $Name -Options $options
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

#region Making changes

function Get-StepHtml {
    # The three steps of a module that makes changes. $Done is how many are finished.
    param([int]$Done, [int]$Current)
    $steps = @(
        @{ Name = 'Report'; Text = 'Read-only account. Shows what is there now.' }
        @{ Name = 'Preview'; Text = 'Admin account, with -WhatIf. Lists each change.' }
        @{ Name = 'Apply changes'; Text = 'After you approve. Checks each change.' }
    )
    $items = foreach ($number in 1..3) {
        $class = $number -le $Done ? 'fd-done' : ($number -eq $Current ? 'fd-now' : 'fd-later')
        "<li class='$class'$($class -eq 'fd-now' ? " aria-current='step'" : '')><strong>$number. $($steps[$number - 1].Name)$($class -eq 'fd-done' ? ' (done)' : '')</strong><span>$($steps[$number - 1].Text)</span></li>"
    }
    "<ol class='fd-steps'>$(-join $items)</ol>"
}

function Get-RunStepHtml {
    # The steps on the page of one run.
    param([Parameter(Mandatory)]$Run)
    $step = @{ Preview = 2; Applied = 3 }[$Run.Mode] ?? 1
    $finished = $Run.Result -in 'Pass', 'Pass with warnings'
    Get-StepHtml -Done ($finished ? $step : $step - 1) -Current ($finished ? $step + 1 : $step)
}

function New-NextStep {
    # The box with the next step, on the page of the run that was just finished. Older runs have none.
    param([Parameter(Mandatory)]$Run, [Parameter(Mandatory)]$Module)
    $session = Get-SharedItem 'session'
    if ($Run.Result -eq 'Running') { return }
    if ($Run.Mode -eq 'Applied') {
        $title, $text = switch ($Run.Result) {
            'Pass' { 'The changes are finished', 'Each item was read again after its change. The report shows the old value, the new value and the result.' }
            'Pass with warnings' { 'The run is finished, but some items need attention', 'The report shows which items were changed, and which were skipped or not confirmed. Nothing is undone automatically.' }
            default { 'The run stopped', 'Some changes may have been made. Read the log, then run the report again to see what is there now. Nothing is undone automatically.' }
        }
        return New-NextStepBox -Title $title -Text $text -Button (New-PodeWebButton -Name 'Back to the module' -Id 'back-to-module' -Colour Light -Url "/module?value=$($Module.Name)")
    }
    $isPreview = $session.Preview -and $session.Preview.Id -eq $Run.Id
    $isReport = !$isPreview -and $session.Access -eq 'Read' -and $session.Report -and $session.Report.Id -eq $Run.Id
    if (!$isPreview -and !$isReport) { return }

    $check = Get-ModuleCheck $Module
    $problem = Get-ChangeProblem -Module $Module -HashStatus $check
    if ($problem) { return New-NextStepBox -Title 'Changes are not possible' -Text $problem }
    if ($isReport) {
        New-NextStepBox -Title 'Next: preview the changes' -Text 'Read the report first. The preview needs an admin account. It still changes nothing.' -Button (
            New-PodeWebButton -Name 'Sign in to make changes' -Id 'open-change-sign-in' -ScriptBlock { Show-PodeWebModal -Id 'change-sign-in' } | Add-PodeWebClass -Value 'fd-orange'
        )
        New-ChangeSignInDialog -Module $Module
    }
    elseif (!$session.Preview.Changes) { New-NextStepBox -Title 'There is nothing to apply' -Text 'Read the report. Then click Close session at the top.' }
    else {
        New-NextStepBox -Title 'Next: apply the changes' -Text 'Check each planned change in the report. Only the changes in this preview can be applied.' -Button (
            New-PodeWebButton -Name 'Apply changes' -Id 'open-approval' -ScriptBlock { Show-PodeWebModal -Id 'approve' } | Add-PodeWebClass -Value 'fd-orange'
        )
        New-ApprovalDialog -HashStatus $check
    }
}

function New-NextStepBox {
    param([Parameter(Mandatory)][string]$Title, [Parameter(Mandatory)][string]$Text, $Button)
    New-PodeWebContainer -Id 'next-step' -NoBackground -Content @(
        New-PodeWebRaw -Value "<div><strong>$(ConvertTo-SafeHtml $Title)</strong><p>$(ConvertTo-SafeHtml $Text)</p></div>"
        if ($Button) { $Button }
    )
}

function New-ChangeSignInDialog {
    param([Parameter(Mandatory)]$Module)
    $tenant = ConvertTo-SafeHtml (Get-SharedItem 'session').Report.Tenant
    New-PodeWebModal -Name 'Sign in to make changes' -Id 'change-sign-in' -SubmitText 'Sign in to make changes' -CloseText 'Cancel' -Content @(
        New-PodeWebRaw -Value "<p>Use an account that can make changes in <strong>$tenant</strong>. You do not choose the tenant again. A sign-in to any other tenant is refused.</p><p>This replaces your read-only sign-in and works for this module only. Nothing changes until you choose Apply changes.</p>$((Test-ExchangeModule $Module) ? '<p>A second Microsoft window opens for Exchange Online. Use the same account.</p>' : '')$(Get-FactHtml ([ordered]@{ 'Extra access' = @($Module.UpdatePermissions) + @($Module.ExchangeUpdateCommands) -join ', ' }))"
    ) -ScriptBlock { Connect-ForChanges } | Add-PodeWebClass -Value 'fd-risk'
}

function Connect-ForChanges {
    # Signs in again, with the permissions of the module that made the last report. The preview follows after the tenant check.
    $session = Get-SharedItem 'session'
    $config = Get-SharedItem 'config'
    $report = $session.Report
    $module = $report ? (Get-FlightDeckModule -Name $report.Module | Select-Object -First 1) : $null
    if (!$module -or $module.Problem -or $session.Run) { return Reset-PodeWebPage }
    if (Get-ChangeProblem -Module $module -HashStatus (Get-ModuleCheck $module)) { return Reset-PodeWebPage }
    $scopes = @(@($config.ReadPermissions) + $module.ReadPermissions + $module.UpdatePermissions | Sort-Object -Unique)
    $session.Pending = @{ Name = $module.Name; Options = $report.Options }
    Start-TenantSession -Session $session -Scopes $scopes -GraphModule ($config.RequiredModules | Where-Object Name -EQ 'Microsoft.Graph.Authentication') -ChangeModule $module.Name
    Reset-PodeWebPage
}

function New-ApprovalDialog {
    # Lists every change of the preview. The tech types the tenant's domain to approve all of them.
    param([Parameter(Mandatory)]$HashStatus)
    $session = Get-SharedItem 'session'
    $changes = $session.Preview.Changes
    $rows = -join ($changes | ForEach-Object { "<tr><td>$(ConvertTo-SafeHtml $_.Item)</td><td>$(ConvertTo-SafeHtml $_.OldValue)</td><td>$(ConvertTo-SafeHtml $_.NewValue)</td></tr>" })
    $notice = switch ($HashStatus.Status) {
        'Unlisted' { "This script is not in the published list. It may be your own or a colleague's. Approve only if you know what it does." }
        'Unavailable' { 'The published list could not be read, so the files were not compared with GitHub. Approve only if you know that they are correct.' }
    }
    # Pode.Web encodes a display name itself.
    New-PodeWebModal -Name 'Approve changes' -DisplayName "Apply $($changes.Count) change$($changes.Count -eq 1 ? '' : 's') to $($session.TenantName)?" -Id 'approve' -Size Large -AsForm -SubmitText 'Apply changes' -CloseText 'Cancel' -Content @(
        New-PodeWebRaw -Value "$($notice ? "<div class='fd-note fd-update'>$notice</div>" : '')<div class='fd-changes'><table><thead><tr><th scope='col'>Item</th><th scope='col'>Now</th><th scope='col'>After</th></tr></thead><tbody>$rows</tbody></table></div><p>If an item changed after the preview, it is skipped and listed in the report. Nothing is undone automatically.</p>"
        New-PodeWebTextbox -Name 'Approval' -Id 'approval' -DisplayName "Type $($session.Tenant) to approve"
    ) -ScriptBlock { Invoke-ApprovedRun -Approval $WebEvent.Data.Approval } | Add-PodeWebClass -Value 'fd-risk'
}

function Invoke-ApprovedRun {
    # Starts the run that makes the approved changes.
    param([string]$Approval)
    $session = Get-SharedItem 'session'
    Update-TenantSession -Session $session
    # The same lock as in Invoke-NewRun, so that the files checked here are the files that run.
    [Threading.Monitor]::Enter($session.SyncRoot)
    try {
        if ($session.Status -ne 'Connected' -or !$session.Preview) { return Reset-PodeWebPage }
        if ($Approval.Trim() -ne $session.Tenant) { return Show-PodeWebValidation -Name 'Approval' -Message "Type $(ConvertTo-SafeHtml $session.Tenant)" }
        $module = Get-FlightDeckModule -Name $session.ChangeModule | Select-Object -First 1
        try {
            if (!$module -or $module.Problem) { throw 'This module is missing or its config has a problem.' }
            $run = Start-SessionRun -Session $session -Module $module -HashStatus (Get-ModuleCheck $module) -Apply -Approval $Approval
        }
        catch { return Show-PodeWebToast -Title 'Nothing was changed' -Message $_.Exception.Message }
        Move-PodeWebUrl -Url (Get-RunUrl $run.Id)
    }
    finally { [Threading.Monitor]::Exit($session.SyncRoot) }
}

#endregion

#region Updates

function Update-UpdateCheck {
    # Reads the published list again, and compares the installed modules with it.
    $config = Get-SharedItem 'config'
    $published = Get-SharedItem 'published'
    $rows = Get-PublishedHash -Url $config.HashFileUrl
    # If GitHub cannot be reached, the pages keep the list from before.
    if ($rows) { $published.Rows = $rows }
    Update-UpdateState -State (Get-SharedItem 'updates') -PublishedHash $rows -HashFileUrl $config.HashFileUrl
}

function Start-ModuleUpdate {
    # Puts the modules in a queue and returns at once. A Pode task installs them, and the page shows how far it is.
    param([Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Name, [switch]$ReplaceEdited)
    $updates = Get-SharedItem 'updates'
    [Threading.Monitor]::Enter($updates.SyncRoot)
    try {
        if ($updates.Queue) { return Show-PodeWebToast -Title 'Already updating' -Message 'Wait for the current updates to finish.' }
        if (!$Name) { return }
        $updates.Results = @()
        $updates.Queue = @($Name | ForEach-Object { @{ Name = $_; ReplaceEdited = [bool]$ReplaceEdited } })
    }
    finally { [Threading.Monitor]::Exit($updates.SyncRoot) }
    Invoke-PodeTask -Name 'InstallUpdates' | Out-Null
    Reset-PodeWebPage
}

function Invoke-UpdateQueue {
    # Installs one module at a time. If one fails, the others still follow.
    $updates = Get-SharedItem 'updates'
    $config = Get-SharedItem 'config'
    [Threading.Monitor]::Enter($updates.Gate)
    try {
        $rows = Get-PublishedHash -Url $config.HashFileUrl
        foreach ($item in $updates.Queue) {
            $updates.Results = @($updates.Results) + (Install-PublishedModule -Name $item.Name -Session (Get-SharedItem 'session') -PublishedHash $rows -HashFileUrl $config.HashFileUrl -ReplaceEdited:$item.ReplaceEdited)
            # The last one stays in the queue until the list on the page is new.
            if ($updates.Queue.Count -gt 1) { $updates.Queue = @($updates.Queue | Select-Object -Skip 1) }
        }
        if ($rows) {
            (Get-SharedItem 'published').Rows = $rows
            Update-UpdateState -State $updates -PublishedHash $rows -HashFileUrl $config.HashFileUrl
        }
    }
    finally {
        $updates.Queue = @()
        [Threading.Monitor]::Exit($updates.Gate)
    }
}

function Get-DeckTitle {
    $titles = @{}
    Get-FlightDeck | ForEach-Object { $titles[$_.Id] = $_.Title }
    $titles
}

function Get-ReadyUpdate {
    # The names of the modules that Update all installs.
    , [string[]]@((Get-SharedItem 'updates').Updates | Where-Object { !$_.Blocked } | ForEach-Object Name)
}

function Get-EditedUpdate {
    # The modules with an update that were edited on this PC, each with the files that differ.
    $edited = @{}
    foreach ($item in (Get-SharedItem 'updates').Updates) {
        $check = Get-ModuleCheck (Get-FlightDeckModule -Name $item.Name)
        if ($check.Status -eq 'Changed') { $edited[$item.Name] = @($check.Files | ForEach-Object { "$($item.Name)/$_" }) }
    }
    $edited
}

function Get-QueueLabel {
    # The text on a module's button: its action, or Waiting or Updating while the queue runs.
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Action, [AllowEmptyCollection()][object[]]$Queue)
    if (!$Queue -or $Name -notin $Queue.Name) { return $Action }
    if ($Queue[0].Name -ne $Name) { return 'Waiting' }
    $Action -eq 'Install' ? 'Installing' : 'Updating'
}

function Get-UpdateNoteHtml {
    # What the tech must know before the update: edits, new permissions, or why it cannot be installed.
    param([Parameter(Mandatory)]$Item, [bool]$Edited)
    if ($Edited) { "<p class='fd-warn'>Edited on this PC. Updating replaces the edits and keeps a copy.</p>" }
    if ($Item.NewPermissions) { "<p class='fd-warn'>Needs more permissions: $(ConvertTo-SafeHtml ($Item.NewPermissions -join ', ')). An admin may have to approve them in each tenant. Sign in again after you install it.</p>" }
    if ($Item.NewExchange) { "<p class='fd-warn'>Reads from Exchange Online with: $(ConvertTo-SafeHtml ($Item.NewExchange -join ', ')). It needs the ExchangeOnlineManagement PowerShell module, and one more sign-in in each session.</p>" }
    if ($Item.Blocked) { "<p class='fd-warn'>$(ConvertTo-SafeHtml $Item.Blocked)</p>" }
}

function Get-UpdateResultHtml {
    # What happened to each module. Failures come first.
    param([AllowEmptyCollection()][object[]]$Result)
    foreach ($group in $Result | Group-Object Succeeded | Sort-Object Name) {
        # One module is a sentence, and more are a list.
        $lines = @($group.Group | ForEach-Object { "<strong>$(ConvertTo-SafeHtml $_.Title)</strong>: $(ConvertTo-SafeHtml $_.Message)" })
        $lines = $lines.Count -eq 1 ? "<p>$lines</p>" : "<ul>$(-join ($lines | ForEach-Object { "<li>$_</li>" }))</ul>"
        if ($group.Name -eq 'True') { "<div class='fd-note fd-verified fd-results' role='status'>$lines</div>" }
        else { "<div class='fd-note fd-changed fd-results' role='alert'><p><strong>$($group.Count) $($group.Count -eq 1 ? 'module was' : 'modules were') not installed.</strong></p>$lines</div>" }
    }
}

function New-SavedCopyButton {
    # Opens the folder with the edited version that an update replaced. The path comes from Flight Deck, never from the browser.
    param([Parameter(Mandatory)]$Result, [switch]$ShowTitle)
    New-PodeWebButton -Name 'Open saved copy' -DisplayName ($ShowTitle ? "Open saved copy of $($Result.Title)" : 'Open saved copy') -Id "open-copy-$($Result.Name)" -Colour Light -ArgumentList $Result.Name -ScriptBlock {
        param($Name)
        $folder = ((Get-SharedItem 'updates').Results | Where-Object { $_.Name -eq $Name -and $_.SavedCopy } | Select-Object -First 1).SavedCopy
        if (!$folder -or !(Test-Path $folder -PathType Container)) { return Show-PodeWebToast -Title 'Not found' -Message 'The saved copy is not in the .updates/edited folder any more.' }
        try { Invoke-Item $folder -ErrorAction Stop } catch { Show-PodeWebToast -Title 'Could not open the folder' -Message $folder }
    }
}

function New-WhatsNewButton {
    # Shows what changed before the tech installs it. The text is encoded, because it comes from the internet.
    param([Parameter(Mandatory)][string]$Name)
    New-PodeWebButton -Name "What's new" -Id "news-$Name" -Colour Light -ArgumentList $Name -ScriptBlock {
        param($Name)
        $updates = Get-SharedItem 'updates'
        $item = @($updates.Updates) + @($updates.NewModules) | Where-Object Name -EQ $Name | Select-Object -First 1
        if (!$item) { return Reset-PodeWebPage }
        $text = Get-PublishedChangelog -Name $Name -Installed $item.Installed -PublishedHash (Get-SharedItem 'published').Rows -HashFileUrl (Get-SharedItem 'config').HashFileUrl
        Update-PodeWebText -Id 'whats-new-title' -Value "$($item.Title) $($item.Available)$($item.Installed ? ". You have $($item.Installed)." : '')"
        Update-PodeWebCodeBlock -Id 'whats-new-text' -Value $text
        Show-PodeWebModal -Id 'whats-new'
    } | Add-PodeWebClass -Value 'fd-link'
}

function New-WhatsNewDialog {
    New-PodeWebModal -Name "What's new" -Id 'whats-new' -Size Large -CloseText 'Close' -Content @(
        New-PodeWebText -Id 'whats-new-title' -Value ' ' -Style Bold
        New-PodeWebCodeBlock -Id 'whats-new-text' -Value ' ' -NoHighlight
    )
}

function New-EditedModuleDialog {
    # Asks before edits are replaced. Without a name, it is for Update all.
    param([Parameter(Mandatory)][string]$Id, [string]$Name, [Parameter(Mandatory)][string[]]$Files)
    New-PodeWebModal -Name 'Replace your edited module?' -Id $Id -SubmitText ($Name ? 'Replace and update' : 'Update all') -CloseText 'Cancel' -ArgumentList $Name -Content @(
        New-PodeWebRaw -Value "<p>These files were edited on this PC. Updating replaces them with the published version. Your version is kept in the .updates/edited folder.</p><pre class='fd-code'>$(ConvertTo-SafeHtml ($Files -join "`n"))</pre>"
    ) -ScriptBlock {
        param($Name)
        Hide-PodeWebModal
        Start-ModuleUpdate -Name ($Name ? $Name : (Get-ReadyUpdate)) -ReplaceEdited
    } | Add-PodeWebClass -Value 'fd-risk'
}

function Get-CoreUpdateHtml {
    # Flight Deck does not replace its own core. It says how to get the new one.
    param([Parameter(Mandatory)][string]$Version, [Parameter(Mandatory)][string]$Installed)
    $steps = (Test-Path (Join-Path (Split-Path (Split-Path $PSScriptRoot)) '.git')) ?
        'Close Flight Deck, run <code>git pull</code> in its folder, then start it again.' :
        'Close Flight Deck and get the new copy from GitHub. The steps are in <code>core/README.md</code>, under Get a newer core.'
    "<div class='fd-note fd-update'><strong>Core $(ConvertTo-SafeHtml $Version) is available.</strong> You have $(ConvertTo-SafeHtml $Installed). $steps</div>"
}

#endregion

#region Small elements

function New-ResultBadge {
    param([string]$Result)
    New-PodeWebBadge -Value $Result -Colour (@{ Pass = 'Green'; 'Pass with warnings' = 'Yellow'; Fail = 'Red' }[$Result] ?? 'Blue')
}

function Test-SignInWait {
    # True while a run waits for the tech in the Microsoft window for Exchange Online. That line is then the last one in its log.
    param([AllowNull()][AllowEmptyString()][string]$Log)
    ($Log -split '\r?\n')[-1] -match '^\S+ Info +Signing in to Exchange Online as '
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

function Get-ModuleTextHtml {
    # The top of the module page: the short Description, with the full Details behind Show details. No link if Details adds nothing.
    param([Parameter(Mandatory)]$Module)
    "<p class='fd-lead'>$(ConvertTo-SafeHtml $Module.Description)</p>"
    $details = "$($Module.Details)".Trim()
    if (!$details -or $details -eq "$($Module.Description)".Trim()) { return }
    "<details class='fd-details'><summary><span class='fd-show'>Show details</span><span class='fd-hide'>Hide details</span></summary><p>$((ConvertTo-SafeHtml $details) -replace '\r?\n', '<br>')</p></details>"
}

function Get-ModuleFact {
    # The facts next to Run report: what the module can read and change, and where.
    param([Parameter(Mandatory)]$Module)
    $facts = [ordered]@{ Version = $Module.Version; Mode = $Module.Mode -eq 'Update' ? 'Can make changes, after you approve' : 'Report only' }
    $read = @($Module.ReadPermissions | Where-Object { $_ }) -join ', '
    if ($read -or !(Test-ExchangeModule $Module)) { $facts['Read access'] = $read }
    if ($Module.UpdatePermissions) { $facts['Update access'] = $Module.UpdatePermissions -join ', ' }
    if ($Module.ExchangeReadCommands) { $facts['Exchange Online, read'] = $Module.ExchangeReadCommands -join ', ' }
    if ($Module.ExchangeUpdateCommands) { $facts['Exchange Online, change'] = $Module.ExchangeUpdateCommands -join ', ' }
    $facts['Script'] = Split-Path $Module.Script -Leaf
    $facts
}

function Get-FactHtml {
    param([Collections.Specialized.OrderedDictionary]$Facts)
    "<dl class='fd-facts'>$(-join ($Facts.GetEnumerator() | ForEach-Object { "<div><dt>$(ConvertTo-SafeHtml $_.Key)</dt><dd>$(ConvertTo-SafeHtml $_.Value)</dd></div>" }))</dl>"
}

#endregion

Export-ModuleMember -Function *
