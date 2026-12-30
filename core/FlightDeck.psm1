# Core functions: find decks and modules, check files, record runs, and write logs and reports.
# The web pages, the tenant session and the modules all use this file.

$script:FlightDeckRoot = Split-Path $PSScriptRoot
$script:OutputRoot = Join-Path $script:FlightDeckRoot 'outputs'
$script:Invariant = [cultureinfo]::InvariantCulture

function ConvertTo-SafeHtml {
    # Tenant data goes through here before it reaches a page or report, so that a group name cannot run as code.
    param([AllowEmptyString()][AllowNull()][string]$Text)
    [System.Net.WebUtility]::HtmlEncode($Text)
}

function Read-SharedFile {
    # Reads a file that another process may be writing at the same time.
    param([Parameter(Mandatory)][string]$Path)
    $stream = [IO.FileStream]::new($Path, 'Open', 'Read', 'ReadWrite, Delete')
    try { [IO.StreamReader]::new($stream).ReadToEnd() } finally { $stream.Dispose() }
}

function Write-SharedFile {
    # Set-Content is not used here because it does nothing under -WhatIf, and a report-only run still needs its log.
    # Sync tools such as OneDrive can lock a file for a moment, so a failed write is tried again.
    param([Parameter(Mandatory)][string]$Path, [AllowEmptyString()][string]$Text, [switch]$Append)
    foreach ($attempt in 1..10) {
        try {
            if ($Append) { [IO.File]::AppendAllText($Path, $Text) } else { [IO.File]::WriteAllText($Path, $Text) }
            return
        }
        catch [IO.IOException] {
            if ($attempt -eq 10) { throw }
            Start-Sleep -Milliseconds 100
        }
    }
}

function Get-FlightDeckConfig {
    Import-PowerShellDataFile (Join-Path $PSScriptRoot 'config.psd1')
}

#region Decks and modules

function Get-FlightDeck {
    # Every folder in flightdecks is a deck.
    $decks = foreach ($folder in Get-ChildItem (Join-Path $script:FlightDeckRoot 'flightdecks') -Directory) {
        $warning = ''
        try { $DeckConfig = Import-PowerShellDataFile (Join-Path $folder.FullName 'config.psd1') -ErrorAction Stop }
        catch {
            $DeckConfig = @{}
            $warning = "The $($folder.Name) deck has no working config.psd1."
        }
        $readme = Join-Path $folder.FullName 'README.md'
        $modules = Join-Path $folder.FullName 'modules'
        [pscustomobject]@{
            Id          = $folder.Name
            Title       = $DeckConfig.Title ? $DeckConfig.Title : $folder.Name
            Description = $DeckConfig.Description ? $DeckConfig.Description : 'No description yet'
            Icon        = $DeckConfig.Icon ? $DeckConfig.Icon : 'folder-outline'
            Order       = $DeckConfig.Order ?? 999
            Count       = (Test-Path $modules) ? @(Get-ChildItem $modules -Directory).Count : 0
            Readme      = (Test-Path $readme) ? (Get-ReadmeIntroduction $readme) : ''
            Warning     = $warning
        }
    }
    $decks | Sort-Object Order, Title
}

function Get-ReadmeIntroduction {
    # The first paragraph after the heading.
    param([string]$Path)
    $text = "$(Get-Content $Path -Raw)" -replace '\r'
    @($text -split '\n\s*\n' | ForEach-Object Trim | Where-Object { $_ -and $_ -notmatch '^#' })[0] -replace '\n', ' '
}

function Get-FlightDeckModule {
    param([string]$Deck = '*', [string]$Name = '*')
    foreach ($deckFolder in Get-ChildItem (Join-Path $script:FlightDeckRoot 'flightdecks') -Directory | Where-Object Name -Like $Deck) {
        $modules = Join-Path $deckFolder.FullName 'modules'
        if (!(Test-Path $modules)) { continue }
        foreach ($folder in Get-ChildItem $modules -Directory | Where-Object Name -Like $Name) {
            $problem = ''
            try {
                $ModuleConfig = Import-PowerShellDataFile (Join-Path $folder.FullName 'config.psd1') -ErrorAction Stop
                $problem = Test-ModuleConfig -Config $ModuleConfig -ModulePath $folder.FullName
            }
            catch {
                $ModuleConfig = @{}
                $problem = 'config.psd1 is missing or cannot be read.'
            }
            [pscustomobject]@{
                Name                   = $folder.Name
                Deck                   = $deckFolder.Name
                Path                   = $folder.FullName
                Title                  = $ModuleConfig.Title ? $ModuleConfig.Title : $folder.Name
                Description            = $ModuleConfig.Description ? $ModuleConfig.Description : 'No description yet'
                Details                = "$($ModuleConfig.Details ?? $ModuleConfig.Description)"
                Version                = "$($ModuleConfig.Version)"
                Mode                   = "$($ModuleConfig.Mode)"
                Category               = "$($ModuleConfig.Category)"
                Author                 = "$($ModuleConfig.Author)"
                Draft                  = $ModuleConfig.Draft -eq $true
                ToDo                   = @($ModuleConfig.ToDo | Where-Object { $_ })
                Script                 = $ModuleConfig.Script ? (Join-Path $folder.FullName $ModuleConfig.Script) : ''
                ReadPermissions        = @($ModuleConfig.ReadPermissions)
                UpdatePermissions      = @($ModuleConfig.UpdatePermissions | Where-Object { $_ })
                ExchangeReadCommands   = @($ModuleConfig.ExchangeReadCommands | Where-Object { $_ })
                ExchangeUpdateCommands = @($ModuleConfig.ExchangeUpdateCommands | Where-Object { $_ })
                RequiredModules        = @($ModuleConfig.RequiredModules | Where-Object { $_ })
                Parameters             = @($ModuleConfig.Parameters | Where-Object { $_ })
                AtLeastOne             = @($ModuleConfig.AtLeastOne | Where-Object { $_ })
                MinimumCore            = "$($ModuleConfig.MinimumCoreVersion)"
                Problem                = $problem
            }
        }
    }
}

