# Tests for Remove-DisabledUserGroups. Everything from the tenant is replaced with invented data, so nothing connects.
# Run ../Invoke-Tests.ps1 to run them.

BeforeAll {
    $modulePath = Split-Path $PSScriptRoot
    $root = Split-Path (Split-Path (Split-Path (Split-Path $modulePath)))
    Import-Module (Join-Path $root 'core/FlightDeck.psm1') -Force
    $script = Join-Path $modulePath 'Remove-DisabledUserGroups.ps1'
    $paths = @{ LogPath = (Join-Path $TestDrive 'log.txt'); ReportPath = (Join-Path $TestDrive 'report.html') }

    # Records any direct call to Graph.
    function Invoke-MgGraphRequest { param($Method, $Uri, $Body, $OutputType) }
    Mock Invoke-MgGraphRequest { }
    # The check after a change waits for Microsoft. A test does not need to.
    Mock Start-Sleep -ModuleName FlightDeck { }

    # Invented users and groups. They exist only in memory.
    function New-TestGroup {
        param($Id, $Name, $Types = @(), $Mail = $false, $Security = $true, $Synced = $null, $Role = $null, $Restricted = $null, $Licenses = @())
        [pscustomobject]@{ id = $Id; displayName = $Name; groupTypes = $Types; mailEnabled = $Mail; securityEnabled = $Security; onPremisesSyncEnabled = $Synced; isAssignableToRole = $Role; isManagementRestricted = $Restricted; assignedLicenses = $Licenses }
    }
    $testGroup = @{
        g1  = New-TestGroup g1 'Staff'
        g2  = New-TestGroup g2 'Licensed' -Licenses @([pscustomobject]@{ skuId = 's1' })
        g3  = New-TestGroup g3 'Dynamic' -Types @('DynamicMembership')
        g4  = New-TestGroup g4 'Synced' -Synced $true
        g5  = New-TestGroup g5 'Mail security' -Mail $true
        g6  = New-TestGroup g6 'News list' -Mail $true -Security $false
        g7  = New-TestGroup g7 'Role group' -Role $true
        g8  = New-TestGroup g8 'Restricted' -Restricted $true
        g9  = New-TestGroup g9 'Team' -Types @('Unified') -Mail $true -Security $false
        # No license data, so this group cannot be checked.
        g10 = [pscustomobject]@{ id = 'g10'; displayName = 'Unknown'; groupTypes = @(); mailEnabled = $false; securityEnabled = $true }
    }
    # A Microsoft 365 group that is also a security group.
    $testGroup.g11 = New-TestGroup g11 'Secure team' -Types @('Unified') -Mail $true -Security $true
    $testUser = @(
        [pscustomobject]@{ id = 'u1'; displayName = 'Alex'; userPrincipalName = 'alex@contoso.com'; accountEnabled = $false }
        [pscustomobject]@{ id = 'u2'; displayName = 'Sam'; userPrincipalName = 'sam@contoso.com'; accountEnabled = $false }
        [pscustomobject]@{ id = 'u3'; displayName = 'Kim'; userPrincipalName = 'kim@contoso.com'; accountEnabled = $true }
        [pscustomobject]@{ id = 'u4'; displayName = 'Pat'; userPrincipalName = "pat.o'hara@contoso.com"; accountEnabled = $false }
        [pscustomobject]@{ id = 'u5'; displayName = 'Pat Guest'; userPrincipalName = 'pat#EXT#@contoso.com'; accountEnabled = $false }
        # The account status is missing.
        [pscustomobject]@{ id = 'u6'; displayName = 'Lee'; userPrincipalName = 'lee@contoso.com' }
    )
    Mock Get-FlightDeckGraphData {
        if ($Uri -like '*/memberOf') {
            foreach ($id in $testState.Member[($Uri -split '/')[2]]) { [pscustomobject]@{ '@odata.type' = '#microsoft.graph.group'; id = $id } }
            [pscustomobject]@{ '@odata.type' = '#microsoft.graph.directoryRole'; id = 'r1' }
        }
        elseif ($Uri -like 'v1.0/groups/*') {
            $id = ($Uri -split '[/?]')[2]
            if ($testState.Unreadable -contains $id) {
                $refusal = [Management.Automation.ErrorRecord]::new([Exception]::new('Forbidden'), 'Refused', 'InvalidOperation', $null)
                $refusal.ErrorDetails = '{"error":{"code":"Authorization_RequestDenied"}}'
                throw $refusal
            }
            $source = $testState.Group.ContainsKey($id) ? $testState.Group[$id] : $testGroup[$id]
            # Like Graph, give back only the fields that $select names.
            $selected = if ($Uri -match '[?&]\$select=([^&]+)') { $Matches[1] -split ',' } else { 'id' }
            $answer = [ordered]@{}
            foreach ($property in $source.PSObject.Properties) {
                if ($selected -ccontains $property.Name) { $answer[$property.Name] = $property.Value }
            }
            [pscustomobject]$answer
        }
        else {
            $name = ([uri]::UnescapeDataString($Uri) -replace "^.*eq '(.*)'&.*$", '$1').Replace("''", "'")
            foreach ($found in $testUser | Where-Object { $_.userPrincipalName -eq $name }) {
                $copy = $found.PSObject.Copy()
                if ($testState.Enabled -contains $copy.id) { $copy.accountEnabled = $true }
                $copy
            }
        }
    }
    $run = @{ Tenant = 'contoso.com'; UserName = 'alex@contoso.com' } + $paths
}

