# Tests for Get-EmailTrace. Everything from the tenant is replaced with invented data, so nothing connects.
# Run ../Invoke-Tests.ps1 to run them.

BeforeAll {
    $modulePath = Split-Path $PSScriptRoot
    $root = Split-Path (Split-Path (Split-Path (Split-Path $modulePath)))
    Import-Module (Join-Path $root 'core/FlightDeck.psm1') -Force
    $script = Join-Path $modulePath 'Get-EmailTrace.ps1'
    $paths = @{ LogPath = (Join-Path $TestDrive 'log.txt'); ReportPath = (Join-Path $TestDrive 'report.html') }

    # Records any direct call to Graph.
    function Invoke-MgGraphRequest { param($Method, $Uri, $Body, $OutputType) }
    Mock Invoke-MgGraphRequest { }
    # The command of Exchange Online, with the parameters that the module uses.
    function Get-MessageTraceV2 { [CmdletBinding()] param($StartDate, $EndDate, $ResultSize, $SenderAddress, $RecipientAddress, $Subject, $SubjectFilterType) }
    # Invented messages. Times are relative to now, so the results do not change with time.
    function New-Message {
        param($Recipient, $Status = 'Delivered', $HoursAgo = 1)
        [pscustomobject]@{
            Received         = [datetime]::UtcNow.AddHours(-$HoursAgo)
            SenderAddress    = 'alex@contoso.com'
            RecipientAddress = "$($Recipient.ToLower())@contoso.com"
            Subject          = "For $Recipient <b>"
            Status           = $Status
            MessageId        = "<$Recipient@contoso.com>"
        }
    }
    Mock Get-MessageTraceV2 {
        New-Message -Recipient 'Kim' -HoursAgo 30
        New-Message -Recipient 'Sam' -Status 'Failed' -HoursAgo 2
        New-Message -Recipient 'Lee' -Status 'Quarantined' -HoursAgo 3
        New-Message -Recipient 'Pat' -Status 'FilteredAsSpam' -HoursAgo 4
        New-Message -Recipient 'Jo' -Status 'Pending' -HoursAgo 1
        New-Message -Recipient 'Team' -Status 'Expanded' -HoursAgo 5
    }
    $search = @{ Tenant = 'contoso.com'; SenderAddress = 'alex@contoso.com' }
    function Get-Rule { param($Name) (Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')).Parameters | Where-Object Name -EQ $Name }
}

Describe 'Get-EmailTrace: rules' {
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
        foreach ($permission in @($config.ReadPermissions) + @($config.UpdatePermissions) + @($config.ExchangeReadCommands) | Where-Object { $_ }) { $readme | Should -Match ([regex]::Escape($permission)) -Because 'README.md must list every permission and command' }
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
    It 'contains no command that changes the tenant' {
        $code = (@(Get-Item $script) + @(Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1) | Get-Content -Raw) -join "`n"
        $code | Should -Not -Match "-Method\s+['`"]?(POST|PATCH|PUT|DELETE)|(New|Set|Update|Remove|Add)-(Mg|EXO|Mailbox)"
    }
    It 'uses only the Exchange Online commands in its config, and does not sign in or out' {
        $commands = (Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')).ExchangeReadCommands
        $code = (@(Get-Item $script) + @(Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1) | Get-Content -Raw) -join "`n"
        foreach ($command in $commands) { $code | Should -Match "$command @" }
        $code | Should -Not -Match '(Connect|Disconnect)-|-Filter\b'
        # Every other Get- command in the module is its own function, or comes from Flight Deck or PowerShell.
        $own = (Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1).BaseName
        [regex]::Matches($code, '\bGet-\w+').Value | Where-Object { $_ -notin $own -and $_ -notin $commands -and $_ -notin 'Get-Command', 'Get-EmailTrace' } | Should -BeNullOrEmpty
    }
}

Describe 'Get-EmailTrace: runs' {
    BeforeEach {
        Clear-FlightDeckFailedItem
        Remove-Item $paths.ReportPath -ErrorAction Ignore
    }
    It 'creates its report and changes nothing under -WhatIf' {
        & $script @search @paths -WhatIf
        $paths.ReportPath | Should -Exist
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly -ParameterFilter { $Method -and $Method -ne 'GET' }
    }
    It 'creates a report when nothing is found' {
        Mock Get-MessageTraceV2 { }
        & $script @search @paths -WhatIf
        Get-Content $paths.ReportPath -Raw | Should -Match 'No messages were found in the last 2 days'
    }
    It 'needs a sender or a recipient, and reads nothing without one' {
        { & $script -Tenant 'contoso.com' @paths -Subject 'Invoice' -WhatIf } | Should -Throw 'No sender and no recipient was typed.*'
        Should -Invoke Get-MessageTraceV2 -Times 0 -Exactly
        & $script -Tenant 'contoso.com' -RecipientAddress 'kim@contoso.com' @paths -WhatIf
        Should -Invoke Get-MessageTraceV2 -Times 1 -Exactly -ParameterFilter { $RecipientAddress -eq 'kim@contoso.com' -and !$PSBoundParameters.ContainsKey('SenderAddress') -and !$PSBoundParameters.ContainsKey('Subject') }
    }
    It 'gives each option to Exchange Online as it was typed' {
        & $script @search @paths -RecipientAddress "o'brien@contoso.com" -Subject "It's 50% (new)" -Days '10' -WhatIf
        Should -Invoke Get-MessageTraceV2 -Times 1 -Exactly -ParameterFilter {
            $SenderAddress -eq 'alex@contoso.com' -and $RecipientAddress -eq "o'brien@contoso.com" -and $Subject -eq "It's 50% (new)" -and $SubjectFilterType -eq 'Contains' -and
            $ResultSize -eq 5000 -and ($EndDate - $StartDate).TotalDays -eq 10 -and $StartDate.Kind -eq 'Utc'
        }
    }
    It 'gives each status the correct result, and never shows an unknown one as Compliant' {
        Mock Get-MessageTraceV2 { foreach ($status in 'Delivered', 'Failed', 'Quarantined', 'FilteredAsSpam', 'Pending', 'GettingStatus', 'Expanded', 'Recalled', 'SomethingNew', '') { New-Message -Recipient "R$status" -Status $status } }
        Mock New-FlightDeckReport { }
        & $script @search @paths -WhatIf
        Should -Invoke New-FlightDeckReport -Times 1 -Exactly -ParameterFilter {
            ($Row | Where-Object Result -EQ 'Compliant').Status -join ',' -eq 'Delivered' -and
            (($Row | Where-Object Result -EQ 'Not compliant').Status | Sort-Object) -join ',' -eq 'Failed,Filtered as spam,Quarantined' -and
            (($Row | Where-Object Result -EQ 'Not checked').Status | Sort-Object) -join ',' -eq 'Expanded,Getting status,Not available,Pending,Recalled,SomethingNew'
        }
    }
    It 'shows the finding, each total, the table for each status and an encoded row' {
        & $script @search @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '3 of 4 messages with a final status were not delivered'
        $html | Should -Match '<dt>Messages found</dt><dd>6</dd>'
        $html | Should -Match '<dt>Delivered</dt><dd>1 \(25\.0%\)</dd>'
        $html | Should -Match '<dt>Not delivered</dt><dd>3</dd>'
        $html | Should -Match '<dt>Not checked</dt><dd>2</dd>'
        $html | Should -Match '<td[^>]*>Filtered as spam</td><td[^>]*>1</td>'
        $html | Should -Match '<td[^>]*>For Sam &lt;b&gt;</td><td[^>]*>Failed</td><td[^>]*>&lt;Sam@contoso.com&gt;</td><td[^>]*><span class="tag bad">Not compliant</span></td>'
        $html | Should -Not -Match 'not complete'
    }
    It 'sorts the newest message first' {
        & $script @search @paths -WhatIf
        Get-Content $paths.ReportPath -Raw | Should -Match '(?s)jo@contoso.*sam@contoso.*lee@contoso.*pat@contoso.*team@contoso.*kim@contoso'
    }
    It 'reads a time without a time zone as UTC' {
        . (Join-Path $modulePath 'functions/ConvertTo-UtcDate.ps1')
        ConvertTo-UtcDate ([datetime]::new(2026, 1, 2, 3, 4, 5)) | Should -Be (([datetime]'2026-01-02T03:04:05Z').ToUniversalTime())
        ConvertTo-UtcDate '2026-01-02T03:04:05' | Should -Be (([datetime]'2026-01-02T03:04:05Z').ToUniversalTime())
        ConvertTo-UtcDate $null | Should -BeNullOrEmpty
    }
    It 'says when the limit was reached' {
        $many = foreach ($number in 1..5000) { [pscustomobject]@{ RecipientAddress = 'kim@contoso.com'; Status = 'Delivered' } }
        Mock Get-MessageTraceV2 { $many }
        Mock New-FlightDeckReport { }
        & $script @search @paths -WhatIf
        Should -Invoke New-FlightDeckReport -Times 1 -Exactly -ParameterFilter {
            $Finding -like 'This list is not complete.*' -and ($Summary -join ' ') -match 'that limit was reached' -and $Total['Messages found'] -eq 5000 -and $Row[0].'Time (UTC)' -eq 'Not available'
        }
    }
    It 'carries on when one message cannot be checked' {
        Mock Get-MessageTraceV2 {
            New-Message -Recipient 'Kim'
            $broken = New-Message -Recipient 'Broken'
            $broken.Received = 'not a date'
            $broken
        }
        & $script @search @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '<strong>Message to broken@contoso.com</strong>'
        $html | Should -Match '<dt>Messages found</dt><dd>2</dd>'
        $html | Should -Match '<dt>Not checked</dt><dd>1</dd>'
    }
    It 'stops when Exchange Online refuses' {
        Mock Get-MessageTraceV2 { throw 'Refused' }
        { & $script @search @paths -WhatIf } | Should -Throw '*Refused*'
    }
    It 'accepts only one full address as <_>' -ForEach 'SenderAddress', 'RecipientAddress' {
        $rule = Get-Rule $_
        foreach ($text in '', 'alex@contoso.com', "o'brien@mail.contoso.com", 'bounce+a=b@contoso.com') { Test-OptionValue -Option $rule -Value $text | Should -BeNullOrEmpty }
        foreach ($text in 'alex', '*', '*@contoso.com', 'alex@contoso.com,sam@contoso.com', 'alex@contoso.com; Get-Mailbox') { Test-OptionValue -Option $rule -Value $text | Should -Be $rule.Hint }
    }
    It 'accepts only 1 to 10 days' {
        $rule = Get-Rule 'Days'
        foreach ($text in '1', '9', '10') { Test-OptionValue -Option $rule -Value $text | Should -BeNullOrEmpty }
        foreach ($text in '', '0', '11', '1.5', '-1') { Test-OptionValue -Option $rule -Value $text | Should -Be $rule.Hint }
    }
    It 'accepts a normal subject, and refuses code' {
        $rule = Get-Rule 'Subject'
        foreach ($text in '', "RE: [Ext] It's 50% off!", 'Übersicht für März') { Test-OptionValue -Option $rule -Value $text | Should -BeNullOrEmpty }
        foreach ($text in '$(Get-Mailbox)', 'a | b', ('x' * 121)) { Test-OptionValue -Option $rule -Value $text | Should -Be $rule.Hint }
    }
}