function Get-ModulePrefix {
    # The prefix tells the tech what a module can do, so it also sets the module's mode.
    [ordered]@{ Get = 'ReadOnly'; Set = 'Update'; Add = 'Update'; New = 'Update'; Remove = 'Update' }
}

function Get-ModuleCategory { 'M365', 'AD', 'Azure', 'Tool' }

function Test-ModuleName {
    # Returns what is wrong with a module name, or nothing when the name is valid.
    param([AllowEmptyString()][string]$Name)
    $prefixes = @((Get-ModulePrefix).Keys)
    $prefix, $rest = $Name -split '-', 2
    if ($prefix -cnotin $prefixes -or !$rest) { return "The module name must start with $(($prefixes | ForEach-Object { "$_-" }) -join ', ')." }
    if ($rest.Length -gt 30) { return 'The module name must have 30 characters or fewer after the prefix.' }
    if ($rest -cnotmatch '^[A-Z0-9]([A-Za-z0-9_-]*[A-Za-z0-9])?$') { return 'After the prefix, the module name can use letters, numbers, _ and -. It must start with a capital letter or a number, and end with a letter or a number.' }
}

function Find-TenantDetail {
    # Finds email addresses and domains that could belong to a real tenant. Only contoso.com is allowed in examples.
    # It cannot recognise a tenant's display name, so a person must still check for that.
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $pattern = '(?<![$\w.@-])(?:[\w.+-]+@)?(?:[A-Za-z0-9-]+\.)+(?:com|net|org|edu|gov|info|biz|io|co|nz|au|uk|eu|de|fr|nl|ie|ca|us|local)(?![\w-]|\.\w)'
    $allowed = '^(?:[\w.+-]+@)?(?:[\w-]+\.)*contoso\.com$|^contoso\.onmicrosoft\.com$|^(?:[\w-]+\.)*(?:microsoft|github)\.com$'
    [regex]::Matches($Text, $pattern).Value | Where-Object { $_ -and $_ -notmatch $allowed } | Select-Object -Unique
}

function Test-OptionValue {
    # Returns what is wrong with the text of an option, or nothing. It is the only check of what a tech types, so every run uses it.
    # Without a Pattern or Choices, only the length and the line breaks are checked. A line break could add a false line to the log.
    param([Parameter(Mandatory)]$Option, [AllowNull()][AllowEmptyString()][string]$Value)
    if ($Option.Type -eq 'Switch') { return }
    if ($Value.Length -gt 1000 -or $Value -match '[\p{Cc}\u2028\u2029]') { return 'Type one line of up to 1000 characters.' }
    if ($Option.Choices) {
        $choices = [string[]]@($Option.Choices)
        if ($Value -cin $choices) { return }
        return "Type one of these: $(($choices | Where-Object { $_ }) -join ', ').$('' -cin $choices ? ' Or leave it empty.' : '')"
    }
    if (!$Option.Pattern) { return }
    # The whole text must match. The time limit stops a pattern that would never finish.
    try { if ([regex]::new("\A(?:$($Option.Pattern))\z", 'None', [timespan]::FromSeconds(1)).IsMatch($Value)) { return } }
    catch [Text.RegularExpressions.RegexMatchTimeoutException] { return 'This text took too long to check. Type a shorter one.' }
    $Option.Hint
}

function Test-OptionRule {
    # Returns the first problem with the Pattern, Hint, Choices or Default of an option in config.psd1, or nothing.
    param([Parameter(Mandatory)][hashtable]$Option, [string]$MinimumCoreVersion)
    $name = $Option.Name
    $rules = @('Pattern', 'Choices', 'Hint' | Where-Object { $Option.ContainsKey($_) })
    if ($Option.Type -eq 'Switch') { if ($rules) { return "The parameter $name is a Switch, so it cannot have $($rules[0])." }; return }
    if ($rules) {
        if ('Pattern' -in $rules -and 'Choices' -in $rules) { return "The parameter $name can have a Pattern or Choices, not both." }
        if ('Choices' -in $rules) { if (!@($Option.Choices | Where-Object { "$_" })) { return "Choices of the parameter $name must list at least one text." } }
        elseif (!"$($Option.Pattern)" -or !"$($Option.Hint)".Trim()) { return "The parameter $name needs both a Pattern and a Hint. The Hint tells the tech what to type." }
        if ('Pattern' -in $rules) {
            try { [void][regex]::new($Option.Pattern); [void][regex]::new("\A(?:$($Option.Pattern))\z") }
            catch { return "The Pattern of the parameter $name is not a valid regular expression." }
        }
        # An older core would run the module without this check, and say nothing.
        if (($MinimumCoreVersion -as [version]) -lt [version]'0.5.0') { return "The parameter $name has a Pattern or Choices, so MinimumCoreVersion must be 0.5.0 or later." }
    }
    # An empty Default is always allowed. If the rule refuses it, the tech must fill it in.
    if ("$($Option.Default)" -and (Test-OptionValue -Option $Option -Value "$($Option.Default)")) { return "The Default of the parameter $name is not a text that the tech is allowed to type." }
}

