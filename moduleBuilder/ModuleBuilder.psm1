# The parts of the module builder that do not talk to the tech: check answers and write files.
# New-BuildModule.ps1 asks the questions. The names, categories and limits come from core/FlightDeck.psm1.

$script:FlightDeckRoot = Split-Path $PSScriptRoot
Import-Module (Join-Path $script:FlightDeckRoot 'core/FlightDeck.psm1')

# Names that Flight Deck or PowerShell already uses on every script.
$script:ReservedParameter = @('Tenant', 'LogPath', 'ReportPath') + [Management.Automation.Cmdlet]::CommonParameters + [Management.Automation.Cmdlet]::OptionalCommonParameters

# Options in a CSV file are plain text in Details, so the agent adds them. The Draft label stays until that is done.
$script:OptionToDo = 'Add the options that Details describes to Parameters and to the script. Give each text option a rule. If there are no options, remove this line.'

function ConvertTo-ModuleName {
    # Joins the prefix and name, and makes the first letter a capital. A prefix typed again with the name is dropped.
    param([Parameter(Mandatory)][string]$Prefix, [AllowEmptyString()][string]$Name)
    $rest = $Name.Trim() -replace "^$Prefix-"
    if ($rest) { $rest = $rest.Substring(0, 1).ToUpperInvariant() + $rest.Substring(1) }
    "$Prefix-$rest"
}

function Test-NewModuleName {
    # Returns what is wrong, or nothing.
    param([AllowEmptyString()][string]$Name)
    $problem = Test-ModuleName -Name $Name
    if ($problem) { return $problem }
    $existing = Get-FlightDeckModule | Where-Object Name -EQ $Name
    if ($existing) { "$Name already exists in the $($existing.Deck) deck. Names must be unique across all decks, because run folders use them." }
}

function Test-AnswerText {
    # Returns what is wrong with a text answer, or nothing.
    param([AllowEmptyString()][string]$Text, [int]$MaximumLength)
    if (!$Text.Trim()) { return 'This cannot be empty.' }
    if ($MaximumLength -and $Text.Length -gt $MaximumLength) { return "This has $($Text.Length) characters. The limit is $MaximumLength." }
    if ($Text.Contains('#>') -or $Text.Contains('<#')) { return 'This cannot contain <# or #>, because it is also used as a comment in the script.' }
    $found = @(Find-TenantDetail -Text $Text)
    if ($found) { "This contains $($found -join ', '). Do not use real email addresses or domains. Use contoso.com in examples." }
}

function Get-PermissionChoice {
    # The answers to the question about Microsoft Graph access. The starter permissions cover users and group members.
    # Every sign-in already asks for the two read permissions, so a customer has nothing new to approve for them.
    param([Parameter(Mandatory)][string]$Mode)
    $read = 'User.Read.All', 'GroupMember.Read.All'
    $update = 'User.ReadWrite.All', 'GroupMember.ReadWrite.All'
    @{ Label = "ReadOnly Graph access   $($read -join ', ')"; Value = @{ Read = $read; Update = @() } }
    if ($Mode -eq 'Update') { @{ Label = "ReadWrite Graph access  the same, and $($update -join ', ')"; Value = @{ Read = $read; Update = $update } } }
    @{ Label = 'I will add later        SKILL.md tells your agent how to find them'; Value = @{ Read = @(); Update = @() } }
}

function Get-RequiredModuleChoice {
    $graph = (Get-FlightDeckConfig).RequiredModules | Where-Object Name -EQ 'Microsoft.Graph.Authentication'
    @{ Label = "$($graph.Name) $($graph.Version)"; Value = @($graph) }
    @{ Label = 'I will add later'; Value = @() }
}

function Get-TextRuleChoice {
    # What a tech can type in a text option. The rules for the config are made here, so that nobody has to write a pattern.
    @{ Label = 'Not sure. My agent suggests a rule, and I approve it in the plan'; Value = 'Later' }
    @{ Label = 'One of a list of texts, such as All, Enabled or Disabled'; Value = 'List' }
    @{ Label = 'A sign-in name or email address, such as alex@contoso.com'; Value = 'SignInName' }
    @{ Label = 'A whole number'; Value = 'Number' }
}

