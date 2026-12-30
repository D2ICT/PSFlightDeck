#Requires -Version 7.6
<#
.SYNOPSIS
  Creates new Flight Deck modules with the right folders and files, from your answers or from a CSV file.
.DESCRIPTION
  Answer a few questions to create one module, or choose a CSV file with one module in each row.
  The whole CSV file is checked first. If a row is not correct, nothing is created.
  No module is created until you confirm its summary. Press Ctrl+C at any time to stop.
  It never replaces an existing module and never connects to a tenant.
  It reads the list of published versions on GitHub, and says if a newer module builder is available. It sends nothing about you or your modules.
.PARAMETER CsvPath
  A CSV file with one module in each row. moduleBuilder/README.md lists the columns, and modules-example.csv is an example.
.EXAMPLE
  ./moduleBuilder/New-BuildModule.ps1
.EXAMPLE
  ./moduleBuilder/New-BuildModule.ps1 -CsvPath ./my-modules.csv
#>
[CmdletBinding()]
param([string]$CsvPath)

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

function Test-CsvPath {
    param([AllowEmptyString()][string]$Path)
    if (!$Path -or !(Test-Path -LiteralPath $Path -PathType Leaf)) { return 'This file was not found. Type the full path of the CSV file.' }
    if ([IO.Path]::GetExtension($Path) -ne '.csv') { 'This is not a CSV file. In Excel, choose Save As and then CSV UTF-8.' }
}

function Show-ModuleSummary {
    # What the module will be, before the tech accepts it.
    param([Parameter(Mandatory)][hashtable]$Answer, [string]$Heading = 'Summary')
    Write-Host "`n$Heading" -ForegroundColor Cyan
    [pscustomobject][ordered]@{
        Name                 = $Answer.Name
        Mode                 = $Answer.Mode -eq 'Update' ? 'Can make changes' : 'Report only'
        Title                = $Answer.Title
        Description          = $Answer.Description
        Details              = $Answer.Details
        Deck                 = $Answer.Deck
        Category             = $Answer.Category
        Author               = $Answer.Author
        License              = 'MIT'
        'Read permissions'   = $Answer.ReadPermissions ? $Answer.ReadPermissions -join ', ' : 'Add later'
        'Update permissions' = $Answer.UpdatePermissions ? $Answer.UpdatePermissions -join ', ' : ($Answer.Mode -eq 'Update' ? 'Add later' : 'None')
        'PowerShell modules' = $Answer.RequiredModules ? ($Answer.RequiredModules | ForEach-Object { "$($_.Name) $($_.Version)" }) -join ', ' : 'Add later'
        Options              = $Answer.ToDo ? 'Your agent adds them from Details' : ($Answer.Parameters.Name -join ', ')
    } | Format-List | Out-String | Write-Host
    Get-ConnectionWarning -Answer $Answer | ForEach-Object { Write-Host "Note: $_" -ForegroundColor Yellow }
}

function New-ModuleFromCsv {
    # Checks the whole file first, and stops if anything is wrong. Then it shows one module at a time, and creates it after a y.
    param([Parameter(Mandatory)][string]$Path)
    try { $list = @(Import-ModuleList -Path (Convert-Path -LiteralPath $Path)) }
    catch { return Write-Host "$($_.Exception.Message) Nothing was created." -ForegroundColor Yellow }
    $wrong = @($list | Where-Object Problems)
    if ($wrong) {
        Write-Host "`nCorrect these in the file, then start again. Row is the row number in Excel." -ForegroundColor Yellow
        foreach ($item in $wrong) { foreach ($problem in $item.Problems) { Write-Host "  Row $($item.Row), $($item.Name ? $item.Name : 'no name'). $problem" -ForegroundColor Yellow } }
        return Write-Host "Stopped. $($wrong.Count) of $($list.Count) rows need a correction. Nothing was created."
    }
    Write-Host "`nThe file is complete: $($list.Count) row$($list.Count -eq 1 ? '' : 's') checked, no problems found."

    if ($list | Where-Object { !$_.Existing -and !$_.Answer.Author }) {
        Write-Host "`nThe author is public on GitHub. Use a name or a company, not an email address." -ForegroundColor Cyan
        $author = Read-Answer 'Author, for every row without one' -Check { param($text) Test-AnswerText $text -MaximumLength 60 }
        foreach ($item in $list | Where-Object { !$_.Answer.Author }) { $item.Answer.Author = $author }
    }

    $created = @()
    $skipped = $existing = $place = 0
    foreach ($item in $list) {
        $place++
        if ($item.Existing) {
            Write-Host "`n$($item.Name) already exists in the $($item.Existing) deck. Going on to the next row." -ForegroundColor Yellow
            $existing++
            continue
        }
        Show-ModuleSummary -Answer $item.Answer -Heading "Module $place of $($list.Count), row $($item.Row) in Excel"
        $confirm = Read-Answer 'Create this module? y, n for the next one, or q to stop' -Check { param($text) if ($text -notin 'y', 'n', 'q') { 'Type y, n or q.' } }
        if ($confirm -eq 'q') { break }
        if ($confirm -eq 'n') { $skipped++; continue }
        try { $created += New-FlightDeckModule -Answer $item.Answer }
        catch {
            Write-Host "$($item.Name) was not created. $($_.Exception.Message)" -ForegroundColor Red
            break
        }
        Write-Host "Created $($created[-1])" -ForegroundColor Green
    }
    $rest = $list.Count - $created.Count - $skipped - $existing
    Write-Host "`nCreated: $($created.Count). Skipped: $skipped. Already existed: $existing. Not done: $rest." -ForegroundColor Cyan
    if (!$created) { return }
    Write-Host "`nNext, in your AI agent, build one module at a time:"
    Write-Host '1. Give it access to the folder of that module only, not to core, agents, outputs or the Flight Deck folder.'
    Write-Host '2. Give it this instruction, with the name of the module:'
    Write-Host "  Read SKILL.md in the $(Split-Path $created[0] -Leaf) folder and follow every step to build the module. Work only in that folder. Show me your plan before you write any code.`n" -ForegroundColor Cyan
    Write-Host 'The modules already run in Flight Deck with sample data and show a Draft label. You can use the same file again later.'
}

Write-Host 'Create Flight Deck modules. Each one is created only after you confirm its summary.' -ForegroundColor Cyan
$notice = @(Get-BuilderNotice -PublishedHash (Get-PublishedHash -Url (Get-FlightDeckConfig).HashFileUrl))
if ($notice) { Write-Host "`n$($notice -join "`n")`n" -ForegroundColor Yellow }
if ($CsvPath) {
    $problem = Test-CsvPath $CsvPath
    if ($problem) { return Write-Host "$CsvPath. $problem" -ForegroundColor Yellow }
}
elseif ((Read-Choice 'How do you want to start?' @(@{ Label = 'Answer the questions, for one module'; Value = 'Questions' }, @{ Label = 'Read a CSV file, for one or more modules'; Value = 'Csv' })) -eq 'Csv') {
    # Copy as path in Windows puts the path in quotes.
    $CsvPath = (Read-Answer 'Path of the CSV file' -Check { param($text) Test-CsvPath $text.Trim('"', "'") }).Trim('"', "'")
}
if ($CsvPath) { return New-ModuleFromCsv -Path $CsvPath }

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

Show-ModuleSummary -Answer $answer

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
