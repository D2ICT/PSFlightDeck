# Tests for Get-LicenseReport. Everything from the tenant is replaced with invented data, so nothing connects.
# Run ../Invoke-Tests.ps1 to run them.

BeforeAll {
    $modulePath = Split-Path $PSScriptRoot
    $root = Split-Path (Split-Path (Split-Path (Split-Path $modulePath)))
    Import-Module (Join-Path $root 'core/FlightDeck.psm1') -Force
    $script = Join-Path $modulePath 'Get-LicenseReport.ps1'
    $paths = @{ LogPath = (Join-Path $TestDrive 'log.txt'); ReportPath = (Join-Path $TestDrive 'report.html') }

    # Records any direct call to Graph.
    function Invoke-MgGraphRequest { param($Method, $Uri, $Body, $OutputType) }
    Mock Invoke-MgGraphRequest { }
    Mock Get-FlightDeckGraphData {
        switch -Wildcard ($Uri) {
            '*users*' {
                [pscustomobject]@{ id = '1'; displayName = 'Alex'; userPrincipalName = 'alex@contoso.com'; accountEnabled = $true; assignedLicenses = @([pscustomobject]@{ skuId = 's1' }) }
                [pscustomobject]@{ id = '2'; displayName = 'Sam'; userPrincipalName = 'sam@contoso.com'; accountEnabled = $false; assignedLicenses = @([pscustomobject]@{ skuId = 's1' }, [pscustomobject]@{ skuId = 's2' }) }
                [pscustomobject]@{ id = '3'; displayName = 'Kim'; userPrincipalName = 'kim@contoso.com'; accountEnabled = $true; assignedLicenses = @() }
            }
            '*subscribedSkus*' {
                [pscustomobject]@{ skuId = 's1'; skuPartNumber = 'EXAMPLE_A'; capabilityStatus = 'Enabled'; consumedUnits = 2; prepaidUnits = [pscustomobject]@{ enabled = 5; warning = 0 } }
                [pscustomobject]@{ skuId = 's2'; skuPartNumber = 'EXAMPLE_B'; capabilityStatus = 'Enabled'; consumedUnits = 1; prepaidUnits = [pscustomobject]@{ enabled = 1; warning = 0 } }
                [pscustomobject]@{ skuId = 's3'; skuPartNumber = 'EXAMPLE_C'; capabilityStatus = 'Enabled'; consumedUnits = 0; prepaidUnits = [pscustomobject]@{ enabled = 10; warning = 0 } }
            }
        }
    }
}

Describe 'Get-LicenseReport: rules' {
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
    }
    It 'refuses to start outside Flight Deck' { { & $script -WhatIf } | Should -Throw '*not started by Flight Deck*' }
    It 'contains no command that changes the tenant' {
        $code = (@(Get-Item $script) + @(Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1) | Get-Content -Raw) -join "`n"
        $code | Should -Not -Match "-Method\s+['`"]?(POST|PATCH|PUT|DELETE)|(New|Set|Update|Remove|Add)-(Mg|EXO|Mailbox)"
    }
}

Describe 'Get-LicenseReport: runs' {
    BeforeEach {
        Clear-FlightDeckFailedItem
        Remove-Item $paths.ReportPath, $paths.LogPath -ErrorAction Ignore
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
    It 'warns about a disabled user with a license' {
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '1 of 2 licensed users are disabled'
        $html | Should -Match 'Warning: disabled users with a license: 1'
        $html | Should -Match '<td[^>]*>Sam</td><td[^>]*>sam@contoso\.com</td><td[^>]*>Disabled</td><td[^>]*>EXAMPLE_A, EXAMPLE_B</td><td[^>]*><span class="tag bad">Not compliant</span></td>'
    }
    It 'shows an enabled user with a license as compliant and leaves out a user without a license' {
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '<td[^>]*>Alex</td><td[^>]*>alex@contoso\.com</td><td[^>]*>Enabled</td><td[^>]*>EXAMPLE_A</td><td[^>]*><span class="tag good">Compliant</span></td>'
        $html | Should -Not -Match '<td[^>]*>Kim</td>'
    }
    It 'shows the users and free licenses of each license type, most used first' {
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $cell = '</td><td[^>]*>'
        $html | Should -Match "EXAMPLE_A${cell}Enabled${cell}2${cell}5${cell}0${cell}2${cell}3</td>"
        $html | Should -Match "EXAMPLE_B${cell}Enabled${cell}1${cell}1${cell}0${cell}1${cell}0</td>"
        $html | Should -Match "EXAMPLE_C${cell}Enabled${cell}0${cell}10${cell}0${cell}0${cell}10</td>"
        $html | Should -Match "(?s)EXAMPLE_A${cell}Enabled.*EXAMPLE_B${cell}Enabled.*EXAMPLE_C${cell}Enabled"
    }
    It 'records a user without an account status as failed and checks the others' {
        Mock Get-FlightDeckGraphData {
            if ($Uri -like '*users*') {
                [pscustomobject]@{ id = '1'; displayName = 'Alex'; accountEnabled = $true; assignedLicenses = @([pscustomobject]@{ skuId = 's1' }) }
                [pscustomobject]@{ id = '2'; displayName = 'Jo'; accountEnabled = $null; assignedLicenses = @([pscustomobject]@{ skuId = 's1' }) }
            }
        }
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '0 of 1 licensed users are disabled'
        Get-Content $paths.LogPath -Raw | Should -Match 'did not give the account status'
    }
}
