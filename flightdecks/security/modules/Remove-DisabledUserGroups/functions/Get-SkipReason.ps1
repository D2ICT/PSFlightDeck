function Get-SkipReason {
    # Why the module must not change a membership, or $null when no rule applies.
    param([Parameter(Mandatory)]$Item)
    $group = $Item.group
    $types = @($group.groupTypes)
    if ($types -contains 'DynamicMembership') { return 'Dynamic group' }
    if ($group.onPremisesSyncEnabled) { return 'Synced from on-premises' }
    if ($group.isAssignableToRole) { return 'Role-assignable group' }
    if ($group.isManagementRestricted) { return 'In a restricted management administrative unit' }
    if (@($group.assignedLicenses | Where-Object { $_ }).Count) { return 'Gives licenses' }
    # The two mail rules need all three fields. An empty groupTypes list is not a missing one.
    if ($null -eq $group.groupTypes -or $null -eq $group.mailEnabled -or $null -eq $group.securityEnabled) { return }
    if ($group.mailEnabled -and $types -notcontains 'Unified') {
        return $group.securityEnabled ? 'Mail-enabled security group' : 'Distribution list'
    }
}