Describe 'Remove-DisabledUserGroups: rules' {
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
        foreach ($permission in @($config.ReadPermissions) + @($config.UpdatePermissions) | Where-Object { $_ }) { $readme | Should -Match ([regex]::Escape($permission)) -Because 'README.md must list every permission' }
        Get-Content (Join-Path $modulePath 'CHANGELOG.md') -Raw | Should -Match "(?m)^## $([regex]::Escape($config.Version))\s*$" -Because 'CHANGELOG.md must have an entry for the version in config.psd1'
    }
    It 'refuses to start outside Flight Deck' { { & $script -WhatIf } | Should -Throw '*not started by Flight Deck*' }
    It 'uses ShouldProcess' {
        $code = (@(Get-Item $script) + @(Get-ChildItem (Join-Path $modulePath 'functions') -Filter *.ps1) | Get-Content -Raw) -join "`n"
        $code | Should -Match 'SupportsShouldProcess'
        $code | Should -Match '\.ShouldProcess\('
    }
    It 'follows the approved list of changes' {
        $code = Get-Content $script -Raw
        foreach ($part in 'Add-FlightDeckChange', 'Get-FlightDeckMissingChange', "Result -ne 'Approved'") { $code | Should -Match $part }
        (Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')).MinimumCoreVersion | Should -Not -BeNullOrEmpty
    }
}

