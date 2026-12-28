function Get-ModuleItem {
    # Every user that has a license, with only the fields that the report uses.
    Get-FlightDeckGraphData -Uri 'v1.0/users?$select=id,displayName,userPrincipalName,accountEnabled,assignedLicenses&$top=999' |
        Where-Object { $_.assignedLicenses }
}
