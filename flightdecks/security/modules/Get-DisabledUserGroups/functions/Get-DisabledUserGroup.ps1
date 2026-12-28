function Get-DisabledUserGroup {
    # One row for each group that the account is a direct member of, or owns.
    param([Parameter(Mandatory)]$User)
    $fields = '$select=id,displayName,groupTypes,mailEnabled,securityEnabled&$top=999'
    $member = @(Get-FlightDeckGraphData -Uri "v1.0/users/$($User.id)/memberOf?$fields" | Where-Object '@odata.type' -EQ '#microsoft.graph.group')
    $owned = @(Get-FlightDeckGraphData -Uri "v1.0/users/$($User.id)/ownedObjects?$fields" | Where-Object '@odata.type' -EQ '#microsoft.graph.group')

    foreach ($group in @($member) + @($owned | Where-Object id -NotIn $member.id)) {
        $isMember = $group.id -in $member.id
        $isOwner = $group.id -in $owned.id
        [pscustomobject]@{
            'Group'         = $group.displayName ?? "Name not available ($($group.id))"
            'Type'          = Get-GroupType -Group $group
            'Disabled user' = $User.userPrincipalName
            'Role in group' = $isMember -and $isOwner ? 'Owner and member' : ($isOwner ? 'Owner' : 'Member')
            UserId          = $User.id
            GroupId         = $group.id
        }
    }
}

function Get-GroupType {
    param([Parameter(Mandatory)]$Group)
    if ($Group.groupTypes -contains 'Unified') { return 'Microsoft 365' }
    if ($Group.mailEnabled -and $Group.securityEnabled) { return 'Mail-enabled security' }
    if ($Group.mailEnabled) { return 'Distribution' }
    'Security'
}