Describe 'Remove-DisabledUserGroups: runs' {
    BeforeEach {
        Clear-FlightDeckFailedItem
        Clear-FlightDeckChange
        Remove-Item $paths.ReportPath -ErrorAction Ignore
        Remove-Item $paths.LogPath -ErrorAction Ignore
        # Group, Unreadable and Enabled let a test change the invented tenant between two runs.
        $testState = @{ Group = @{}; Unreadable = @(); Enabled = @(); Member = @{
                u1 = [Collections.Generic.List[string]]@('g1', 'g2', 'g3', 'g4', 'g5', 'g6', 'g7', 'g8', 'g9', 'g10')
                u2 = [Collections.Generic.List[string]]@('g1', 'g9')
            }
        }
        # A removal takes the group out of the invented membership list.
        Mock Invoke-MgGraphRequest {
            $part = $Uri -split '/'
            $null = $testState.Member[$part[4]].Remove($part[2])
        }
    }
    It 'creates its report and changes nothing under -WhatIf' {
        & $script @run -WhatIf
        $paths.ReportPath | Should -Exist
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly
    }
    It 'lists the memberships that would be removed, and the totals' {
        & $script @run -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '2 of 10 group memberships would be removed'
        $html | Should -Match 'Direct group memberships: 10\. To remove: 2\. Skipped: 7\. Not checked: 1\.'
        foreach ($label in 'Direct group memberships', 'Memberships to remove', 'Memberships skipped', 'Failed or not checked') { $html | Should -Match $label }
        $html | Should -Match '<td[^>]*>Alex</td><td[^>]*>alex@contoso.com</td><td[^>]*>Staff</td><td[^>]*>g1</td><td[^>]*>Would change</td>'
        $html | Should -Match '<td[^>]*>Team</td><td[^>]*>g9</td><td[^>]*>Would change</td>'
    }
    It 'skips <Name> with the reason' -ForEach @(
        @{ Id = 'g2'; Name = 'Licensed'; Reason = 'Gives licenses' }
        @{ Id = 'g3'; Name = 'Dynamic'; Reason = 'Dynamic group' }
        @{ Id = 'g4'; Name = 'Synced'; Reason = 'Synced from on-premises' }
        @{ Id = 'g5'; Name = 'Mail security'; Reason = 'Mail-enabled security group' }
        @{ Id = 'g6'; Name = 'News list'; Reason = 'Distribution list' }
        @{ Id = 'g7'; Name = 'Role group'; Reason = 'Role-assignable group' }
        @{ Id = 'g8'; Name = 'Restricted'; Reason = 'In a restricted management administrative unit' }
    ) {
        & $script @run -WhatIf
        Get-Content $paths.ReportPath -Raw | Should -Match "<td[^>]*>$Name</td><td[^>]*>$Id</td><td[^>]*>$Reason</td>"
        Get-Content $paths.LogPath -Raw | Should -Match "Skipped: .*$Name \($Id\)\. Reason: $Reason"
    }
    It 'records a group that cannot be checked' {
        & $script @run -WhatIf
        @(Get-FlightDeckFailedItem).Name | Should -Be 'alex@contoso.com (Alex) - Unknown (g10)'
    }
    It 'logs the current value of each item in the preview' {
        & $script @run -WhatIf
        $log = Get-Content $paths.LogPath -Raw
        $log | Should -Match 'Preview: alex@contoso.com \(Alex\) - Staff \(g1\)\. Current value: Member'
        $log | Should -Match 'Preview finished'
        $log | Should -Not -Match 'Changed: '
    }
    It 'changes nothing without an approved preview' {
        & $script @run -Confirm:$false
        Approve-FlightDeckChange -Change @()
        & $script @run -Confirm:$false
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly
    }
    It 'previews, removes, then confirms each membership' {
        & $script @run -WhatIf
        Approve-FlightDeckChange
        & $script @run -Confirm:$false
        Should -Invoke Invoke-MgGraphRequest -Times 2 -Exactly
        foreach ($id in 'g1', 'g9') {
            Should -Invoke Invoke-MgGraphRequest -Times 1 -Exactly -ParameterFilter { $Method -eq 'DELETE' -and $Uri -ceq "v1.0/groups/$id/members/u1/`$ref" }
        }
        Get-Content $paths.LogPath -Raw | Should -Match '(?s)Changed: alex.*Staff \(g1\).*Confirmed: alex.*Staff \(g1\)\. Current value: Not a member'
        Get-Content $paths.ReportPath -Raw | Should -Match '2 of 2 approved changes are confirmed'
    }
    It 'reports a change that did not work' {
        Mock Invoke-MgGraphRequest { }
        & $script @run -WhatIf
        Approve-FlightDeckChange
        & $script @run -Confirm:$false
        Get-Content $paths.ReportPath -Raw | Should -Match '0 of 2 approved changes are confirmed'
        @(Get-FlightDeckFailedItem).Name | Should -Contain 'alex@contoso.com (Alex) - Staff (g1)'
    }
    It 'changes nothing when the apply step has a different user' {
        & $script @run -WhatIf
        Approve-FlightDeckChange
        & $script -Tenant 'contoso.com' -UserName 'sam@contoso.com' @paths -Confirm:$false
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '0 of 2 approved changes are confirmed'
        $html | Should -Match 'Check that the sign-in name is the same as in the preview'
    }
    It 'accepts the sign-in name <_>' -ForEach 'alex@contoso.com', 'ALEX@CONTOSO.COM', "pat.o'hara@contoso.com", 'pat_contoso.com#EXT#@contoso.onmicrosoft.com' {
        $option = (Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')).Parameters | Where-Object Name -EQ 'UserName'
        Test-OptionValue -Option $option -Value $_ | Should -BeNullOrEmpty
    }
    It 'refuses "<_>" before the script starts' -ForEach '', 'alex', 'alex@contoso', '@contoso.com', 'alex@contoso.com, sam@contoso.com', "alex@contoso.com' or accountEnabled eq false", 'alex@contoso.com&$top=1' {
        $option = (Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')).Parameters | Where-Object Name -EQ 'UserName'
        Test-OptionValue -Option $option -Value $_ | Should -Be $option.Hint
    }
    It 'stops and reads nothing when UserName is "<Value>"' -ForEach @(@{ Value = '' }, @{ Value = '   ' }) {
        { & $script -Tenant 'contoso.com' -UserName $Value @paths -WhatIf } | Should -Throw 'Enter the sign-in name of one disabled user'
        { & $script -Tenant 'contoso.com' -UserName $Value @paths -Confirm:$false } | Should -Throw 'Enter the sign-in name of one disabled user'
        Should -Invoke Get-FlightDeckGraphData -Times 0 -Exactly
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly
    }
    It 'changes nothing when the apply step has the UserName "<Value>"' -ForEach @(@{ Value = '' }, @{ Value = '   ' }) {
        & $script @run -WhatIf
        Approve-FlightDeckChange
        { & $script -Tenant 'contoso.com' -UserName $Value @paths -Confirm:$false } | Should -Throw 'Enter the sign-in name of one disabled user'
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly
    }
    It 'stops for the name "<Value>"' -ForEach @(
        @{ Value = 'alex'; Message = '*No user has the sign-in name*' }
        @{ Value = ' alex@contoso.com'; Message = '*No user has the sign-in name*' }
        @{ Value = 'kim@contoso.com'; Message = '*is not disabled*' }
    ) {
        { & $script -Tenant 'contoso.com' -UserName $Value @paths -WhatIf } | Should -Throw $Message
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly
    }
    It 'matches the sign-in name without regard to upper and lower case' {
        & $script -Tenant 'contoso.com' -UserName 'ALEX@CONTOSO.COM' @paths -WhatIf
        Get-Content $paths.ReportPath -Raw | Should -Match '2 of 10 group memberships would be removed'
    }
    It 'creates a report for a user with no groups' {
        & $script -Tenant 'contoso.com' -UserName "pat.o'hara@contoso.com" @paths -WhatIf
        Get-Content $paths.ReportPath -Raw | Should -Match 'is not a direct member of any group'
    }
    It 'reads only the named user' {
        & $script @run -WhatIf
        Should -Invoke Get-FlightDeckGraphData -Times 0 -Exactly -ParameterFilter { $Uri -match '^v1\.0/users(\?|$)' -and $Uri -notmatch 'filter=userPrincipalName eq ' }
        Should -Invoke Get-FlightDeckGraphData -Times 0 -Exactly -ParameterFilter { $Uri -like 'v1.0/users/*' -and $Uri -ne 'v1.0/users/u1/memberOf' }
    }
    It 'plans the removal from a Microsoft 365 group that is also a security group' {
        $testState.Member.u1 = [Collections.Generic.List[string]]@('g11')
        & $script @run -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '1 of 1 group memberships would be removed'
        $html | Should -Match '<td[^>]*>Secure team</td><td[^>]*>g11</td><td[^>]*>Would change</td>'
        $html | Should -Not -Match 'Skipped groups'
    }
    It 'lists the other groups when one group cannot be read, in Preview' {
        $testState.Unreadable = @('g1')
        & $script @run -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match 'Direct group memberships: 10\. To remove: 1\. Skipped: 7\. Not checked: 2\.'
        $html | Should -Match '<td[^>]*>Team</td><td[^>]*>g9</td><td[^>]*>Would change</td>'
        @(Get-FlightDeckFailedItem).Name | Should -Contain 'alex@contoso.com (Alex) - Not available (g1)'
        Get-Content $paths.LogPath -Raw | Should -Match 'Authorization_RequestDenied'
    }
    It 'never changes a group that cannot be read, in Apply changes' {
        $testState.Unreadable = @('g1')
        & $script @run -WhatIf
        Approve-FlightDeckChange
        Clear-FlightDeckFailedItem
        & $script @run -Confirm:$false
        Should -Invoke Invoke-MgGraphRequest -Times 1 -Exactly
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly -ParameterFilter { $Uri -like 'v1.0/groups/g1/*' }
        @(Get-FlightDeckFailedItem).Name | Should -Contain 'alex@contoso.com (Alex) - Not available (g1)'
        Get-Content $paths.ReportPath -Raw | Should -Match '1 of 1 approved changes are confirmed'
    }
    It 'does not change a group that cannot be read after the preview' {
        & $script @run -WhatIf
        Approve-FlightDeckChange
        $testState.Unreadable = @('g1')
        & $script @run -Confirm:$false
        Should -Invoke Invoke-MgGraphRequest -Times 1 -Exactly
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly -ParameterFilter { $Uri -like 'v1.0/groups/g1/*' }
    }
    It 'stops the run when the <Part> cannot be read' -ForEach @(
        @{ Part = 'user'; Pattern = 'v1.0/users?*filter=*' }
        @{ Part = 'list of memberships'; Pattern = '*/memberOf' }
    ) {
        Mock Get-FlightDeckGraphData { throw 'Forbidden' } -ParameterFilter { $Uri -like $Pattern }
        { & $script @run -WhatIf } | Should -Throw '*Forbidden*'
        $paths.ReportPath | Should -Not -Exist
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly
    }
    It 'does not check or change a group with no <Field>' -ForEach @(
        @{ Field = 'groupTypes' }
        @{ Field = 'mailEnabled' }
        @{ Field = 'securityEnabled' }
    ) {
        # g2 is a second, skipped group, so that the run does not stop because every item failed.
        $testState.Member.u1 = [Collections.Generic.List[string]]@('g11', 'g2')
        # A mail-enabled group must not get a mail rule when a field is missing.
        $broken = New-TestGroup g11 'Broken' -Mail $true
        $broken.PSObject.Properties.Remove($Field)
        $testState.Group.g11 = $broken
        & $script @run -WhatIf
        @(Get-FlightDeckFailedItem).Name | Should -Be 'alex@contoso.com (Alex) - Broken (g11)'
        Get-Content $paths.ReportPath -Raw | Should -Match 'To remove: 0\. Skipped: 1\. Not checked: 1\.'
        Get-Content $paths.LogPath -Raw | Should -Not -Match 'Skipped: .*\(g11\)\. Reason: (Distribution list|Mail-enabled security group)'

        # The field goes missing after the tech approved the removal.
        Clear-FlightDeckChange
        Clear-FlightDeckFailedItem
        $complete = New-TestGroup g11 'Broken'
        $testState.Group.g11 = $complete
        & $script @run -WhatIf
        Approve-FlightDeckChange
        $complete.PSObject.Properties.Remove($Field)
        & $script @run -Confirm:$false
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly
        @(Get-FlightDeckFailedItem).Name | Should -Contain 'alex@contoso.com (Alex) - Broken (g11)'
    }
    It 'sends the exact user request for <Name>' -ForEach @(
        @{ Name = "pat.o'hara@contoso.com"; Encoded = 'pat.o%27%27hara%40' }
        @{ Name = 'pat#EXT#@contoso.com'; Encoded = 'pat%23EXT%23%40' }
    ) {
        & $script -Tenant 'contoso.com' -UserName $Name @paths -WhatIf
        # The domain is added here, so that the privacy check does not read %40 and the domain as one name.
        $expected = "v1.0/users?`$filter=userPrincipalName eq '$($Encoded)contoso.com'&`$select=id,displayName,userPrincipalName,accountEnabled"
        Should -Invoke Get-FlightDeckGraphData -Times 1 -Exactly -ParameterFilter { $Uri -ceq $expected }
    }
    It 'stops when the account status is missing' {
        { & $script -Tenant 'contoso.com' -UserName 'lee@contoso.com' @paths -WhatIf } | Should -Throw '*account status*could not be read*'
        Should -Invoke Get-FlightDeckGraphData -Times 0 -Exactly -ParameterFilter { $Uri -like '*/memberOf' }
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly
    }
    It 'removes nothing when Apply changes has the name "<Value>"' -ForEach @(
        @{ Value = 'nobody@contoso.com'; Message = '*No user has the sign-in name*' }
        @{ Value = 'alex'; Message = '*No user has the sign-in name*' }
        @{ Value = 'kim@contoso.com'; Message = '*is not disabled*' }
    ) {
        & $script @run -WhatIf
        Approve-FlightDeckChange
        { & $script -Tenant 'contoso.com' -UserName $Value @paths -Confirm:$false } | Should -Throw $Message
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly
    }
    It 'removes nothing when the same user is enabled again after the preview' {
        & $script @run -WhatIf
        Approve-FlightDeckChange
        $testState.Enabled = @('u1')
        { & $script @run -Confirm:$false } | Should -Throw '*is not disabled*'
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly
    }
    It 'does not change a group that is now skipped: <Reason>' -ForEach @(
        @{ Reason = 'Gives licenses'; Change = @{ Licenses = @([pscustomobject]@{ skuId = 's1' }) } }
        @{ Reason = 'Role-assignable group'; Change = @{ Role = $true } }
    ) {
        & $script @run -WhatIf
        Approve-FlightDeckChange
        $testState.Group.g1 = New-TestGroup g1 'Staff' @Change
        & $script @run -Confirm:$false
        Should -Invoke Invoke-MgGraphRequest -Times 1 -Exactly
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly -ParameterFilter { $Uri -like 'v1.0/groups/g1/*' }
        Get-Content $paths.ReportPath -Raw | Should -Match "<td[^>]*>Staff</td><td[^>]*>g1</td><td[^>]*>$Reason</td>"
    }
}