function ConvertTo-TextRule {
    # The Choices, or the Pattern and Hint, for one of the answers above. Later gives nothing, and adds a line to the ToDo list.
    param([Parameter(Mandatory)][ValidateSet('Later', 'List', 'SignInName', 'Number')][string]$Kind, [AllowEmptyString()][string]$List, [switch]$CanBeEmpty)
    if ($Kind -eq 'Later') { return @{} }
    if ($Kind -eq 'List') {
        $texts = @($List -split ',' | ForEach-Object Trim | Where-Object { $_ } | Select-Object -Unique)
        return @{ Choices = @($texts) + @($CanBeEmpty ? '' : @()) }
    }
    $pattern, $hint = switch ($Kind) {
        'SignInName' { "[\w'.!#^~+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+", 'Type a full sign-in name, such as alex@contoso.com.' }
        'Number' { '[0-9]{1,9}', 'Type a whole number, such as 90.' }
    }
    if ($CanBeEmpty) { return @{ Pattern = "($pattern)?"; Hint = "$hint Or leave it empty." } }
    @{ Pattern = $pattern; Hint = $hint }
}

function Test-ChoiceList {
    # The list that a person types for the question above, with a comma between the texts.
    param([AllowEmptyString()][string]$Text)
    if (!($Text -split ',' | Where-Object { $_.Trim() })) { return 'Type at least one text.' }
    Test-AnswerText $Text
}

function Get-TextRuleSummary {
    # What the option accepts, in one phrase for the agent's guide.
    param([Parameter(Mandatory)][hashtable]$Option)
    if ($Option.Type -ne 'Text') { return 'tick box' }
    if ($Option.Choices) { return "text, one of: $(($Option.Choices | ForEach-Object { $_ ? $_ : 'empty' }) -join ', ')" }
    if ($Option.Pattern) { return "text. $($Option.Hint)" }
    'text. No rule yet. See the ToDo list in `config.psd1`'
}

function Get-ModuleToDo {
    # What is still open in the config. Flight Deck refuses to treat the module as finished while this list has entries.
    param([Parameter(Mandatory)][hashtable]$Answer)
    if ($Answer.ReadPermissions) { 'Check the starter read permissions. Keep only what the module needs, and add what is missing.' }
    else { 'Find the read permissions that the module needs, and add them to ReadPermissions.' }
    if ($Answer.Mode -eq 'Update') {
        if ($Answer.UpdatePermissions) { 'Check the starter update permissions. Keep only what the module needs, and add what is missing.' }
        else { 'Find the update permissions that the module needs, and add them to UpdatePermissions.' }
    }
    foreach ($option in $Answer.Parameters | Where-Object { $_.Type -eq 'Text' -and !$_.Pattern -and !$_.Choices }) { "Add Choices, or a Pattern and a Hint, to the option $($option.Name). They say what the tech can type." }
    if (!$Answer.RequiredModules) { 'Add the PowerShell modules that the module needs to RequiredModules. Leave it empty if it needs none.' }
    $Answer.ToDo | Where-Object { $_ }
}

function Test-OptionName {
    param([AllowEmptyString()][string]$Name, [AllowEmptyCollection()][string[]]$Used = @())
    if ($Name -notmatch '^[A-Za-z][A-Za-z0-9]*$') { return 'Use letters and numbers only, starting with a letter.' }
    if ($Name -in $script:ReservedParameter) { return "$Name is already used by Flight Deck or PowerShell." }
    if ($Name -in $Used) { return "$Name is already in the list." }
}

function Get-ConnectionWarning {
    # What Flight Deck cannot do yet for this module. It can still be created.
    param([Parameter(Mandatory)][hashtable]$Answer)
    switch ($Answer.Category) {
        'AD' { 'Flight Deck cannot sign in to on-premises Active Directory yet, so this module cannot run.' }
        'Azure' { 'Flight Deck cannot sign in to Azure yet, so this module cannot run.' }
        'Tool' { 'Every run still needs a connected tenant, even for a tool.' }
    }
}

