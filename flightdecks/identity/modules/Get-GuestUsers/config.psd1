@{
    Title             = 'Review Guest Users'
    Description       = 'Lists guest users, when they last signed in, and which ones to review or remove'
    Details           = 'List every guest user with name, email, invitation status, date added, last successful sign-in and whether the account is enabled.
Give a warning for an enabled guest who was added more than 90 days ago and has not signed in successfully in the last 90 days, or has never signed in.
Give a warning for an invitation that has not been accepted after 30 days.
Leave disabled guests out of the warnings, but show them in the list.
Count all guests, enabled guests, inactive guests and invitations not accepted.
Sort warnings first, then the oldest sign-in first, with never signed in at the top.
If the tenant has no Entra ID P1 or P2 license, say that sign-in dates are not available, and do not mark guests as inactive.
Do not change or remove any guest.'
    Category          = 'M365'
    Author            = 'D2ICT'
    License           = 'MIT'
    # Shows a Draft label. Set it to $false when the module is finished.
    Draft             = $false
    # What is still open. Remove each line when it is done. Draft must stay $true until the list is empty.
    ToDo              = @()
    Version           = '1.0.1'
    Script            = 'Get-GuestUsers.ps1'
    Mode              = 'ReadOnly'
    ReadPermissions   = @('User.Read.All', 'AuditLog.Read.All')
    UpdatePermissions = @()
    RequiredModules   = @(
        @{ Name = 'Microsoft.Graph.Authentication'; Version = '2.41.1' }
    )
    Parameters        = @()
}
