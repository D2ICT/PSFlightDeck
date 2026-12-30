function ConvertTo-PlainText {
    # Exchange Online keeps each message as HTML. This gives only the words, to show them and to compare them.
    param([AllowEmptyString()][AllowNull()][string]$Html)
    $text = $Html -replace '(?is)<!--.*?-->|<(style|script|head)\b.*?</\1\s*>', ' '
    $text = $text -replace '(?i)<(br|/p|/div|/li|/tr|/td|/h[1-6])\b[^>]*>', ' ' -replace '<[^>]+>'
    ([Net.WebUtility]::HtmlDecode($text) -replace '\s+', ' ').Trim()
}