function ConvertTo-PowerShellText {
    param([AllowEmptyString()][string]$Text)
    "'$([Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Text))'"
}

function ConvertTo-ConfigText {
    # Writes config.psd1. Every answer is quoted, so that it cannot run as code.
    param([Parameter(Mandatory)][hashtable]$Answer)
    $list = { param($Items) $Items ? "@($(($Items | ForEach-Object { ConvertTo-PowerShellText $_ }) -join ', '))" : '@()' }
    $required = @($Answer.RequiredModules | Where-Object { $_ } | ForEach-Object { "        @{ Name = $(ConvertTo-PowerShellText $_.Name); Version = $(ConvertTo-PowerShellText $_.Version) }" })
    $options = @($Answer.Parameters | Where-Object { $_ } | ForEach-Object {
            $default = $_.Type -eq 'Switch' ? ($_.Default ? '$true' : '$false') : (ConvertTo-PowerShellText $_.Default)
            $rule = $_.Choices ? "; Choices = $(& $list $_.Choices)" : ($_.Pattern ? "; Pattern = $(ConvertTo-PowerShellText $_.Pattern); Hint = $(ConvertTo-PowerShellText $_.Hint)" : '')
            "        @{ Name = $(ConvertTo-PowerShellText $_.Name); Label = $(ConvertTo-PowerShellText $_.Label); Type = $(ConvertTo-PowerShellText $_.Type); Default = $default$rule }"
        })
    @(
        '@{'
        foreach ($field in 'Title', 'Description', 'Details', 'Category', 'Author') { "    $($field.PadRight(17)) = $(ConvertTo-PowerShellText $Answer.$field)" }
        "    License           = 'MIT'"
        '    # Shows a Draft label. Set it to $false when the module is finished.'
        '    Draft             = $true'
        '    # What is still open. Remove each line when it is done. Draft must stay $true until the list is empty.'
        '    ToDo              = @('
        Get-ModuleToDo -Answer $Answer | ForEach-Object { "        $(ConvertTo-PowerShellText $_)" }
        '    )'
        "    Version           = '0.1.0'"
        "    Script            = $(ConvertTo-PowerShellText "$($Answer.Name).ps1")"
        "    Mode              = $(ConvertTo-PowerShellText $Answer.Mode)"
        "    ReadPermissions   = $(& $list $Answer.ReadPermissions)"
        "    UpdatePermissions = $(& $list $Answer.UpdatePermissions)"
        # Older versions of core do not check the text of an option, or do not have the approved list of changes.
        if ($Answer.Parameters | Where-Object { $_.Type -eq 'Text' }) { "    MinimumCoreVersion = '0.5.0'" }
        elseif ($Answer.Mode -eq 'Update') { "    MinimumCoreVersion = '0.4.0'" }
        if ($required) { '    RequiredModules   = @('; $required; '    )' } else { '    RequiredModules   = @()' }
        if ($options) { '    Parameters        = @('; $options; '    )' } else { '    Parameters        = @()' }
        '}'
    ) -join "`n"
}

function Select-TemplateBlock {
    # Keeps the lines between <!-- report --> and <!-- /report --> only for report modules, and the same for update.
    # Removes <!-- template ... --> comments, which are for people who change the template.
    param([Parameter(Mandatory)][string]$Text, [Parameter(Mandatory)][ValidateSet('report', 'update')][string]$Kind)
    $other = $Kind -eq 'report' ? 'update' : 'report'
    $Text = [regex]::Replace($Text, "(?s)<!-- $other -->\n.*?<!-- /$other -->\n", '')
    $Text = [regex]::Replace($Text, "<!-- /?$Kind -->\n", '')
    [regex]::Replace($Text, '(?s)<!-- template.*?-->\n+', '')
}

