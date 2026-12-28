function Get-License {
    # Every license type that the tenant has, with its unit counts.
    Get-FlightDeckGraphData -Uri 'v1.0/subscribedSkus'
}
