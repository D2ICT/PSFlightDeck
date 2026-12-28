@{
    Title             = 'Track groups with disabled users'
    Description       = 'Finds groups that still contain blocked accounts'
    Details           = 'Blocked accounts often stay in groups after someone leaves. This lists each one, so you can check who still has a link to group email and files. It changes nothing.'
    Category          = 'M365'
    Author            = 'PSFlightDeck'
    License           = 'MIT'
    Version           = '1.1.1'
    Script            = 'Get-DisabledUserGroups.ps1'
    Mode              = 'ReadOnly'
    ReadPermissions   = @('GroupMember.Read.All', 'User.Read.All')
    UpdatePermissions = @()
    RequiredModules   = @(
        @{ Name = 'Microsoft.Graph.Authentication'; Version = '2.41.1' }
    )
    Parameters        = @(
        @{ Name = 'IncludeGuests'; Label = 'Include guest accounts'; Type = 'Switch'; Default = $false }
    )
}