function Expand-Template {
    # Replaces each {{Name}} in one pass, so that an answer containing {{...}} is left as it was typed.
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][hashtable]$Value, [Parameter(Mandatory)][string]$Kind)
    $text = Select-TemplateBlock -Kind $Kind -Text ([IO.File]::ReadAllText((Join-Path $PSScriptRoot $Name)).Replace("`r`n", "`n"))
    [regex]::Replace($text, '\{\{(\w+)\}\}', { param($match) if (!$Value.ContainsKey($match.Groups[1].Value)) { throw "The template $Name uses $($match.Value), which has no value." }; $Value[$match.Groups[1].Value] })
}

function ConvertTo-ModuleTitle {
    # Makes a title from the module name, for a row without one. Get-UserMfaStatus gives User MFA Status.
    param([Parameter(Mandatory)][string]$Name)
    $prefix, $rest = $Name -split '-', 2
    $words = ($rest -creplace '(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])', ' ' -replace '[_-]+', ' ').Trim()
    foreach ($term in 'MFA', 'DNS', 'LAPS', 'BitLocker', 'OneDrive', 'SharePoint', 'Sign-in') {
        # Bit Locker and Sign In were split above, so a space or - inside the term is optional here.
        $pattern = ($term -creplace '-|(?<=[a-z])(?=[A-Z])', '[ -]?')
        $words = $words -replace "\b$pattern(s?)\b", "$term`$1"
    }
    $prefix -eq 'Get' ? $words : "$prefix $words"
}

function Read-CsvText {
    # Reads a CSV file that can still be open in Excel. Excel saves it as UTF-8 or in the older Windows format, so both work.
    param([Parameter(Mandatory)][string]$Path)
    $stream = [IO.FileStream]::new($Path, 'Open', 'Read', 'ReadWrite, Delete')
    try {
        $memory = [IO.MemoryStream]::new()
        $stream.CopyTo($memory)
    }
    finally { $stream.Dispose() }
    $bytes = $memory.ToArray()
    try { $text = [Text.UTF8Encoding]::new($false, $true).GetString($bytes) }
    catch [Text.DecoderFallbackException] { $text = [Text.Encoding]::GetEncoding(1252).GetString($bytes) }
    $text.TrimStart([char]0xFEFF)
}

