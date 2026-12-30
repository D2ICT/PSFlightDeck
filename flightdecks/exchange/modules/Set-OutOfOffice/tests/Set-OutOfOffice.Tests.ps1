# Tests for Set-OutOfOffice. Everything from the tenant is replaced with invented data, so nothing connects.
# Run ../Invoke-Tests.ps1 to run them.

BeforeAll {
    $modulePath = Split-Path $PSScriptRoot
    $root = Split-Path (Split-Path (Split-Path (Split-Path $modulePath)))
    Import-Module (Join-Path $root 'core/FlightDeck.psm1') -Force
    $script = Join-Path $modulePath 'Set-OutOfOffice.ps1'
    $paths = @{ LogPath = (Join-Path $TestDrive 'log.txt'); ReportPath = (Join-Path $TestDrive 'report.html') }

    # Records any direct call to Graph.
    function Invoke-MgGraphRequest { param($Method, $Uri, $Body, $OutputType) }
    Mock Invoke-MgGraphRequest { }
    # The check after a change waits for Microsoft. A test does not need to.
    Mock Start-Sleep -ModuleName FlightDeck { }
    # The commands of Exchange Online, with the parameters that the module uses.
    function Get-Mailbox { [CmdletBinding()] param($Identity) }
    function Get-MailboxAutoReplyConfiguration { [CmdletBinding()] param($Identity) }
    function Set-MailboxAutoReplyConfiguration { [CmdletBinding(SupportsShouldProcess)] param($Identity, $AutoReplyState, [datetime]$StartTime, [datetime]$EndTime, $InternalMessage, $ExternalAudience, $ExternalMessage) }
    Mock Get-Mailbox { [pscustomobject]@{ Guid = [guid]'11111111-1111-1111-1111-111111111111'; DisplayName = 'Kim'; UserPrincipalName = 'kim@contoso.com'; RecipientTypeDetails = 'UserMailbox' } }
    Mock Get-MailboxAutoReplyConfiguration { $fake.Reply.PSObject.Copy() }
    # The invented mailbox keeps the settings in memory only, and wraps each message like Exchange Online does.
    Mock Set-MailboxAutoReplyConfiguration {
        $fake.Reply.AutoReplyState = $AutoReplyState
        $fake.Reply.StartTime = [datetime]::SpecifyKind($StartTime.ToUniversalTime(), 'Unspecified')
        $fake.Reply.EndTime = [datetime]::SpecifyKind($EndTime.ToUniversalTime(), 'Unspecified')
        $fake.Reply.ExternalAudience = $ExternalAudience
        $fake.Reply.InternalMessage = $InternalMessage -replace '<body>', "<body>`r`n" -replace '</body>', "`r`n</body>"
        if ($null -ne $ExternalMessage) { $fake.Reply.ExternalMessage = $ExternalMessage }
    }
    # Times are relative to now, so the results do not change with time. Noon is never in the hour when the clocks change.
    $day = [datetime]::Today.AddDays(10).AddHours(12)
    $run = @{ Tenant = 'contoso.com'; UserSignInName = 'kim@contoso.com'; InternalMessage = 'I am away. Ask Sam & Alex.'; ExternalMessage = "I'm away until Monday."; StartTime = $day.ToString('yyyy-MM-dd HH:mm'); EndTime = $day.AddDays(7).ToString('yyyy-MM-dd HH:mm') } + $paths
    $noExternal = $run.Clone()
    $noExternal.ExternalMessage = ''
    function Get-Rule { param($Name) (Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')).Parameters | Where-Object Name -EQ $Name }
    Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1 | ForEach-Object { . $_.FullName }
}

Describe 'Set-OutOfOffice: rules' {
    It 'has a valid config and no reports or logs folder' { Test-ModuleConfig -Config (Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')) -ModulePath $modulePath | Should -BeNullOrEmpty }
    It 'contains no email address or domain except contoso.com' {
        Get-ChildItem $modulePath -File -Recurse | ForEach-Object { Find-TenantDetail -Text (Get-Content $_.FullName -Raw) } | Should -BeNullOrEmpty
    }
    It 'uses LF line endings' {
        (Get-ChildItem $modulePath -File -Recurse | Where-Object { [IO.File]::ReadAllText($_.FullName).Contains("`r`n") }).Name | Should -BeNullOrEmpty -Because 'the module cannot be published with CRLF line endings'
    }
    It 'uses no other module' {
        $code = (@(Get-Item $script) + @(Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1) | Get-Content -Raw) -join "`n"
        $code | Should -Not -Match 'flightdecks|modules[\\/]|\.\.[\\/]'
    }
    It 'is finished when it is no longer a draft' {
        if ((Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')).Draft) { return }
        $code = (@(Get-Item $script) + @(Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1) | Get-Content -Raw) -join "`n"
        $code | Should -Not -Match 'usesSampleData = \$true|Example item|Sample (User|Group)|Write here'
        $code + (Get-Content $PSCommandPath -Raw) | Should -Not -Match '(?m)^\s*# EDIT' -Because 'each EDIT comment is a step that is still open'
        $readme = Get-Content (Join-Path $modulePath 'README.md') -Raw
        $config = Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')
        foreach ($permission in @($config.ReadPermissions) + @($config.UpdatePermissions) + @($config.ExchangeReadCommands) + @($config.ExchangeUpdateCommands) | Where-Object { $_ }) { $readme | Should -Match ([regex]::Escape($permission)) -Because 'README.md must list every permission and command' }
        Get-Content (Join-Path $modulePath 'CHANGELOG.md') -Raw | Should -Match "(?m)^## $([regex]::Escape($config.Version))\s*$" -Because 'CHANGELOG.md must have an entry for the version in config.psd1'
    }
    It 'checks what the tech can type in each text option' {
        $config = Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')
        if ($config.Draft) { return }
        foreach ($option in $config.Parameters | Where-Object Type -EQ 'Text') {
            [bool]($option.Choices -or $option.Pattern) | Should -BeTrue -Because "the option $($option.Name) needs Choices, or a Pattern and a Hint"
            Test-OptionValue -Option $option -Value "x'; `$(y) | <z>" | Should -Not -BeNullOrEmpty -Because "the Pattern of $($option.Name) must not allow every text"
        }
    }
    It 'refuses to start outside Flight Deck' { { & $script -WhatIf } | Should -Throw '*not started by Flight Deck*' }
    It 'uses ShouldProcess' {
        $code = (@(Get-Item $script) + @(Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1) | Get-Content -Raw) -join "`n"
        $code | Should -Match 'SupportsShouldProcess'
        $code | Should -Match '\.ShouldProcess\('
    }
    It 'follows the approved list of changes' {
        $code = Get-Content $script -Raw
        foreach ($part in 'Add-FlightDeckChange', 'Get-FlightDeckMissingChange', "result -eq 'Approved' -and") { $code | Should -Match $part }
        (Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')).MinimumCoreVersion | Should -Not -BeNullOrEmpty
    }
    It 'uses only the Exchange Online commands in its config, and does not sign in or out' {
        $config = Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')
        $commands = @($config.ExchangeReadCommands) + @($config.ExchangeUpdateCommands)
        $code = (@(Get-Item $script) + @(Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1) | Get-Content -Raw) -join "`n"
        foreach ($command in $commands) { $code | Should -Match "$command (-Identity|@)" }
        $code | Should -Not -Match '(Connect|Disconnect)-|-Filter\b'
        # Every other Get-, Set-, New- or Remove- command is the module's own function, or comes from Flight Deck or PowerShell.
        $own = (Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1).BaseName
        [regex]::Matches($code, '\b(Get|Set|New|Remove|Add)-[A-Z]\w+').Value | Where-Object { $_ -notin $own -and $_ -notin $commands -and $_ -notlike '*-FlightDeck*' -and $_ -ne 'Get-Command' } | Should -BeNullOrEmpty
    }
}

Describe 'Set-OutOfOffice: runs' {
    BeforeEach {
        Clear-FlightDeckFailedItem
        Clear-FlightDeckChange
        Remove-Item $paths.ReportPath, $paths.LogPath -ErrorAction Ignore
        # The dates of a reply that is off mean nothing. The real command gives other ones each time.
        $fake = @{ Reply = [pscustomobject]@{ AutoReplyState = 'Disabled'; StartTime = [datetime]::UtcNow; EndTime = [datetime]::UtcNow.AddDays(1); ExternalAudience = 'All'; InternalMessage = '<html><body><p>Old &amp; <b>bold</b></p></body></html>'; ExternalMessage = '' } }
    }
    It 'shows the old and new settings, and changes nothing under -WhatIf' {
        & $script @run -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match 'The automatic reply of Kim \(kim@contoso.com\) would be set'
        $html | Should -Match 'Nothing was changed\.'
        $html | Should -Match '<td[^>]*>Automatic reply</td><td[^>]*>Off</td><td[^>]*>On between two dates</td><td[^>]*>Would change</td>'
        $html | Should -Match "<td[^>]*>Start</td><td[^>]*>Not used</td><td[^>]*>$([regex]::Escape($run.StartTime)) \(UTC[^<]+\)</td>"
        $html | Should -Match '<td[^>]*>Internal message</td><td[^>]*>Old &amp; bold</td><td[^>]*>I am away\. Ask Sam &amp; Alex\.</td>'
        $html | Should -Match '<td[^>]*>External senders</td><td[^>]*>All external senders</td><td[^>]*>All external senders</td><td[^>]*>No change needed</td>'
        $html | Should -Match '<dt>Settings that differ</dt><dd>5</dd>'
        Should -Invoke Set-MailboxAutoReplyConfiguration -Times 0 -Exactly
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly
        $log = Get-Content $paths.LogPath -Raw
        $log | Should -Match 'Preview: Kim \(kim@contoso.com\)\. Current value: Automatic reply: Off;.*Internal message: Old & bold;.*New value: Automatic reply: On between two dates'
        $log | Should -Match 'Preview finished\. Mailboxes to change: 1'
    }
    It 'reads the settings of the found mailbox only' {
        & $script @run -WhatIf
        Should -Invoke Get-MailboxAutoReplyConfiguration -Times 1 -Exactly -ParameterFilter { $Identity -eq '11111111-1111-1111-1111-111111111111' }
    }
    It 'changes nothing without an approved preview' {
        & $script @run -Confirm:$false
        Clear-FlightDeckChange
        Approve-FlightDeckChange -Change @()
        & $script @run -Confirm:$false
        Should -Invoke Set-MailboxAutoReplyConfiguration -Times 0 -Exactly
        Get-Content $paths.ReportPath -Raw | Should -Match 'was not changed'
    }
    It 'previews, changes, then confirms the reply' {
        & $script @run -WhatIf
        # The meaningless dates of a reply that is off can change after the preview.
        $fake.Reply.StartTime = [datetime]::UtcNow.AddHours(3)
        Approve-FlightDeckChange
        & $script @run -Confirm:$false
        Should -Invoke Set-MailboxAutoReplyConfiguration -Times 1 -Exactly -ParameterFilter {
            $Identity -eq '11111111-1111-1111-1111-111111111111' -and $AutoReplyState -eq 'Scheduled' -and $ExternalAudience -eq 'All' -and
            $StartTime.Kind -eq 'Utc' -and $StartTime -eq $day.ToUniversalTime() -and $EndTime -eq $day.AddDays(7).ToUniversalTime() -and
            $InternalMessage -ceq '<html><body>I am away. Ask Sam &amp; Alex.</body></html>' -and $ExternalMessage -ceq '<html><body>I&#39;m away until Monday.</body></html>'
        }
        Get-Content $paths.LogPath -Raw | Should -Match '(?s)Preview: Kim.*Approved: Kim.*Changed: Kim.*Confirmed: Kim.*On between two dates'
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match 'is set and confirmed'
        $html | Should -Match '<td[^>]*>Changed and confirmed</td>'
        @(Get-FlightDeckFailedItem).Count | Should -Be 0
    }
    It 'needs no change when the reply is already set this way' {
        & $script @run -WhatIf
        Approve-FlightDeckChange
        & $script @run -Confirm:$false
        Clear-FlightDeckChange
        & $script @run -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match 'is already set this way'
        $html | Should -Match '<dt>Settings that differ</dt><dd>0</dd>'
        @(Get-FlightDeckPlannedChange).Count | Should -Be 0
    }
    It 'sends no reply to external senders without an external message, and keeps the old one' {
        $fake.Reply.ExternalMessage = '<html><body>Old external</body></html>'
        & $script @noExternal -WhatIf
        Get-Content $paths.ReportPath -Raw | Should -Match '<td[^>]*>External message</td><td[^>]*>Old external</td><td[^>]*>Not sent\. Saved text: Old external</td>'
        Approve-FlightDeckChange
        & $script @noExternal -Confirm:$false
        Should -Invoke Set-MailboxAutoReplyConfiguration -Times 1 -Exactly -ParameterFilter { $ExternalAudience -eq 'None' -and $null -eq $ExternalMessage }
        $fake.Reply.ExternalMessage | Should -Match 'Old external'
        Get-Content $paths.ReportPath -Raw | Should -Match 'is set and confirmed'
    }
    It 'skips the change when someone changed the reply after the preview' {
        & $script @run -WhatIf
        $fake.Reply.InternalMessage = 'Someone else typed this'
        Approve-FlightDeckChange
        & $script @run -Confirm:$false
        Should -Invoke Set-MailboxAutoReplyConfiguration -Times 0 -Exactly
        @(Get-FlightDeckFailedItem).Count | Should -Be 1
        Get-Content $paths.ReportPath -Raw | Should -Match '<td[^>]*>Skipped: changed after the preview</td>'
    }
    It 'skips the change when someone already set the same reply after the preview' {
        & $script @run -WhatIf
        $fake.Reply = [pscustomobject]@{ AutoReplyState = 'Scheduled'; StartTime = $day.ToUniversalTime(); EndTime = $day.AddDays(7).ToUniversalTime(); ExternalAudience = 'All'; InternalMessage = $run.InternalMessage; ExternalMessage = $run.ExternalMessage }
        Approve-FlightDeckChange
        & $script @run -Confirm:$false
        Should -Invoke Set-MailboxAutoReplyConfiguration -Times 0 -Exactly
        @(Get-FlightDeckFailedItem).Count | Should -Be 1
    }
    It 'stops and saves the report when Exchange Online keeps another time' {
        # This is what a mistake with the time zone would look like.
        Mock Set-MailboxAutoReplyConfiguration { $fake.Reply = [pscustomobject]@{ AutoReplyState = 'Scheduled'; StartTime = $StartTime.AddHours(13); EndTime = $EndTime.AddHours(13); ExternalAudience = 'All'; InternalMessage = $InternalMessage; ExternalMessage = $ExternalMessage } }
        & $script @run -WhatIf
        Approve-FlightDeckChange
        { & $script @run -Confirm:$false } | Should -Throw '*it is not confirmed*'
        Get-Content $paths.ReportPath -Raw | Should -Match '<td[^>]*>Not confirmed</td>'
        @(Get-FlightDeckFailedItem).Count | Should -Be 1
    }
    It 'stops and saves the report when Exchange Online refuses the change' {
        Mock Set-MailboxAutoReplyConfiguration { throw 'Access denied.' }
        & $script @run -WhatIf
        Approve-FlightDeckChange
        { & $script @run -Confirm:$false } | Should -Throw 'The change to the automatic reply failed.*'
        Get-Content $paths.ReportPath -Raw | Should -Match 'Access denied\.'
        Get-Content $paths.LogPath -Raw | Should -Not -Match 'Changed: '
    }
    It 'stops before it reads anything when <Name> is wrong' -ForEach @(
        @{ Name = 'the sign-in name'; Change = @{ UserSignInName = '' }; Message = 'No sign-in name was typed.*' }
        @{ Name = 'the internal message'; Change = @{ InternalMessage = '  ' }; Message = 'The message for people inside the organisation is empty.*' }
        @{ Name = 'the date'; Change = @{ StartTime = '2027-02-30 08:00' }; Message = "Start '2027-02-30 08:00' is not a real date and time.*" }
        @{ Name = 'the order'; Change = @{ StartTime = '2090-01-02 08:00'; EndTime = '2090-01-01 08:00' }; Message = 'The end is not after the start.*' }
        @{ Name = 'the length'; Change = @{ StartTime = '2090-01-02 08:00'; EndTime = '2090-01-02 08:00' }; Message = 'The end is not after the start.*' }
        @{ Name = 'the end'; Change = @{ StartTime = '2020-01-01 08:00'; EndTime = '2020-01-02 08:00' }; Message = 'The end is in the past*' }
    ) {
        $wrong = $run.Clone()
        foreach ($key in $Change.Keys) { $wrong[$key] = $Change[$key] }
        { & $script @wrong -WhatIf } | Should -Throw $Message
        Should -Invoke Get-Mailbox -Times 0 -Exactly
    }
    It 'stops when no mailbox has the sign-in name' {
        Mock Get-Mailbox { throw "The operation couldn't be performed because object 'kim@contoso.com' couldn't be found." }
        { & $script @run -WhatIf } | Should -Throw "No mailbox has the sign-in name 'kim@contoso.com'.*"
        # Found by an alias, so it is a mailbox with another sign-in name.
        Mock Get-Mailbox { [pscustomobject]@{ Guid = [guid]::NewGuid(); DisplayName = 'Sam'; UserPrincipalName = 'sam@contoso.com' } }
        { & $script @run -WhatIf } | Should -Throw 'No mailbox has the sign-in name*'
        # Without an ID, the next command would read every mailbox.
        Mock Get-Mailbox { [pscustomobject]@{ Guid = $null; DisplayName = 'Kim'; UserPrincipalName = 'kim@contoso.com' } }
        { & $script @run -WhatIf } | Should -Throw 'No mailbox has the sign-in name*'
        Should -Invoke Get-MailboxAutoReplyConfiguration -Times 0 -Exactly
    }
    It 'does not hide another error from Exchange Online' {
        Mock Get-Mailbox { throw 'The service is busy.' }
        { & $script @run -WhatIf } | Should -Throw 'The service is busy.'
    }
    It 'stops when the current reply cannot be read' {
        $fake.Reply.AutoReplyState = $null
        { & $script @run -WhatIf } | Should -Throw 'The current automatic reply could not be read completely.*'
        Mock Get-MailboxAutoReplyConfiguration { $fake.Reply; $fake.Reply }
        { & $script @run -WhatIf } | Should -Throw 'Exchange Online gave 2 results for one mailbox.*'
    }
}

Describe 'Set-OutOfOffice: times, messages and options' {
    It 'reads and shows a time in the time zone, in summer and winter' {
        $zone = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific/Auckland')
        $summer = ConvertFrom-LocalTime -Text '2027-01-15 08:00' -Name 'Start' -TimeZone $zone
        $summer.ToString('o') | Should -Be '2027-01-14T19:00:00.0000000Z'
        Format-LocalTime $summer -TimeZone $zone | Should -Be '2027-01-15 08:00 (UTC+13:00)'
        $winter = ConvertFrom-LocalTime -Text '2027-07-15 08:00' -Name 'Start' -TimeZone $zone
        $winter.ToString('o') | Should -Be '2027-07-14T20:00:00.0000000Z'
        Format-LocalTime $winter -TimeZone $zone | Should -Be '2027-07-15 08:00 (UTC+12:00)'
        Format-LocalTime $null | Should -Be 'Not used'
    }
    It 'refuses the hour when the clocks change' {
        $zone = [TimeZoneInfo]::FindSystemTimeZoneById('Pacific/Auckland')
        foreach ($text in '2027-09-26 02:30', '2027-04-04 02:30') { { ConvertFrom-LocalTime -Text $text -Name 'End' -TimeZone $zone } | Should -Throw "End '$text' is in the hour when the clocks change*" }
    }
    It 'reads a time without a time zone from Exchange Online as UTC' {
        (ConvertTo-UtcDate ([datetime]::new(2027, 1, 2, 3, 4, 0))).ToString('o') | Should -Be '2027-01-02T03:04:00.0000000Z'
        (ConvertTo-UtcDate '2027-01-02T03:04:00').ToString('o') | Should -Be '2027-01-02T03:04:00.0000000Z'
        ConvertTo-UtcDate $null | Should -BeNullOrEmpty
    }
    It 'gives only the words of a message' {
        ConvertTo-PlainText "<html><head><style>p { color: red }</style></head>`r`n<body><!-- note --><p>One<br>two</p><p>A &lt; <b>B</b>&nbsp;&amp; C</p></body></html>" | Should -Be 'One two A < B & C'
        ConvertTo-PlainText 'Plain text' | Should -Be 'Plain text'
        ConvertTo-PlainText '' | Should -Be ''
    }
    It 'tests each setting' {
        $wanted = [pscustomobject]@{ state = 'Scheduled'; start = $day; end = $day.AddDays(1); internalMessage = 'In'; audience = 'All'; externalMessage = 'Out' }
        Test-ModuleItem -Item $wanted.PSObject.Copy() -Wanted $wanted | Should -BeTrue
        foreach ($change in @{ state = 'Enabled' }, @{ start = $day.AddMinutes(1) }, @{ end = $day.AddDays(2) }, @{ internalMessage = 'in' }, @{ audience = 'Known' }, @{ externalMessage = 'Other' }) {
            $item = $wanted | Select-Object * | Add-Member -NotePropertyMembers $change -Force -PassThru
            Test-ModuleItem -Item $item -Wanted $wanted | Should -BeFalse -Because "$($change.Keys) is different"
        }
        foreach ($change in @{ state = '' }, @{ audience = 'New' }, @{ end = $null }) {
            $item = $wanted | Select-Object * | Add-Member -NotePropertyMembers $change -Force -PassThru
            $null -eq (Test-ModuleItem -Item $item -Wanted $wanted) | Should -BeTrue
        }
    }
    It 'accepts only a full sign-in name' {
        $rule = Get-Rule 'UserSignInName'
        foreach ($text in 'kim@contoso.com', "pat.o'hara@mail.contoso.com") { Test-OptionValue -Option $rule -Value $text | Should -BeNullOrEmpty }
        foreach ($text in '', 'kim', '*', '*@contoso.com', 'kim@contoso.com,sam@contoso.com') { Test-OptionValue -Option $rule -Value $text | Should -Be $rule.Hint }
    }
    It 'accepts a normal message as <_>, and refuses code' -ForEach 'InternalMessage', 'ExternalMessage' {
        $rule = Get-Rule $_
        foreach ($text in "I'm away until 5/1. Call +64 4 555 0100 (9:00-17:00), or email sam@contoso.com!", 'Kia ora, kei te wātea ahau. Übermorgen zurück.', "I$([char]0x2019)m away $([char]0x2013) back soon", ('x' * 1000)) { Test-OptionValue -Option $rule -Value $text | Should -BeNullOrEmpty }
        foreach ($text in ' ', '...', '<b>Away</b>', '$(Get-Mailbox)', 'a | b') { Test-OptionValue -Option $rule -Value $text | Should -Be $rule.Hint }
    }
    It 'needs an internal message, but not an external one' {
        Test-OptionValue -Option (Get-Rule 'InternalMessage') -Value '' | Should -Not -BeNullOrEmpty
        Test-OptionValue -Option (Get-Rule 'ExternalMessage') -Value '' | Should -BeNullOrEmpty
    }
    It 'accepts only a date and time as <_>' -ForEach 'StartTime', 'EndTime' {
        $rule = Get-Rule $_
        Test-OptionValue -Option $rule -Value '2027-01-15 08:00' | Should -BeNullOrEmpty
        foreach ($text in '', '2027-01-15', '15/01/2027 08:00', '2027-13-01 08:00', '2027-01-15 24:00', '2027-01-15 8:00') { Test-OptionValue -Option $rule -Value $text | Should -Be $rule.Hint }
    }
}