function Test-ModuleConfig {
    # Returns the first problem found, or nothing when the config is valid.
    param([hashtable]$Config, [string]$ModulePath)
    $name = Split-Path $ModulePath -Leaf
    $problem = Test-ModuleName -Name $name
    if ($problem) { return $problem }
    foreach ($field in 'Title', 'Description', 'Details', 'Category', 'Author', 'License', 'Version', 'Script', 'Mode', 'ReadPermissions', 'RequiredModules') {
        if (!$Config.ContainsKey($field)) { return "config.psd1 has no $field." }
    }
    if ("$($Config.Title)".Length -notin 1..50) { return 'Title must have 1 to 50 characters.' }
    if ("$($Config.Description)".Length -notin 1..200) { return 'Description must have 1 to 200 characters.' }
    foreach ($field in 'Details', 'Author') { if (!"$($Config.$field)".Trim()) { return "$field cannot be empty." } }
    if ($Config.Category -cnotin (Get-ModuleCategory)) { return "Category must be $((Get-ModuleCategory) -join ', ')." }
    if ($Config.ContainsKey('Draft') -and $Config.Draft -isnot [bool]) { return 'Draft must be $true or $false.' }
    if ($Config.License -cne 'MIT') { return 'License must be MIT.' }
    if ("$($Config.Version)" -notmatch '^\d+\.\d+\.\d+$') { return 'Version must look like 1.0.0.' }
    if ($Config.ContainsKey('MinimumCoreVersion')) {
        if ("$($Config.MinimumCoreVersion)" -notmatch '^\d+\.\d+\.\d+$') { return 'MinimumCoreVersion must look like 0.2.0.' }
        if ([version]$Config.MinimumCoreVersion -gt [version](Get-FlightDeckConfig).Version) { return "This module needs core $($Config.MinimumCoreVersion) or later. This is core $((Get-FlightDeckConfig).Version)." }
    }
    if ($Config.Script -cne "$name.ps1") { return "Script must be $name.ps1." }
    if (!(Test-Path (Join-Path $ModulePath $Config.Script))) { return "$($Config.Script) is missing." }
    if ($Config.Mode -cnotin 'ReadOnly', 'Update') { return 'Mode must be ReadOnly or Update.' }
    $expectedMode = (Get-ModulePrefix)[$name.Split('-')[0]]
    if ($Config.Mode -cne $expectedMode) { return "Mode must be $expectedMode, because the name starts with $($name.Split('-')[0])-." }
    foreach ($permission in $Config.ReadPermissions) {
        if ($permission -notmatch '\.Read(Basic)?(\.|$)') { return "ReadPermissions contains $permission, which is not a read permission. Use a permission such as User.Read.All." }
    }
    foreach ($command in $Config.ExchangeReadCommands) {
        if ($command -cnotmatch '^Get-[A-Z][A-Za-z0-9]*\z') { return "ExchangeReadCommands contains $command, which is not the full name of a Get- command. Use a name such as Get-Mailbox." }
    }
    foreach ($command in $Config.ExchangeUpdateCommands) {
        if ($command -cnotmatch '^(?!(Get|Connect|Disconnect)-)[A-Z][a-z]+-[A-Z][A-Za-z0-9]*\z') { return "ExchangeUpdateCommands contains $command, which is not the full name of a command that makes changes. Use a name such as Set-Mailbox." }
    }
    # An older core would ignore the commands, and the module would run without a connection to Exchange Online.
    if (($Config.ExchangeReadCommands -or $Config.ExchangeUpdateCommands) -and ("$($Config.MinimumCoreVersion)" -as [version]) -lt [version]'0.6.0') { return 'This module uses Exchange Online, so MinimumCoreVersion must be 0.6.0 or later.' }
    # A draft can still have open work. Without the Draft label, the module must be complete.
    $open = @($Config.ToDo | Where-Object { $_ })
    if ($open -and !$Config.Draft) { return "The ToDo list in config.psd1 still has $($open.Count) open. Finish the list before you set Draft to `$false. First: $($open[0])" }
    if ($Config.Mode -eq 'Update' -and !$Config.UpdatePermissions -and !$Config.ExchangeUpdateCommands -and !$Config.Draft) { return 'An Update module needs UpdatePermissions or ExchangeUpdateCommands.' }
    if ($Config.Mode -eq 'ReadOnly' -and $Config.UpdatePermissions) { return 'A ReadOnly module cannot have UpdatePermissions.' }
    if ($Config.Mode -eq 'ReadOnly' -and $Config.ExchangeUpdateCommands) { return 'A ReadOnly module cannot have ExchangeUpdateCommands.' }
    foreach ($parameter in $Config.Parameters) {
        if ("$($parameter.Name)" -notmatch '^[A-Za-z]\w*$' -or !$parameter.Label -or $parameter.Type -cnotin 'Switch', 'Text') { return 'Each parameter needs a Name, a Label and a Type of Switch or Text.' }
        if ($parameter.Name -in 'Tenant', 'LogPath', 'ReportPath', 'WhatIf', 'Confirm') { return "The parameter name $($parameter.Name) is used by Flight Deck." }
        $problem = Test-OptionRule -Option $parameter -MinimumCoreVersion "$($Config.MinimumCoreVersion)"
        if ($problem) { return $problem }
    }
    if ($Config.ContainsKey('AtLeastOne')) {
        $names = @($Config.AtLeastOne)
        if ($names.Count -lt 2) { return 'AtLeastOne must list two or more parameters.' }
        foreach ($option in $names) {
            if ($option -cnotin @($Config.Parameters | Where-Object Type -CEQ 'Text').Name) { return "AtLeastOne contains $option, which is not a Text parameter of this module." }
        }
    }
    foreach ($folder in 'reports', 'logs') {
        if (Test-Path (Join-Path $ModulePath $folder)) { return "A module cannot have a $folder folder." }
    }
}

#endregion

#region File check

function ConvertFrom-HashFile {
    # Reads the rows of a hash file: path, version and SHA-256. Lines in any other format are skipped.
    param([AllowEmptyString()][AllowNull()][string]$Text)
    $Text -split '\r?\n' | Where-Object { $_ -match '^[^,]+,[^,]+,[0-9a-fA-F]{64}$' } | ConvertFrom-Csv -Header Path, Version, Hash
}

function Get-PublishedHash {
    # Downloads the published list. Returns nothing if there is no address or GitHub cannot be reached.
    param([string]$Url)
    if (!$Url) { return }
    try { $text = Invoke-RestMethod -Uri $Url -TimeoutSec 10 -ErrorAction Stop } catch { return }
    $rows = @(ConvertFrom-HashFile "$text")
    if ($rows) { , $rows }
}