function Import-ModuleList {
    # Reads a CSV file with one module in each row, and checks every row. It creates nothing.
    # Returns one object for each row: its number in Excel, the answers, the problems, and the deck if the module exists already.
    param([Parameter(Mandatory)][string]$Path)
    $text = Read-CsvText -Path $Path
    # Excel uses a semicolon in some countries.
    $header = ($text -split '\r?\n', 2)[0]
    $delimiter = $header.Split(';').Count -gt $header.Split(',').Count ? ';' : ','
    # PowerShell skips a first line that starts with #, so a first column named #, such as a row number, gets another name.
    if ($text.StartsWith('#')) { $text = "Number$($text.Substring(1))" }
    try { $rows = @($text | ConvertFrom-Csv -Delimiter $delimiter) }
    catch { throw "This file cannot be read as CSV. In Excel, save the sheet as CSV UTF-8. $($_.Exception.Message)" }
    if (!$rows) { throw 'This file has no rows. The first line must have the column names, and each line after it is one module.' }

    # The columns can be in any order. Letter case and spaces in the names do not matter.
    $columns = @{}
    foreach ($column in $rows[0].PSObject.Properties.Name) { $columns[($column -replace '[^A-Za-z]').ToLowerInvariant()] = $column }
    $missing = @('Script name', 'Description', 'FlightDeck', 'Details' | Where-Object { !$columns.ContainsKey(($_ -replace ' ').ToLowerInvariant()) })
    if ($missing) { throw "This file does not have the column$($missing.Count -eq 1 ? '' : 's') $($missing -join ', '). The first line must have the column names." }

    $decks = @(Get-FlightDeck)
    $existing = @{}
    foreach ($module in Get-FlightDeckModule) { $existing[$module.Name] = $module.Deck }
    $starter = @(Get-PermissionChoice -Mode 'ReadOnly')[0].Value
    $required = @(@(Get-RequiredModuleChoice)[0].Value)
    $number = 1
    $list = @(foreach ($row in $rows) {
            $number++
            $cell = @{}
            foreach ($key in 'scriptname', 'title', 'description', 'flightdeck', 'details', 'mode', 'needs', 'category', 'author') {
                $cell[$key] = $columns.ContainsKey($key) ? "$($row.PSObject.Properties[$columns[$key]].Value)".Trim() : ''
            }
            # Excel can save empty rows at the end of a sheet. A row with only a number in it is empty too.
            if (!($cell.Values | Where-Object { $_ })) { continue }
            $problems = @()

            $name = $cell.scriptname -replace '\.ps1$'
            $prefix = @((Get-ModulePrefix).Keys) | Where-Object { $name -like "$_-*" }
            if ($prefix) { $name = ConvertTo-ModuleName -Prefix $prefix -Name $name }
            $problem = $name ? (Test-ModuleName -Name $name) : 'This cannot be empty.'
            if ($problem) { $problems += "Script name: $problem" }

            # The prefix sets the mode, so the Mode column can only agree with it.
            $mode = $prefix ? (Get-ModulePrefix)[$prefix] : ''
            if ($cell.mode -and $cell.mode -notin 'Report', 'ReadOnly', 'Change', 'Update') { $problems += 'Mode: Use Report or Change, or leave it empty.' }
            elseif ($cell.mode -and $mode -and ($cell.mode -in 'Report', 'ReadOnly') -ne ($mode -eq 'ReadOnly')) {
                $problems += "Mode: $($cell.mode) does not match the prefix $prefix-. Get- only reports. The other prefixes make changes."
            }

            $title = $cell.title ? $cell.title : ($problem ? '' : (ConvertTo-ModuleTitle -Name $name))
            if ($title) { $problem = Test-AnswerText $title -MaximumLength 50; if ($problem) { $problems += "Title: $problem" } }
            $description = $cell.description -replace '\s*[\r\n]+\s*', ' '
            $problem = Test-AnswerText $description -MaximumLength 200
            if ($problem) { $problems += "Description: $problem" }

            $details = @($cell.details -split '\r?\n|\r' | ForEach-Object Trim | Where-Object { $_ })
            $problem = Test-AnswerText ($details -join "`n")
            if ($problem) { $problems += "Details: $problem" }
            # The agent sees only the details, so a need such as Intune goes there too, unless they already name it.
            if ($cell.needs -and $cell.needs -notin 'Any', 'None') {
                $problem = Test-AnswerText $cell.needs
                if ($problem) { $problems += "Needs: $problem" }
                elseif (!($details -join "`n").Contains($cell.needs, 'OrdinalIgnoreCase')) { $details += "Needs $($cell.needs -replace '\s*[\r\n]+\s*', ', ')." }
            }

            $deck = $decks | Where-Object { $cell.flightdeck -and ($_.Id -eq $cell.flightdeck -or $_.Title -eq $cell.flightdeck) } | Select-Object -First 1
            if (!$deck) { $problems += "FlightDeck: $($cell.flightdeck ? "There is no deck $($cell.flightdeck)." : 'This cannot be empty.') Use one of these: $($decks.Title -join ', ')." }
            $category = $cell.category ? (@(Get-ModuleCategory) | Where-Object { $_ -eq $cell.category }) : 'M365'
            if (!$category) { $problems += "Category: Use $((Get-ModuleCategory) -join ', '), or leave it empty for M365." }
            if ($cell.author) { $problem = Test-AnswerText $cell.author -MaximumLength 60; if ($problem) { $problems += "Author: $problem" } }

            [pscustomobject]@{
                Row      = $number
                Name     = $name
                Existing = $name -and $existing.ContainsKey($name) ? $existing[$name] : ''
                Problems = $problems
                Answer   = @{
                    Name = $name; Mode = $mode; Title = $title; Description = $description; Details = $details -join "`n"
                    Deck = "$($deck.Id)"; Category = "$category"; Author = $cell.author
                    ReadPermissions = $starter.Read; UpdatePermissions = @(); RequiredModules = $required; Parameters = @()
                    ToDo = @(if ($details -match '\b(options?|switch)\b') { $script:OptionToDo })
                }
            }
        })
    if (!$list) { throw 'Every row in this file is empty.' }
    foreach ($group in $list | Where-Object Name | Group-Object Name | Where-Object Count -GT 1) {
        foreach ($item in $group.Group) { $item.Problems += "Script name: $($item.Name) is in rows $($group.Group.Row -join ' and '). Each name can be used once." }
    }
    $list
}

