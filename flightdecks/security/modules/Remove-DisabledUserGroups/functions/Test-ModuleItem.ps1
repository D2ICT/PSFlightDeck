function Test-ModuleItem {
    # Compliance test for one membership: $true when the user is no longer a direct member, $false when the user
    # is still a member, $null when the group details that the skip rules need are missing.
    # This function only looks at the item. It never changes anything.
    param([Parameter(Mandatory)]$Item)
    if (!$Item.isMember) { return $true }
    $group = $Item.group
    if ($null -eq $group.groupTypes -or $null -eq $group.mailEnabled -or $null -eq $group.securityEnabled -or $null -eq $group.assignedLicenses) { return $null }
    $false
}
