@{
    Title             = 'Remove a disabled user from groups'
    Description       = 'Find the groups that one disabled user is a direct member of, and remove the user from them.'
    Details           = 'Find the groups that one disabled user is a direct member of, and remove the user from them. One item is one user in one group. Remove only direct memberships. Never change dynamic groups, groups synced from on-premises, mail-enabled security groups, distribution lists, role-assignable groups, groups that give licenses or groups in a restricted management administrative unit. List those as skipped, with the reason. Do not delete any user or group. Save the user, group and group ID in the report and log, so a membership can be added back by hand.
The option UserName is required. It is the full sign-in name of one disabled user. Upper and lower case do not matter. If it is empty, matches no user or the user is not disabled, the module stops and changes nothing.'
    Category          = 'M365'
    Author            = 'D2ICT'
    License           = 'MIT'
    # Shows a Draft label. Set it to $false when the module is finished.
    Draft             = $false
    # What is still open. Remove each line when it is done. Draft must stay $true until the list is empty.
    ToDo              = @()
    Version           = '1.0.1'
    Script            = 'Remove-DisabledUserGroups.ps1'
    Mode              = 'Update'
    ReadPermissions   = @('User.Read.All', 'GroupMember.Read.All')
    UpdatePermissions = @('GroupMember.ReadWrite.All')
    MinimumCoreVersion = '0.5.0'
    RequiredModules   = @(
        @{ Name = 'Microsoft.Graph.Authentication'; Version = '2.41.1' }
    )
    Parameters        = @(
        @{ Name = 'UserName'; Label = 'Sign-in name of the disabled user (required)'; Type = 'Text'; Default = ''; Pattern = '[\w''.!#^~+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+'; Hint = 'Type the full sign-in name of one disabled user, such as alex@contoso.com.' }
    )
}