function New-FlightDeckModule {
    # Creates the module folder and adds it to the deck's README. Returns the folder path.
    # If anything fails, the new folder is removed, so that a half-made module is never left in a deck.
    param([Parameter(Mandatory)][hashtable]$Answer)
    $problem = Test-NewModuleName -Name $Answer.Name
    if ($problem) { throw $problem }
    $DeckPath = Join-Path $script:FlightDeckRoot 'flightdecks' $Answer.Deck
    if (!(Test-Path $DeckPath -PathType Container)) { throw "The deck $($Answer.Deck) does not exist. Choose a folder in flightdecks." }
    $ModulePath = Join-Path $DeckPath 'modules' $Answer.Name
    if (Test-Path $ModulePath) { throw "$ModulePath already exists. Choose another name." }

    $isUpdate = $Answer.Mode -eq 'Update'
    $options = @($Answer.Parameters | Where-Object { $_ })
    $bullets = { param($Items, $None) $Items ? (($Items | ForEach-Object { "- $_" }) -join "`n") : $None }
    $details = @($Answer.Details -split '\r?\n' | Where-Object { $_.Trim() })
    $kind = $isUpdate ? 'update' : 'report'
    $value = @{
        Name              = $Answer.Name
        Deck              = $Answer.Deck
        Title             = $Answer.Title
        Description       = $Answer.Description
        Details           = ($details.Count -gt 1 ? (& $bullets $details) : "$details")
        Category          = $Answer.Category
        Author            = $Answer.Author
        SkillName         = ($Answer.Name.ToLowerInvariant() -replace '[_-]+', '-')
        SkillDescription  = (ConvertTo-Json "Build or change the Flight Deck module $($Answer.Name). $($Answer.Description)" -Compress)
        ModeText          = $isUpdate ? 'Can make changes. Flight Deck runs it three times: a report, a preview and then the changes that the tech approves.' : 'Report only. It must never change anything.'
        ReadPermissions   = & $bullets @($Answer.ReadPermissions | Where-Object { $_ }) 'Not added yet.'
        UpdatePermissions = & $bullets @($Answer.UpdatePermissions | Where-Object { $_ }) ($isUpdate ? 'Not added yet.' : 'None.')
        RequiredModules   = & $bullets @($Answer.RequiredModules | Where-Object { $_ } | ForEach-Object { "$($_.Name) $($_.Version) or later" }) 'Not added yet.'
        Options           = & $bullets @($options | ForEach-Object { "$($_.Label) (``$($_.Name)``): $(Get-TextRuleSummary $_)" }) 'None.'
        Limits            = & $bullets @(Get-ConnectionWarning -Answer $Answer) 'None.'
        Parameters        = -join ($options | ForEach-Object { ",`n    [$($_.Type -eq 'Switch' ? 'switch' : 'string')]`$$($_.Name)" })
    }
    $files = [ordered]@{ 'config.psd1' = (ConvertTo-ConfigText -Answer $Answer) + "`n" }
    $templates = [ordered]@{
        "$($Answer.Name).ps1"             = "templates/script-$kind.ps1.txt"
        'Invoke-Tests.ps1'                = 'templates/Invoke-Tests.ps1.txt'
        'README.md'                       = 'templates/README.md.txt'
        'SKILL.md'                        = 'SKILL.md'
        'CHANGELOG.md'                    = 'templates/CHANGELOG.md.txt'
        'functions/Get-ModuleItem.ps1'    = $isUpdate ? 'templates/Get-ModuleItem-update.ps1.txt' : 'templates/Get-ModuleItem.ps1.txt'
        'functions/Test-ModuleItem.ps1'   = $isUpdate ? 'templates/Test-ModuleItem-update.ps1.txt' : 'templates/Test-ModuleItem.ps1.txt'
        "tests/$($Answer.Name).Tests.ps1" = "templates/tests-$kind.ps1.txt"
    }
    if ($isUpdate) { $templates['functions/Update-ModuleItem.ps1'] = 'templates/Update-ModuleItem.ps1.txt' }
    foreach ($file in $templates.Keys) { $files[$file] = Expand-Template $templates[$file] $value -Kind $kind }

    try {
        foreach ($file in $files.Keys) {
            $path = Join-Path $ModulePath $file
            [void][IO.Directory]::CreateDirectory((Split-Path $path))
            [IO.File]::WriteAllText($path, $files[$file])
        }
        $problem = Test-ModuleConfig -Config (Import-PowerShellDataFile (Join-Path $ModulePath 'config.psd1')) -ModulePath $ModulePath
        if ($problem) { throw "The new module does not follow the rules. $problem" }
    }
    catch {
        if (Test-Path $ModulePath) { Remove-Item $ModulePath -Recurse -Force }
        throw
    }
    Add-DeckReadmeRow -DeckPath $DeckPath -Name $Answer.Name -Description $Answer.Description
    $ModulePath
}

