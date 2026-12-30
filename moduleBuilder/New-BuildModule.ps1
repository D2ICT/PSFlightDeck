#Requires -Version 7.6
<#
.SYNOPSIS
  Asks a few questions, then creates a new Flight Deck module with the right folders and files.
.DESCRIPTION
  Nothing is created until you confirm the summary at the end. Press Ctrl+C at any time to stop.
  It never replaces an existing module and never connects to a tenant.
  It reads the list of published versions on GitHub, and says if a newer module builder is available. It sends nothing about you or your modules.
.EXAMPLE
  ./moduleBuilder/New-BuildModule.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '../core/FlightDeck.psm1') -Force
$coreVersion = (Get-FlightDeckConfig).Version
$needed = (Import-PowerShellDataFile (Join-Path $PSScriptRoot 'config.psd1')).MinimumCoreVersion
if ([version]$coreVersion -lt [version]$needed) {
    return Write-Host "This module builder needs core $needed or later, and you have $coreVersion. Follow Get a newer core in core/README.md." -ForegroundColor Yellow
}
Import-Module (Join-Path $PSScriptRoot 'ModuleBuilder.psm1') -Force

function Read-Answer {
    # Asks until the answer passes the check. The check returns what is wrong, or nothing.
    param([Parameter(Mandatory)][string]$Question, [string]$Default, [scriptblock]$Check = {})
    while ($true) {
        $answer = "$(Read-Host ($Default ? "$Question [$Default]" : $Question))".Trim()
        if (!$answer) { $answer = $Default }
        $problem = & $Check $answer
        if (!$problem) { return $answer }
        Write-Host "  $problem" -ForegroundColor Yellow
    }
}

function Read-Choice {
    # Shows a numbered list and returns the chosen value.
    param([Parameter(Mandatory)][string]$Question, [Parameter(Mandatory)][object[]]$Choice)
    Write-Host "`n$Question" -ForegroundColor Cyan
    for ($number = 1; $number -le $Choice.Count; $number++) { Write-Host "  $number. $($Choice[$number - 1].Label)" }
    $answer = Read-Answer 'Number' -Check { param($text) if ($text -notmatch '^\d{1,3}$' -or [int]$text -notin 1..$Choice.Count) { "Type a number from 1 to $($Choice.Count)." } }
    $Choice[[int]$answer - 1].Value
}

