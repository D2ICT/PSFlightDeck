# Module tests. Graph is replaced with invented data, so nothing connects to a tenant.

BeforeAll {
    $modulePath = Split-Path $PSScriptRoot
    $root = Split-Path (Split-Path (Split-Path (Split-Path $modulePath)))
    Import-Module (Join-Path $root 'core/FlightDeck.psm1') -Force
    $script = Join-Path $modulePath 'Get-DisabledUserGroups.ps1'
    $paths = @{ LogPath = (Join-Path $TestDrive 'log.txt'); ReportPath = (Join-Path $TestDrive 'report.html') }

    function New-Group { param($Id, $Name, $Types = @(), $Mail = $false, $Security = $true) [pscustomobject]@{ '@odata.type' = '#microsoft.graph.group'; id = $Id; displayName = $Name; groupTypes = $Types; mailEnabled = $Mail; securityEnabled = $Security } }
    Mock Get-FlightDeckGraphData {
        switch -Regex ($Uri) {
            '/users\?' { [pscustomobject]@{ id = 'u1'; userPrincipalName = 'alex@contoso.com'; userType = 'Member' }, [pscustomobject]@{ id = 'u2'; userPrincipalName = 'guest@contoso.com'; userType = 'Guest' } }
            'u1/memberOf' { (New-Group 'g1' 'Finance' @('Unified') $true $false), (New-Group 'g2' 'VPN'), [pscustomobject]@{ '@odata.type' = '#microsoft.graph.directoryRole'; id = 'r1' } }
            'u1/ownedObjects' { New-Group 'g1' 'Finance' @('Unified') $true $false }
            'u2/memberOf' { New-Group 'g3' 'Staff' @() $true $false }
        }
    }
}

Describe 'Get-DisabledUserGroups' {
    BeforeEach { Clear-FlightDeckFailedItem }
    It 'has a valid config and no reports or logs folder' { Test-ModuleConfig -Config (Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')) -ModulePath $modulePath | Should -BeNullOrEmpty }
    It 'creates its report under -WhatIf, without guests' {
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '1 blocked account is still in 2 groups'
        $html | Should -Match '<td>Finance</td><td>Microsoft 365</td><td>alex@contoso.com</td><td>Owner and member</td><td><span class="tag bad">Not compliant</span></td>'
        $html | Should -Match '1 of 1 checked accounts are not compliant. They hold 2 group memberships.'
        $html | Should -Match '1 of these memberships has the Owner role'
        $html | Should -Match '<dt>Compliant accounts</dt><dd>0 \(0\.0%\)'
        $html | Should -Not -Match 'guest@contoso.com'
    }
    It 'includes guests when asked' {
        & $script -Tenant 'contoso.com' @paths -IncludeGuests -WhatIf
        Get-Content $paths.ReportPath -Raw | Should -Match '<td>Staff</td><td>Distribution</td><td>guest@contoso.com</td>'
    }
    It 'says so when nothing is found' {
        Mock Get-FlightDeckGraphData { }
        & $script -Tenant 'contoso.com' @paths -WhatIf
        Get-Content $paths.ReportPath -Raw | Should -Match 'No blocked accounts are in a group'
    }
    It 'carries on when one account fails, and lists it in the report' {
        Mock Get-FlightDeckGraphData { throw 'Graph did not respond.' } -ParameterFilter { $Uri -match 'u2/' }
        & $script -Tenant 'contoso.com' @paths -IncludeGuests -WhatIf
        @(Get-FlightDeckFailedItem).Name | Should -Be 'guest@contoso.com'
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '1 item failed'
        $html | Should -Match '<td>Finance</td>'
    }
    It 'stops with a clear message when every account fails' {
        Mock Get-FlightDeckGraphData { throw 'Graph did not respond.' } -ParameterFilter { $Uri -match 'u1/' }
        { & $script -Tenant 'contoso.com' @paths -WhatIf } | Should -Throw 'Could not read the groups of any blocked account.*'
    }
    It 'uses no other module' {
        $code = (@(Get-Item $script) + @(Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1) | Get-Content -Raw) -join "`n"
        $code | Should -Not -Match 'flightdecks|modules[\\/]|\.\.[\\/]'
    }
    It 'refuses to start outside Flight Deck' { { & $script -WhatIf } | Should -Throw '*not started by Flight Deck*' }
    It 'contains no email address or domain except contoso.com' {
        Get-ChildItem $modulePath -File -Recurse | ForEach-Object { Find-TenantDetail -Text (Get-Content $_.FullName -Raw) } | Should -BeNullOrEmpty
    }
    It 'contains no command that changes the tenant' {
        $code = (@(Get-Item $script) + @(Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1) | Get-Content -Raw) -join "`n"
        $code | Should -Not -Match "-Method\s+['`"]?(POST|PATCH|PUT|DELETE)|(New|Set|Update|Remove|Add)-(Mg|EXO|Mailbox)"
    }
}