function Add-DeckReadmeRow {
    # Adds the module to the table in the deck's README. Warns if the README has no place for it.
    param([Parameter(Mandatory)][string]$DeckPath, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Description)
    $path = Join-Path $DeckPath 'README.md'
    $text = (Test-Path $path) ? [IO.File]::ReadAllText($path).Replace("`r`n", "`n") : ''
    $row = "| $Name | $($Description.Replace('|', '\|')) |"
    $table = [regex]::Match($text, '(?m)^\| Module \|.*\n\|[-| ]+\|(\n\|.*)*')
    if ($table.Success) { $text = $text.Insert($table.Index + $table.Length, "`n$row") }
    elseif ($text -match '(?m)^None yet\.$') { $text = $text.Replace('None yet.', "| Module | What it does |`n|---|---|`n$row") }
    else { return Write-Warning "Add $Name to $path yourself. It has no module table." }
    [IO.File]::WriteAllText($path, $text)
}

function Get-BuilderNotice {
    # What to say about the builder's own files before the questions. It only informs, and never changes a file.
    param([AllowNull()]$PublishedHash)
    if (!$PublishedHash) { return 'GitHub cannot be reached, so this did not check for a newer module builder. You can continue.' }

    $installed = Get-ModuleBuilderVersion
    $newest = $PublishedHash | Where-Object { $_.Path -eq 'moduleBuilder/config.psd1' -and $_.Version -as [version] } | ForEach-Object { [version]$_.Version } | Sort-Object | Select-Object -Last 1
    if ($newest -and (!$installed -or $newest -gt [version]$installed)) {
        "Module builder $newest is available. You have $($installed ? $installed : 'an unknown version'). To get it, press Ctrl+C, close Flight Deck, then:"
        if (Test-Path (Join-Path $script:FlightDeckRoot '.git')) {
            '  1. In PowerShell, run these. They also get the newest core and modules:'
            "       cd '$($script:FlightDeckRoot.Replace("'", "''"))'"
            '       git pull'
            '  2. Start the module builder again.'
        }
        else {
            '  1. Download the ZIP file from https://github.com/D2ICT/PSFlightDeck and extract it to a new folder.'
            '  2. Follow "If you have a copy without Git" in core/README.md, under Get a newer core.'
            '  3. Start the module builder again.'
        }
        'Or continue with the version you have.'
    }
    $check = Get-ModuleBuilderHashStatus -PublishedHash $PublishedHash
    if ($check.Status -eq 'Changed') { "The module builder's files differ from the published version: $($check.Files -join ', '). Continue only if you know who changed them and why." }
}

Export-ModuleMember -Function *