Write-Host 'Create a Flight Deck module. Nothing is created until you confirm at the end.' -ForegroundColor Cyan
$notice = @(Get-BuilderNotice -PublishedHash (Get-PublishedHash -Url (Get-FlightDeckConfig).HashFileUrl))
if ($notice) { Write-Host "`n$($notice -join "`n")`n" -ForegroundColor Yellow }
$answer = @{}

$meaning = @{ Get = 'only reports'; Set = 'changes something that exists'; Add = 'adds something to an existing item'; New = 'creates something'; Remove = 'deletes something or takes it away' }
$prefixes = Get-ModulePrefix
$prefix = Read-Choice 'What will the script do? If it does several things, choose the most serious. Remove is the most serious.' @($prefixes.Keys | ForEach-Object { @{ Label = "$_-  $($meaning[$_])"; Value = $_ } })
$answer.Mode = $prefixes[$prefix]

Write-Host "`nName: up to 30 letters, numbers, _ and -. Example: DisabledUserGroups" -ForegroundColor Cyan
$name = Read-Answer "$prefix-" -Check { param($text) Test-NewModuleName -Name (ConvertTo-ModuleName -Prefix $prefix -Name $text) }
$answer.Name = ConvertTo-ModuleName -Prefix $prefix -Name $name

Write-Host "`nDescribe it. Do not use tenant names, email addresses or customer details." -ForegroundColor Cyan
$answer.Title = Read-Answer 'Title (up to 50 characters)' -Check { param($text) Test-AnswerText $text -MaximumLength 50 }
$answer.Description = Read-Answer 'Description (up to 200 characters)' -Check { param($text) Test-AnswerText $text -MaximumLength 200 }
Write-Host 'Details: what it does, what it reports on and what it changes. Your agent builds from this, so be exact:'
Write-Host '  - what each number must count, and if it includes new and disabled accounts'
Write-Host '  - what needs a warning, after how many days, and from which date to count'
Write-Host '  - who to leave out, such as guests, and how to sort each table'
Write-Host 'Example: List each license type with owned, used and unused licenses, most used first.'
Write-Host 'Press Enter on an empty line to finish.'
do {
    $lines = @(while ($line = Read-Host '  ') { $line.Trim() })
    $answer.Details = $lines -join "`n"
    $problem = Test-AnswerText $answer.Details
    if ($problem) { Write-Host "  $problem Type the details again." -ForegroundColor Yellow }
} while ($problem)

$answer.Deck = Read-Choice 'Which flight deck?' @(Get-FlightDeck | ForEach-Object { @{ Label = "$($_.Title)  $($_.Description)"; Value = $_.Id } })
$categoryText = @{ M365 = 'Microsoft 365, including Entra and Exchange'; AD = 'on-premises Active Directory'; Azure = 'Azure resources'; Tool = 'does not need a Microsoft service' }
$answer.Category = Read-Choice 'Which category?' @(Get-ModuleCategory | ForEach-Object { @{ Label = "$_  $($categoryText[$_])"; Value = $_ } })
Write-Host "`nThe author is public on GitHub. Use a name or a company, not an email address." -ForegroundColor Cyan
$answer.Author = Read-Answer 'Author' -Check { param($text) Test-AnswerText $text -MaximumLength 60 }

$access = Read-Choice 'Microsoft Graph permissions. Not sure? Choose 1. Your agent checks them when it builds the module.' @(Get-PermissionChoice -Mode $answer.Mode)
$answer.ReadPermissions = $access.Read
$answer.UpdatePermissions = $access.Update
$answer.RequiredModules = @(Read-Choice 'PowerShell modules it needs' @(Get-RequiredModuleChoice))

Write-Host "`nOptions the tech can set on the module page, such as IncludeGuests. Press Enter when there are no more." -ForegroundColor Cyan
$answer.Parameters = @(
    $used = @()
    while ($option = Read-Answer 'Option name' -Check { param($text) if ($text) { Test-OptionName $text -Used $used } }) {
        $used += $option
        $label = Read-Answer '  Label shown to the tech' -Check { param($text) Test-AnswerText $text -MaximumLength 60 }
        $type = Read-Choice '  Type' @(@{ Label = 'Tick box'; Value = 'Switch' }, @{ Label = 'Text'; Value = 'Text' })
        if ($type -eq 'Switch') { $default = (Read-Answer '  Ticked at the start? y or n' -Default 'n' -Check { param($text) if ($text -notin 'y', 'n') { 'Type y or n.' } }) -eq 'y' }
        $rule = @{}
        if ($type -eq 'Text') {
            $kind = Read-Choice '  What can the tech type? Flight Deck refuses everything else before the script starts.' @(Get-TextRuleChoice)
            $texts = $kind -eq 'List' ? (Read-Answer '  The texts, with a comma between them' -Check { param($text) Test-ChoiceList $text }) : ''
            $canBeEmpty = $kind -ne 'Later' -and (Read-Answer '  Can the tech leave it empty? y or n' -Default 'n' -Check { param($text) if ($text -notin 'y', 'n') { 'Type y or n.' } }) -eq 'y'
            $rule = ConvertTo-TextRule -Kind $kind -List $texts -CanBeEmpty:$canBeEmpty
            $default = Read-Answer '  Text at the start (Enter for none)' -Check { param($text) if ($text) { (Test-AnswerText $text) ?? (Test-OptionValue -Option (@{ Type = 'Text' } + $rule) -Value $text) } }
        }
        @{ Name = $option; Label = $label; Type = $type; Default = $default } + $rule
    }
)

Write-Host "`nSummary" -ForegroundColor Cyan
[pscustomobject][ordered]@{
    Name                 = $answer.Name
    Mode                 = $answer.Mode -eq 'Update' ? 'Can make changes' : 'Report only'
    Title                = $answer.Title
    Description          = $answer.Description
    Details              = $answer.Details
    Deck                 = $answer.Deck
    Category             = $answer.Category
    Author               = $answer.Author
    License              = 'MIT'
    'Read permissions'   = $answer.ReadPermissions ? $answer.ReadPermissions -join ', ' : 'Add later'
    'Update permissions' = $answer.UpdatePermissions ? $answer.UpdatePermissions -join ', ' : ($answer.Mode -eq 'Update' ? 'Add later' : 'None')
    'PowerShell modules' = $answer.RequiredModules ? ($answer.RequiredModules | ForEach-Object { "$($_.Name) $($_.Version)" }) -join ', ' : 'Add later'
    Options              = $answer.Parameters.Name -join ', '
} | Format-List | Out-String | Write-Host
Get-ConnectionWarning -Answer $answer | ForEach-Object { Write-Host "Note: $_" -ForegroundColor Yellow }

$confirm = Read-Answer 'Create this module? y or n' -Check { param($text) if ($text -notin 'y', 'n') { 'Type y or n.' } }
if ($confirm -ne 'y') { return Write-Host 'Stopped. Nothing was created.' }

$ModulePath = New-FlightDeckModule -Answer $answer
Write-Host "`nCreated $ModulePath" -ForegroundColor Green
Write-Host "`nNext, in your AI agent:"
Write-Host "1. Give it access to this folder only, not to core, agents, outputs or the Flight Deck folder:"
Write-Host "  $ModulePath" -ForegroundColor Cyan
Write-Host '2. Give it this instruction:'
Write-Host "  Read SKILL.md in the $($answer.Name) folder and follow every step to build the module. Work only in that folder. Show me your plan before you write any code.`n" -ForegroundColor Cyan
Write-Host 'If your agent cannot run PowerShell, it asks you to run Invoke-Tests.ps1 and paste the output.'
Write-Host 'The module already runs in Flight Deck with sample data and shows a Draft label. To test it, run Invoke-Tests.ps1 in its folder.'