function Get-FolderHash {
    # The SHA-256 of every file in a folder, by its path inside that folder.
    param([Parameter(Mandatory)][string]$Path)
    $hashes = @{}
    Get-ChildItem $Path -File -Recurse -Force | ForEach-Object {
        $relative = [IO.Path]::GetRelativePath($Path, $_.FullName).Replace('\', '/')
        $hashes[$relative] = (Get-FileHash $_.FullName -Algorithm SHA256).Hash
    }
    $hashes
}

function Get-FolderHashStatus {
    # Status is Verified, Changed, Unlisted or Unavailable. Files lists those that differ, are missing or were added.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Prefix, [Parameter(Mandatory)][AllowEmptyString()][string]$Version, [AllowNull()]$PublishedHash)
    if (!$PublishedHash) { return [pscustomobject]@{ Status = 'Unavailable'; Files = @() } }
    $listed = @($PublishedHash | Where-Object { $_.Path.StartsWith($Prefix, 'OrdinalIgnoreCase') })
    if (!$listed) { return [pscustomobject]@{ Status = 'Unlisted'; Files = @() } }

    # If the name is listed but the version is not, someone changed the version. Compare with the newest listed version.
    $isListedVersion = $Version -in $listed.Version
    $compareWith = $isListedVersion ? $Version : ($listed.Version | Sort-Object { $_ -as [version] } | Select-Object -Last 1)
    $expected = @{}
    $listed | Where-Object Version -EQ $compareWith | ForEach-Object { $expected[$_.Path.Substring($Prefix.Length)] = $_.Hash }
    $actual = Get-FolderHash -Path $Path
    $different = @(@($expected.Keys) + @($actual.Keys) | Sort-Object -Unique | Where-Object { $expected[$_] -ne $actual[$_] })
    # The version is in config.psd1, so that file always counts as different here.
    if (!$isListedVersion) { $different = @($different + 'config.psd1' | Sort-Object -Unique) }
    [pscustomobject]@{ Status = $different ? 'Changed' : 'Verified'; Files = $different }
}

function Get-ModuleHashStatus {
    param([Parameter(Mandatory)]$Module, [AllowNull()]$PublishedHash)
    Get-FolderHashStatus -Path $Module.Path -Prefix "flightdecks/$($Module.Deck)/modules/$($Module.Name)/" -Version $Module.Version -PublishedHash $PublishedHash
}

function Get-CoreHashStatus {
    # Core and the launcher share one version. Files has full paths, because the launcher is outside core.
    param([AllowNull()]$PublishedHash)
    $version = (Get-FlightDeckConfig).Version
    $check = Get-FolderHashStatus -Path $PSScriptRoot -Prefix 'core/' -Version $version -PublishedHash $PublishedHash
    if ($check.Status -in 'Unavailable', 'Unlisted') { return $check }

    $launcher = 'launch-FlightDeck.ps1'
    $path = Join-Path $script:FlightDeckRoot $launcher
    $actual = (Test-Path $path) ? (Get-FileHash $path -Algorithm SHA256).Hash : ''
    $rows = @($PublishedHash | Where-Object Path -EQ $launcher)
    $expected = $rows | Where-Object Version -EQ $version | Select-Object -Last 1
    if (!$expected) { $expected = $rows | Sort-Object { $_.Version -as [version] } | Select-Object -Last 1 }
    $different = @($check.Files | ForEach-Object { "core/$_" })
    if (!$expected -or $expected.Hash -ne $actual) { $different += $launcher }
    [pscustomobject]@{ Status = $different ? 'Changed' : 'Verified'; Files = $different }
}

function Get-ModuleBuilderVersion {
    # Empty if the version is missing or cannot be read, so that a damaged file never stops Flight Deck.
    try { $version = "$((Import-PowerShellDataFile (Join-Path $script:FlightDeckRoot 'moduleBuilder/config.psd1') -ErrorAction Stop).Version)" } catch { return '' }
    $version -as [version] ? $version : ''
}

function Get-ModuleBuilderHashStatus {
    # The module builder has its own version. Files has full paths, as for core. Flight Deck works without the builder.
    param([AllowNull()]$PublishedHash)
    $path = Join-Path $script:FlightDeckRoot 'moduleBuilder'
    if (!(Test-Path $path)) { return [pscustomobject]@{ Status = 'Missing'; Files = @() } }
    $check = Get-FolderHashStatus -Path $path -Prefix 'moduleBuilder/' -Version (Get-ModuleBuilderVersion) -PublishedHash $PublishedHash
    [pscustomobject]@{ Status = $check.Status; Files = @($check.Files | ForEach-Object { "moduleBuilder/$_" }) }
}

#endregion

#region Runs

function New-FlightDeckRun {
    # Creates outputs/<module>/<tenant>/<yyyyMMddHHmm>/ with a run.json that has no result yet.
    param([Parameter(Mandatory)]$Module, [Parameter(Mandatory)][string]$Tenant, [bool]$HashVerified, [ValidateSet('ReportOnly', 'Preview', 'Applied')][string]$Mode = 'ReportOnly')
    $moduleFolder = Join-Path $script:OutputRoot $Module.Name
    $TenantFolder = $Tenant.Split('.')[0]
    # Two tenants can share a short name, such as contoso.com and contoso.net. The second one uses its full domain.
    $others = @(Get-FlightDeckRun -Module $Module.Name | Where-Object { $_.TenantFolder -eq $TenantFolder -and $_.Tenant -ne $Tenant })
    if ($others) { $TenantFolder = $Tenant }

    $stamp = Get-Date -Format 'yyyyMMddHHmm'
    $RunId = $stamp
    $number = 2
    while (Test-Path (Join-Path $moduleFolder $TenantFolder $RunId)) { $RunId = "$stamp-$number"; $number++ }
    $RunPath = Join-Path $moduleFolder $TenantFolder $RunId
    [void][IO.Directory]::CreateDirectory($RunPath)
    $record = [ordered]@{ tenant = $Tenant; result = $null; version = $Module.Version; mode = $Mode; hashVerified = $HashVerified }
    Write-SharedFile -Path (Join-Path $RunPath 'run.json') -Text ($record | ConvertTo-Json)
    [pscustomobject]@{ Id = "$($Module.Name)/$TenantFolder/$RunId"; Path = $RunPath }
}

function Complete-FlightDeckRun {
    # Writes the result once. A run that already has a result is left alone.
    param([Parameter(Mandatory)][string]$RunPath, [Parameter(Mandatory)][ValidateSet('Pass', 'Pass with warnings', 'Fail')][string]$RunResult)
    $RunRecordPath = Join-Path $RunPath 'run.json'
    $record = Read-SharedFile $RunRecordPath | ConvertFrom-Json
    if ($record.result) { return }
    $record.result = $RunResult
    Write-SharedFile -Path $RunRecordPath -Text ($record | ConvertTo-Json)
}

function Get-FlightDeckRun {
    # The script name and time come from the folder path. Everything else comes from run.json.
    # A run with no result is Running if it is the active one. Otherwise it was interrupted, so it shows Fail.
    param([string]$Module = '*', [string]$ActiveRunId)
    if (!(Test-Path $script:OutputRoot)) { return }
    foreach ($moduleFolder in [IO.Directory]::EnumerateDirectories($script:OutputRoot)) {
        $name = [IO.Path]::GetFileName($moduleFolder)
        if ($name -notlike $Module) { continue }
        foreach ($tenantPath in [IO.Directory]::EnumerateDirectories($moduleFolder)) {
            foreach ($RunPath in [IO.Directory]::EnumerateDirectories($tenantPath)) {
                $RunId = [IO.Path]::GetFileName($RunPath)
                $id = "$name/$([IO.Path]::GetFileName($tenantPath))/$RunId"
                $time = [datetime]::MinValue
                if ($RunId -notmatch '^\d{12}(-\d+)?$' -or ![datetime]::TryParseExact($RunId.Substring(0, 12), 'yyyyMMddHHmm', $script:Invariant, 'None', [ref]$time)) { continue }
                $record = Read-RunRecord (Join-Path $RunPath 'run.json')
                if (!$record) { continue }
                [pscustomobject]@{
                    Id           = $id
                    Module       = $name
                    Tenant       = $record.tenant
                    TenantFolder = [IO.Path]::GetFileName($tenantPath)
                    Result       = $record.result ?? ($id -eq $ActiveRunId ? 'Running' : 'Fail')
                    RunId        = $RunId
                    SortKey      = '{0}-{1:d6}' -f $RunId.Substring(0, 12), [int]($RunId.Split('-')[1] ?? 1)
                    When         = $time.ToString('d MMM yyyy, HH:mm', $script:Invariant)
                    Version      = $record.version
                    Mode         = $record.mode
                    HashVerified = [bool]$record.hashVerified
                    Path         = $RunPath
                }
            }
        }
    }
}

function Read-RunRecord {
    param([string]$Path)
    try { $record = Read-SharedFile $Path | ConvertFrom-Json -ErrorAction Stop } catch { return }
    if ($record.tenant -and ($null -eq $record.result -or $record.result -cin 'Pass', 'Pass with warnings', 'Fail')) { $record }
}

function Get-FailureText {
    # Turns the error that ended a run into what happened and what to do.
    # Only a message written with throw in the module itself is trusted to be clear. Anything else was not expected.
    param([Parameter(Mandatory)][Management.Automation.ErrorRecord]$ErrorRecord, [Parameter(Mandatory)][string]$ModulePath)
    $message = "$($ErrorRecord.Exception.Message)" -replace '\s*[\r\n]+\s*', ' '
    $folder = $ModulePath.TrimEnd('/', '\') + [IO.Path]::DirectorySeparatorChar
    $written = $ErrorRecord.CategoryInfo.Category -eq 'OperationStopped' -and "$($ErrorRecord.TargetObject)" -eq $ErrorRecord.Exception.Message -and "$($ErrorRecord.InvocationInfo.ScriptName)".StartsWith($folder, 'OrdinalIgnoreCase')
    if (!$written) { return @{ Happened = 'The script stopped unexpectedly.'; Action = ''; Detail = $message } }
    # The first sentence is what happened. The rest is what to do.
    $parts = [regex]::Match($message, '^(.+?[.!?])\s+(\S.*)$')
    @{ Happened = $parts.Success ? $parts.Groups[1].Value : $message; Action = $parts.Success ? $parts.Groups[2].Value : ''; Detail = '' }
}

function Write-RunFailure {
    # The run page reads these lines back with Get-RunFailure.
    param([Parameter(Mandatory)][string]$LogPath, [Parameter(Mandatory)][string]$Happened, [string]$Action, [string]$Detail)
    Write-FlightDeckLog -LogPath $LogPath -Level Error -Message "What happened: $Happened"
    if ($Action) { Write-FlightDeckLog -LogPath $LogPath -Level Error -Message "What to do: $Action" }
    if ($Detail) { Write-FlightDeckLog -LogPath $LogPath -Level Error -Message "PowerShell error: $Detail" }
}

function Get-RunFailure {
    # Reads why a run failed from its log. A run that was cut off has no such lines.
    param([AllowEmptyString()][AllowNull()][string]$Log)
    $found = @{}
    foreach ($match in [regex]::Matches("$Log", '(?m)^\d\d:\d\d:\d\d Error   (What happened|What to do|PowerShell error): ([^\r\n]*)')) {
        if ($match.Groups[1].Value -eq 'What happened') { $found = @{} }
        $found[$match.Groups[1].Value] = $match.Groups[2].Value
    }
    [pscustomobject]@{ Happened = $found['What happened'] ?? 'The run ended before it finished.'; Action = $found['What to do']; Detail = $found['PowerShell error'] }
}

function Get-UnreadableRun {
    # Folders in outputs whose run.json is missing, empty or damaged. Home shows a warning for them.
    if (!(Test-Path $script:OutputRoot)) { return }
    foreach ($folder in Get-ChildItem (Join-Path $script:OutputRoot '*' '*' '*') -Directory | Where-Object Name -Match '^\d{12}(-\d+)?$') {
        if (!(Read-RunRecord (Join-Path $folder.FullName 'run.json'))) { [IO.Path]::GetRelativePath($script:FlightDeckRoot, $folder.FullName).Replace('\', '/') }
    }
}

function Get-FlightDeckRunById {
    # Only an ID that matches a real run is accepted, so a made-up path such as ../.. finds nothing.
    param([string]$Id, [string]$ActiveRunId)
    if ($Id -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]*/[A-Za-z0-9.-]+/\d{12}(-\d+)?$') { return }
    Get-FlightDeckRun -Module $Id.Split('/')[0] -ActiveRunId $ActiveRunId | Where-Object Id -EQ $Id
}

function Get-FlightDeckRunPage {
    # Filters all runs, then sorts them, then returns one page.
    param([string]$Filter, [string]$SortColumn, [string]$SortDirection, [int]$PageIndex = 1, [int]$PageSize = 10, [string]$ActiveRunId)
    $runs = @(Get-FlightDeckRun -ActiveRunId $ActiveRunId)
    if ($Filter) { $runs = @($runs | Where-Object { $_.Module.Contains($Filter, 'OrdinalIgnoreCase') -or $_.Tenant.Contains($Filter, 'OrdinalIgnoreCase') }) }
    $property = @{ Script = 'Module'; Tenant = 'Tenant'; Result = 'Result'; When = 'SortKey' }[$SortColumn.Trim()] ?? 'SortKey'
    $descending = $SortColumn ? $SortDirection -eq 'desc' : $true
    $runs = @($runs | Sort-Object @{ Expression = $property; Descending = $descending }, @{ Expression = 'SortKey'; Descending = $true })
    $PageSize = [math]::Clamp($PageSize, 1, 100)
    $PageIndex = [math]::Clamp($PageIndex, 1, [math]::Max(1, [math]::Ceiling($runs.Count / $PageSize)))
    $skip = ($PageIndex - 1) * $PageSize
    [pscustomobject]@{ Items = @($runs | Select-Object -Skip $skip -First $PageSize); Total = $runs.Count; PageIndex = $PageIndex; First = $skip + 1 }
}

#endregion

#region Used by modules

function Write-FlightDeckLog {
    <#
    .SYNOPSIS
      Adds one line to the run's log: time, level and message.
    .EXAMPLE
      Write-FlightDeckLog -LogPath $LogPath -Message 'Reading groups'
    #>
    param([Parameter(Mandatory)][string]$LogPath, [Parameter(Mandatory)][AllowEmptyString()][string]$Message, [ValidateSet('Info', 'Warning', 'Error')][string]$Level = 'Info')
    # One event stays on one line, so a message cannot imitate another log entry.
    Write-SharedFile -Path $LogPath -Append -Text "$(Get-Date -Format 'HH:mm:ss') $($Level.PadRight(7)) $($Message -replace '\s*[\r\n]+\s*', ' ')`n"
}

$script:FailedItem = [Collections.Generic.List[object]]::new()

function Add-FlightDeckFailedItem {
    <#
    .SYNOPSIS
      Records one item that failed, so that the run can carry on. The report lists it and the run shows Pass with warnings.
    .EXAMPLE
      Add-FlightDeckFailedItem -LogPath $LogPath -Item $user.userPrincipalName -Reason $_.Exception.Message
    #>
    param([Parameter(Mandatory)][string]$LogPath, [Parameter(Mandatory)][string]$Item, [Parameter(Mandatory)][string]$Reason)
    $script:FailedItem.Add([pscustomobject]@{ Name = $Item; Reason = $Reason })
    Write-FlightDeckLog -LogPath $LogPath -Level Warning -Message "Failed item: $Item. $Reason"
}

function Get-FlightDeckFailedItem { $script:FailedItem.ToArray() }

# core/ calls this before each run, because one session runs many modules.
function Clear-FlightDeckFailedItem { $script:FailedItem.Clear() }

# The changes that a module plans, and the ones that the tech approved. Both are kept in memory only.
# $script:Approved is $null unless the tech approved a preview, and then nothing outside that list can be changed.
$script:Planned = [Collections.Generic.List[object]]::new()
$script:Approved = $null

function Add-FlightDeckChange {
    <#
    .SYNOPSIS
      Records one planned change, logs its current value, and returns the text for the Result column.
    .DESCRIPTION
      The text is 'Would change' until the tech approves the preview. After that it is 'Approved' only when the item was in
      the preview with the same values. A script must change an item only when the text is 'Approved'.
      Id must be different for each change. If one item can have two changes, use both IDs, such as "$($user.id)/$($group.id)".
    .EXAMPLE
      $result = Add-FlightDeckChange -LogPath $LogPath -Id $user.id -Item $user.displayName -OldValue $user.usageLocation -NewValue 'NZ'
    #>
    param(
        [Parameter(Mandatory)][string]$LogPath,
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Item,
        [Parameter(Mandatory)][AllowNull()][AllowEmptyString()][string]$OldValue,
        [Parameter(Mandatory)][AllowNull()][AllowEmptyString()][string]$NewValue
    )
    if ($script:Planned.Id -ccontains $Id) { throw "Two planned changes have the same ID, $Id. Each change needs its own ID." }
    $script:Planned.Add([pscustomobject]@{ Id = $Id; Item = $Item; OldValue = $OldValue; NewValue = $NewValue })
    $values = "$Item. Current value: $OldValue. New value: $NewValue"
    if ($null -eq $script:Approved) {
        Write-FlightDeckLog -LogPath $LogPath -Message "Preview: $values"
        return 'Would change'
    }
    $match = $script:Approved | Where-Object Id -CEQ $Id
    if (!$match) {
        Write-FlightDeckLog -LogPath $LogPath -Message "Skipped, because it was not in the preview: $values"
        return 'Skipped: not in the preview'
    }
    if ($match.OldValue -cne $OldValue -or $match.NewValue -cne $NewValue) {
        Add-FlightDeckFailedItem -LogPath $LogPath -Item $Item -Reason "It changed after the preview, so it was skipped. Value in the preview: $($match.OldValue). Current value: $OldValue."
        return 'Skipped: changed after the preview'
    }
    Write-FlightDeckLog -LogPath $LogPath -Message "Approved: $values"
    'Approved'
}

function Get-FlightDeckMissingChange {
    <#
    .SYNOPSIS
      Returns the approved changes that this run did not plan again, because the item changed or is gone. Records each one as a failed item.
    .EXAMPLE
      foreach ($missing in Get-FlightDeckMissingChange -LogPath $LogPath) { $missing.Item }
    #>
    param([Parameter(Mandatory)][string]$LogPath)
    foreach ($change in $script:Approved | Where-Object { $_ -and $script:Planned.Id -cnotcontains $_.Id }) {
        Add-FlightDeckFailedItem -LogPath $LogPath -Item $change.Item -Reason 'It changed after the preview, or it is gone, so it was skipped.'
        $change
    }
}

function Wait-FlightDeckChange {
    <#
    .SYNOPSIS
      Reads an item again until its change shows. Microsoft can take some seconds to show a change.
    .DESCRIPTION
      Returns what Read gave when Test was $true. If the change does not show in 30 seconds, it stops with an error.
    .EXAMPLE
      $after = Wait-FlightDeckChange -Read { Get-ModuleItem -Id $id } -Test { param($Item) Test-ModuleItem -Item $Item }
    #>
    param([Parameter(Mandatory)][scriptblock]$Read, [Parameter(Mandatory)][scriptblock]$Test)
    foreach ($wait in 0, 1, 2, 4, 8, 15) {
        if ($wait) { Start-Sleep -Seconds $wait }
        $problem = ''
        try {
            $current = & $Read
            if ((& $Test $current) -eq $true) { return $current }
        }
        # A new or removed item can give an error for a moment too.
        catch { $problem = " The last check failed: $($_.Exception.Message)" }
    }
    throw "The change was sent, but a new check did not confirm it.$problem"
}

# core/ calls these three. A module never approves its own changes. Its tests can.
function Clear-FlightDeckChange { $script:Planned.Clear(); $script:Approved = $null }

function Get-FlightDeckPlannedChange { $script:Planned.ToArray() }

function Approve-FlightDeckChange {
    # Approves the given changes. Without any, it approves the preview that just ran, which is for tests.
    param([AllowEmptyCollection()][object[]]$Change = $script:Planned.ToArray())
    $script:Approved = @($Change)
    $script:Planned.Clear()
}

function Get-FlightDeckGraphData {
    <#
    .SYNOPSIS
      Reads from Microsoft Graph: a list, including every further page, or one item.
    .EXAMPLE
      Get-FlightDeckGraphData -Uri 'v1.0/groups?$select=id,displayName'
    #>
    param([Parameter(Mandatory)][string]$Uri)
    while ($Uri) {
        $page = Invoke-MgGraphRequest -Method GET -Uri $Uri -OutputType PSObject -ErrorAction Stop
        # A list is in the property value. One item has no such property, and is returned as it is.
        if ($page -and $page.PSObject.Properties['value']) { $page.value } else { $page }
        $Uri = $page.'@odata.nextLink'
    }
}

# The connected tenant's name and logo, for the top of each report. Kept in memory only.
$script:TenantBrand = @{ Name = ''; Logo = '' }

function Set-TenantBrand {
    param([AllowEmptyString()][string]$Name, [AllowEmptyString()][string]$Logo)
    $script:TenantBrand = @{ Name = $Name; Logo = $Logo }
}

function ConvertTo-LogoUri {
    # Turns a logo into text that fits inside the report. Returns nothing unless the file really is a small PNG or JPEG.
    param([AllowNull()][AllowEmptyCollection()][byte[]]$Bytes)
    if (!$Bytes -or $Bytes.Length -lt 8 -or $Bytes.Length -gt 512KB) { return }
    $start = [Convert]::ToHexString($Bytes, 0, 8)
    $type = if ($start -eq '89504E470D0A1A0A') { 'png' } elseif ($start.StartsWith('FFD8FF')) { 'jpeg' }
    if ($type) { "data:image/$type;base64,$([Convert]::ToBase64String($Bytes))" }
}

function Get-TenantLogo {
    # Reads the logo from the tenant's sign-in branding. Many tenants have none, so a failure here is normal and never stops a sign-in.
    param([Parameter(Mandatory)][string]$TenantId)
    foreach ($kind in 'bannerLogo', 'squareLogo') {
        try {
            $response = Invoke-MgGraphRequest -Method GET -Uri "v1.0/organization/$TenantId/branding/localizations/default/$kind" -OutputType HttpResponseMessage -ErrorAction Stop
            $logo = ConvertTo-LogoUri -Bytes $response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
            if ($logo) { return $logo }
        }
        catch { continue }
    }
}

function Format-Percentage {
    <#
    .SYNOPSIS
      Gives a share with one decimal, written the same way on every PC.
    .EXAMPLE
      Format-Percentage -Part 38 -Whole 42    # 90.5%
    #>
    param([Parameter(Mandatory)][double]$Part, [Parameter(Mandatory)][double]$Whole)
    if (!$Whole) { return 'Not available' }
    ($Part / $Whole * 100).ToString('0.0', $script:Invariant) + '%'
}

function ConvertTo-ReportTable {
    # Numbers and percentages are aligned right. Compliant and Not compliant are shown in green and red.
    param([Parameter(Mandatory)][string[]]$Column, [AllowEmptyCollection()][object[]]$Row = @(), [string]$Attribute)
    $isNumber = @{}
    foreach ($name in $Column) { $isNumber[$name] = $Row.Count -and !@($Row | Where-Object { "$($_.$name)" -notmatch '^-?\d+(\.\d+)?%?$' }).Count }
    $html = [Text.StringBuilder]::new("<div class=`"scroll`"><table $Attribute><thead><tr>")
    foreach ($name in $Column) { [void]$html.Append("<th scope=`"col`"$($isNumber[$name] ? ' class="number"' : '')>$(ConvertTo-SafeHtml $name)</th>") }
    [void]$html.AppendLine('</tr></thead><tbody>')
    foreach ($item in $Row) {
        [void]$html.Append('<tr>')
        foreach ($name in $Column) {
            $text = ConvertTo-SafeHtml "$($item.$name)"
            if ($text -ceq 'Compliant') { $text = '<span class="tag good">Compliant</span>' }
            elseif ($text -ceq 'Not compliant') { $text = '<span class="tag bad">Not compliant</span>' }
            [void]$html.Append("<td$($isNumber[$name] ? ' class="number"' : '')>$text</td>")
        }
        [void]$html.AppendLine('</tr>')
    }
    "$html</tbody></table></div>"
}

function New-FlightDeckReport {
    <#
    .SYNOPSIS
      Writes a report as one HTML file that loads nothing from the internet. Every value is encoded.
    .PARAMETER Finding
      The main result, as one short sentence. It is the heading of the report.
    .PARAMETER Column
      The columns of the main table, in order.
    .PARAMETER Row
      Objects with one property for each column.
    .PARAMETER Total
      The key figures under the heading: an ordered list of labels and values.
    .PARAMETER Summary
      Sentences under "What the report found".
    .PARAMETER Action
      Sentences under "What to do".
    .PARAMETER Section
      Smaller tables before the main one. Each has a Title, Column and Row.
    .PARAMETER Note
      Sentences under "Limits of this data".
    .PARAMETER SampleData
      Shows a banner that says the report is an example with invented data.
    .PARAMETER Applied
      Says that changes were made. Without it, the report says that nothing was changed.
    #>
    param(
        [Parameter(Mandatory)][string]$ReportPath,
        [Parameter(Mandatory)][string]$ModulePath,
        [Parameter(Mandatory)][string]$Tenant,
        [Parameter(Mandatory)][string]$Finding,
        [Parameter(Mandatory)][string[]]$Column,
        [AllowEmptyCollection()][object[]]$Row = @(),
        [Collections.IDictionary]$Total = @{},
        [AllowEmptyCollection()][string[]]$Summary = @(),
        [AllowEmptyCollection()][string[]]$Action = @(),
        [AllowEmptyCollection()][hashtable[]]$Section = @(),
        [string]$TableTitle = 'All results',
        [AllowEmptyCollection()][string[]]$Note = @(),
        [string]$Source,
        [switch]$SampleData,
        [switch]$Applied
    )
    $ModuleConfig = Import-PowerShellDataFile (Join-Path $ModulePath 'config.psd1')
    $time = (Get-Date).ToString('d MMM yyyy, HH:mm', $script:Invariant)
    $list = { param($Title, $Lines) if ($Lines) { "<h2>$(ConvertTo-SafeHtml $Title)</h2><ul>$(-join ($Lines | ForEach-Object { "<li>$(ConvertTo-SafeHtml $_)</li>" }))</ul>" } }
    $pairs = { param($Values) -join ($Values.GetEnumerator() | ForEach-Object { "<div><dt>$(ConvertTo-SafeHtml $_.Key)</dt><dd>$(ConvertTo-SafeHtml "$($_.Value)")</dd></div>" }) }

    $name = $script:TenantBrand.Name ? $script:TenantBrand.Name : $Tenant
    $brand = $script:TenantBrand.Logo ? "<span class=`"logo`"><img src=`"$(ConvertTo-SafeHtml $script:TenantBrand.Logo)`" alt=`"$(ConvertTo-SafeHtml $name)`"></span>" : "<span class=`"tenant`">$(ConvertTo-SafeHtml $name)</span>"

    # Failed items come first, so that nobody mistakes the report for a complete one.
    $failed = @(Get-FlightDeckFailedItem)
    $warning = ''
    if ($failed) {
        $lines = -join ($failed | ForEach-Object { "<li><strong>$(ConvertTo-SafeHtml $_.Name)</strong>: $(ConvertTo-SafeHtml $_.Reason)</li>" })
        $warning = "<section class=`"warning`"><p><strong>$($failed.Count) item$($failed.Count -eq 1 ? '' : 's') failed. This report is not complete.</strong></p><ul>$lines</ul></section>"
    }

    $content = @(
        & $list 'What the report found' $Summary
        & $list 'What to do' $Action
        foreach ($part in $Section) { "<h2>$(ConvertTo-SafeHtml $part.Title)</h2>$(ConvertTo-ReportTable -Column $part.Column -Row @($part.Row) -Attribute 'class="small"')" }
        if ($Row.Count) {
            "<h2>$(ConvertTo-SafeHtml $TableTitle)</h2><label for=`"filter`">Filter this table</label><input id=`"filter`" type=`"search`"><p id=`"count`" role=`"status`">Showing $($Row.Count) of $($Row.Count) rows</p>"
            ConvertTo-ReportTable -Column $Column -Row $Row -Attribute 'id="rows"'
        }
        & $list 'Limits of this data' $Note
    ) -join "`n"

    $facts = [ordered]@{ Tenant = $Tenant; Script = $ModuleConfig.Script; Version = $ModuleConfig.Version; Run = (Split-Path (Split-Path $ReportPath) -Leaf) }
    if ($Source) { $facts['Source'] = $Source }
    $value = @{
        title    = ConvertTo-SafeHtml "$($ModuleConfig.Title), $time"
        time     = $time
        brand    = $brand
        finding  = ConvertTo-SafeHtml $Finding
        subtitle = "$(ConvertTo-SafeHtml $ModuleConfig.Title). $($Applied ? 'Changes were applied.' : 'Nothing was changed.')"
        sample   = $SampleData ? '<section class="sample"><p><strong>Sample data.</strong> This report is an example with invented data. It does not describe the connected tenant.</p></section>' : ''
        warning  = $warning
        totals   = $Total.Count ? "<dl class=`"totals`">$(& $pairs $Total)</dl>" : ''
        content  = $content
        facts    = & $pairs $facts
    }
    # One pass, so that tenant data containing {{...}} is left as it is.
    $html = [regex]::Replace((Read-SharedFile (Join-Path $PSScriptRoot 'report-template.html')), '\{\{(\w+)\}\}', { param($match) $value[$match.Groups[1].Value] })
    Write-SharedFile -Path $ReportPath -Text $html
}

#endregion

Export-ModuleMember -Function *
