# Tests for Get-GuestUsers. Everything from the tenant is replaced with invented data, so nothing connects.
# Run ../Invoke-Tests.ps1 to run them.

BeforeAll {
    $modulePath = Split-Path $PSScriptRoot
    $root = Split-Path (Split-Path (Split-Path (Split-Path $modulePath)))
    Import-Module (Join-Path $root 'core/FlightDeck.psm1') -Force
    $script = Join-Path $modulePath 'Get-GuestUsers.ps1'
    $paths = @{ LogPath = (Join-Path $TestDrive 'log.txt'); ReportPath = (Join-Path $TestDrive 'report.html') }

    # Records any direct call to Graph.
    function Invoke-MgGraphRequest { param($Method, $Uri, $Body, $OutputType) }
    Mock Invoke-MgGraphRequest { }
    # Invented guests. Dates are relative to today, so the results do not change with time.
    function New-Guest {
        param($Name, $State = 'Accepted', $AddedDaysAgo = 200, $SignInDaysAgo, $Enabled = $true)
        $now = [datetime]::UtcNow
        [pscustomobject]@{
            id                = $Name
            displayName       = $Name
            mail              = "$($Name.ToLower())@contoso.com"
            externalUserState = $State
            createdDateTime   = $null -eq $AddedDaysAgo ? $null : $now.AddDays(-$AddedDaysAgo).ToString('o')
            accountEnabled    = $Enabled
            signInActivity    = $null -eq $SignInDaysAgo ? $null : [pscustomobject]@{ lastSuccessfulSignInDateTime = $now.AddDays(-$SignInDaysAgo).ToString('o') }
        }
    }
    Mock Get-FlightDeckGraphData {
        New-Guest -Name 'Alex' -SignInDaysAgo 5
        New-Guest -Name 'Sam' -SignInDaysAgo 120
        New-Guest -Name 'Kim'
        New-Guest -Name 'Lee' -State 'PendingAcceptance' -AddedDaysAgo 45
        New-Guest -Name 'Pat' -State 'PendingAcceptance' -AddedDaysAgo 5
        New-Guest -Name 'Jo' -State 'PendingAcceptance' -Enabled $false
    }
}

