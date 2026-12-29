function Get-DirectGroupId {
    # The IDs of the groups that one user is a direct member of. Directory roles and administrative units are left out.
    param([Parameter(Mandatory)][string]$UserId)
    Get-FlightDeckGraphData -Uri "v1.0/users/$($UserId)/memberOf" |
        Where-Object { $_.'@odata.type' -eq '#microsoft.graph.group' } |
        ForEach-Object { $_.id }
}

function Get-ModuleItem {
    # One item for each direct group membership of one user. With -Id, it reads one membership again, to confirm a change.
    param($User, [string]$Id)
    if ($Id) {
        $userId, $groupId = $Id -split '/'
        return [pscustomobject]@{ id = $Id; isMember = @(Get-DirectGroupId -UserId $userId) -contains $groupId; group = $null }
    }
    $fields = '$select=id,displayName,groupTypes,mailEnabled,securityEnabled,onPremisesSyncEnabled,isAssignableToRole,isManagementRestricted,assignedLicenses'
    foreach ($groupId in Get-DirectGroupId -UserId $User.id) {
        # One group that cannot be read must not end the run. The item keeps the error, and is never changed.
        $group = $null
        $readError = $null
        try { $group = Get-FlightDeckGraphData -Uri "v1.0/groups/$($groupId)?$fields" }
        catch { $readError = "The group could not be read. $($_.Exception.Message) $($_.ErrorDetails.Message)".Trim() }
        $groupName = $group.displayName ?? 'Not available'
        [pscustomobject]@{
            id                = "$($User.id)/$groupId"
            displayName       = "$($User.userPrincipalName) ($($User.displayName)) - $groupName ($groupId)"
            userId            = $User.id
            userDisplayName   = $User.displayName
            userPrincipalName = $User.userPrincipalName
            groupId           = $groupId
            groupName         = $groupName
            isMember          = $true
            group             = $group
            readError         = $readError
        }
    }
}
