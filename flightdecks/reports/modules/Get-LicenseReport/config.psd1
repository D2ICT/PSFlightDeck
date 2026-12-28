@{
    Title             = 'List Tenant License Usage'
    Description       = 'Display all our licenses and display in user free license count'
    Details           = 'Grab a list of all our licenses, and sort by license type and number of users Give a report of which users have which license assigned If a user is disabled and has a license, show warning'
    Category          = 'M365'
    Author            = 'D2ICT'
    License           = 'MIT'
    # Shows a Draft label. Set it to $false when the module is finished.
    Draft             = $false
    # What is still open. Remove each line when it is done. Draft must stay $true until the list is empty.
    ToDo              = @()
    Version           = '1.0.1'
    Script            = 'Get-LicenseReport.ps1'
    Mode              = 'ReadOnly'
    ReadPermissions   = @('User.Read.All', 'LicenseAssignment.Read.All')
    UpdatePermissions = @()
    RequiredModules   = @(
        @{ Name = 'Microsoft.Graph.Authentication'; Version = '2.41.1' }
    )
    Parameters        = @()
}