Describe 'Get-GuestUsers: rules' {
    It 'has a valid config and no reports or logs folder' { Test-ModuleConfig -Config (Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')) -ModulePath $modulePath | Should -BeNullOrEmpty }
    It 'contains no email address or domain except contoso.com' {
        Get-ChildItem $modulePath -File -Recurse | ForEach-Object { Find-TenantDetail -Text (Get-Content $_.FullName -Raw) } | Should -BeNullOrEmpty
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
        foreach ($permission in @($config.ReadPermissions) + @($config.UpdatePermissions) | Where-Object { $_ }) { $readme | Should -Match ([regex]::Escape($permission)) -Because 'README.md must list every permission' }
        Get-Content (Join-Path $modulePath 'CHANGELOG.md') -Raw | Should -Match "(?m)^## $([regex]::Escape($config.Version))\s*$" -Because 'CHANGELOG.md must have an entry for the version in config.psd1'
    }
    It 'refuses to start outside Flight Deck' { { & $script -WhatIf } | Should -Throw '*not started by Flight Deck*' }
    It 'contains no command that changes the tenant' {
        $code = (@(Get-Item $script) + @(Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1) | Get-Content -Raw) -join "`n"
        $code | Should -Not -Match "-Method\s+['`"]?(POST|PATCH|PUT|DELETE)|(New|Set|Update|Remove|Add)-(Mg|EXO|Mailbox)"
    }
}

Describe 'Get-GuestUsers: runs' {
    BeforeEach {
        Clear-FlightDeckFailedItem
        Remove-Item $paths.ReportPath -ErrorAction Ignore
    }
    It 'creates its report and changes nothing under -WhatIf' {
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $paths.ReportPath | Should -Exist
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly -ParameterFilter { $Method -and $Method -ne 'GET' }
    }
    It 'creates a report when nothing is found' {
        Mock Get-FlightDeckGraphData { }
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $paths.ReportPath | Should -Exist
    }
    It 'shows a compliant guest and the guests with a warning' {
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '3 of 6 guests have a warning'
        $html | Should -Match '<td[^>]*>Alex</td>(<td[^>]*>[^<]*</td>){6}<td[^>]*><span class="tag good">Compliant</span></td>'
        foreach ($name in 'Sam', 'Kim', 'Lee') {
            $html | Should -Match "<td[^>]*>$name</td>(<td[^>]*>[^<]*</td>){6}<td[^>]*><span class=`"tag bad`">Not compliant</span></td>"
        }
        foreach ($name in 'Pat', 'Jo') {
            $html | Should -Match "<td[^>]*>$name</td>(<td[^>]*>[^<]*</td>){6}<td[^>]*><span class=`"tag good`">Compliant</span></td>"
        }
    }
    It 'sorts warnings first, then the oldest sign-in, with no sign-in at the top' {
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '(?s)>Kim</td>.*>Lee</td>.*>Sam</td>.*>Jo</td>.*>Pat</td>.*>Alex</td>'
    }
    It 'counts every pending invitation, also new and disabled guests' {
        Mock New-FlightDeckReport { }
        & $script -Tenant 'contoso.com' @paths -WhatIf
        Should -Invoke New-FlightDeckReport -Times 1 -Exactly -ParameterFilter {
            $Total['Guests'] -eq 6 -and $Total['Enabled guests'] -eq 5 -and $Total['Inactive guests'] -eq 2 -and $Total['Invitations not accepted'] -eq 3 -and
            ($Summary -join ' ') -match 'includes new guests and disabled guests' -and ($Summary -join ' ') -match 'Guests with this warning: 1\.'
        }
    }
    It 'says that inactivity was not checked when the tenant has no license' {
        Mock Get-FlightDeckGraphData {
            if ($Uri -like '*signInActivity*') { throw 'Authentication_RequestFromNonPremiumTenantOrB2CTenant' }
            New-Guest -Name 'Kim'
            New-Guest -Name 'Lee' -State 'PendingAcceptance' -AddedDaysAgo 45
        }
        Mock New-FlightDeckReport { }
        & $script -Tenant 'contoso.com' @paths -WhatIf
        Should -Invoke New-FlightDeckReport -Times 1 -Exactly -ParameterFilter {
            $Finding -like 'Inactivity was not checked, so Compliant does not mean active.*' -and
            $Total['Inactive guests'] -eq 'Not available' -and
            ($Row | Where-Object Name -EQ 'Kim').Result -eq 'Not checked' -and
            ($Row | Where-Object Name -EQ 'Lee').Result -eq 'Not compliant'
        }
    }
    It 'does not pass an enabled guest with no date added by default' {
        Mock Get-FlightDeckGraphData {
            New-Guest -Name 'Old' -AddedDaysAgo $null -SignInDaysAgo 120
            New-Guest -Name 'Silent' -AddedDaysAgo $null
            New-Guest -Name 'Waiting' -AddedDaysAgo $null -SignInDaysAgo 5 -State 'PendingAcceptance'
            New-Guest -Name 'Recent' -AddedDaysAgo $null -SignInDaysAgo 5
        }
        Mock New-FlightDeckReport { }
        & $script -Tenant 'contoso.com' @paths -WhatIf
        Should -Invoke New-FlightDeckReport -Times 1 -Exactly -ParameterFilter {
            ($Row | Where-Object Name -EQ 'Old').Result -eq 'Not compliant' -and
            ($Row | Where-Object Name -EQ 'Silent').Result -eq 'Not checked' -and
            ($Row | Where-Object Name -EQ 'Silent').Reason -eq 'No date added and no sign-in on record' -and
            ($Row | Where-Object Name -EQ 'Waiting').Result -eq 'Not checked' -and
            ($Row | Where-Object Name -EQ 'Waiting').Reason -eq 'Pending invitation has no date added' -and
            ($Row | Where-Object Name -EQ 'Recent').Result -eq 'Compliant'
        }
    }
    It 'shows Not checked for enabled guests with no warning when Graph refuses the sign-in dates' {
        Mock Get-FlightDeckGraphData {
            if ($Uri -like '*signInActivity*') { throw 'Authentication_RequestFromNonPremiumTenantOrB2CTenant' }
            New-Guest -Name 'Newer' -AddedDaysAgo 5
            New-Guest -Name 'Lee' -State 'PendingAcceptance' -AddedDaysAgo 45
            New-Guest -Name 'Jo' -Enabled $false
        }
        Mock New-FlightDeckReport { }
        & $script -Tenant 'contoso.com' @paths -WhatIf
        Should -Invoke New-FlightDeckReport -Times 1 -Exactly -ParameterFilter {
            ($Row | Where-Object Name -EQ 'Newer').Result -eq 'Not checked' -and
            ($Row | Where-Object Name -EQ 'Lee').Result -eq 'Not compliant' -and
            ($Row | Where-Object Name -EQ 'Jo').Result -eq 'Compliant'
        }
    }
    It 'shows the number of guests that are not checked' {
        Mock Get-FlightDeckGraphData {
            New-Guest -Name 'Silent' -AddedDaysAgo $null
            New-Guest -Name 'Alex' -SignInDaysAgo 5
        }
        Mock New-FlightDeckReport { }
        & $script -Tenant 'contoso.com' @paths -WhatIf
        Should -Invoke New-FlightDeckReport -Times 1 -Exactly -ParameterFilter {
            $Finding -match 'Guests not checked: 1\.' -and ($Summary -join ' ') -match 'Guests with the result Not checked: 1\.'
        }
    }
    It 'says that Graph refused the sign-in dates, not that there is no license' {
        Mock Get-FlightDeckGraphData {
            if ($Uri -like '*signInActivity*') { throw 'Authentication_RequestFromNonPremiumTenantOrB2CTenant' }
            New-Guest -Name 'Kim'
        }
        Mock New-FlightDeckReport { }
        & $script -Tenant 'contoso.com' @paths -WhatIf
        Should -Invoke New-FlightDeckReport -Times 1 -Exactly -ParameterFilter {
            $text = @($Finding) + @($Summary) + @($Note) -join ' '
            $text -match 'Microsoft Graph refused the sign-in dates\. This usually means' -and $text -notmatch 'tenant has no'
        }
    }
    It 'stops when Graph refuses for another reason' {
        Mock Get-FlightDeckGraphData { throw 'Forbidden' }
        { & $script -Tenant 'contoso.com' @paths -WhatIf } | Should -Throw '*Forbidden*'
    }
    It 'carries on when one guest cannot be checked' {
        Mock Get-FlightDeckGraphData {
            New-Guest -Name 'Alex' -SignInDaysAgo 5
            $broken = New-Guest -Name 'Broken'
            $broken.createdDateTime = 'not a date'
            $broken
        }
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match 'Broken'
        $html | Should -Match 'Guests that failed with an error: 1'
    }
}
