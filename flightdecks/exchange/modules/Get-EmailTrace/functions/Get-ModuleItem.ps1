function Get-ModuleItem {
    # The messages that match, one for each recipient. Exchange Online gives 5000 at most, and 10 days at most in one request.
    param(
        [string]$SenderAddress,
        [string]$RecipientAddress,
        [string]$Subject,
        [Parameter(Mandatory)][int]$Days,
        [Parameter(Mandatory)][int]$Limit
    )
    $now = [datetime]::UtcNow
    $filter = @{ StartDate = $now.AddDays(-$Days); EndDate = $now; ResultSize = $Limit }
    if ($SenderAddress) { $filter.SenderAddress = $SenderAddress }
    if ($RecipientAddress) { $filter.RecipientAddress = $RecipientAddress }
    if ($Subject) { $filter.Subject = $Subject; $filter.SubjectFilterType = 'Contains' }
    Get-MessageTraceV2 @filter -ErrorAction Stop
}
