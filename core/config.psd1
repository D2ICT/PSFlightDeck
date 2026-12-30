@{
    # Shown at the bottom of the left menu.
    Version              = '0.6.0'

    # Where the published FILEHASHES.txt is. If it is empty or cannot be reached, every module shows "Not checked".
    HashFileUrl          = 'https://raw.githubusercontent.com/D2ICT/PSFlightDeck/main/FILEHASHES.txt'

    # An idle tenant session is closed after this many minutes. A running script does not count as idle.
    IdleMinutes          = 60

    # The same for a session that can make changes. It also closes when the changes are finished.
    ChangeIdleMinutes    = 15

    # Asked for at every sign-in, as well as the permissions the modules need.
    # They let Flight Deck confirm the tenant and see whether the account can make changes.
    ReadPermissions      = @('User.Read', 'RoleManagement.Read.Directory')

    # The versions Flight Deck was tested with.
    RequiredModules      = @(
        @{ Name = 'Pode'; Version = '2.14.2' }
        @{ Name = 'Pode.Web'; Version = '1.0.0' }
        @{ Name = 'Microsoft.Graph.Authentication'; Version = '2.41.1' }
    )

    # Needed only by modules that use Exchange Online, so Flight Deck starts without it.
    ExchangeModule       = @{ Name = 'ExchangeOnlineManagement'; Version = '3.10.1' }

    # Loaded at every Exchange Online sign-in, as well as the commands the modules need.
    # They let Flight Deck confirm the tenant and see whether the account can make changes.
    ExchangeReadCommands = @('Get-AcceptedDomain', 'Get-ManagementRoleAssignment')
}
