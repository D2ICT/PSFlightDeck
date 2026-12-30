# Finds newer versions of modules on GitHub and installs them. The Updates page uses this file.
# Only the public repository is contacted, and nothing about a tenant is sent. Nothing is installed until the tech asks for it.
# A new version is downloaded to .updates, checked against FILEHASHES.txt, and only then swapped in as a whole folder.

$script:FlightDeckRoot = Split-Path $PSScriptRoot
$script:UpdateRoot = Join-Path $script:FlightDeckRoot '.updates'
$script:SwapRecord = Join-Path $script:UpdateRoot 'swap.json'

#region Finding updates

function New-UpdateState {
    # One table, shared by every page and kept in memory only. Gate lets one check or installation run at a time.
    [hashtable]::Synchronized(@{ Gate = [object]::new(); Updates = @(); NewModules = @(); CoreVersion = ''; CheckedAt = $null; CheckFailed = $false; Ready = $false; Queue = @(); Results = @() })
}

function Save-PublishedFile {
    # Every download goes through here. The file is saved exactly as GitHub sends it, so that its hash can be checked.
    param([Parameter(Mandatory)][string]$Url, [Parameter(Mandatory)][string]$Path)
    Invoke-WebRequest -Uri $Url -OutFile $Path -TimeoutSec 20 -ErrorAction Stop
}

function Get-PublishedFileUrl {
    # Published files are beside FILEHASHES.txt.
    param([Parameter(Mandatory)][string]$HashFileUrl, [Parameter(Mandatory)][string]$Path)
    $folder = $HashFileUrl.Substring(0, $HashFileUrl.LastIndexOf('/') + 1)
    $folder + (($Path -split '/' | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/')
}

function Get-PublishedModule {
    # The newest version of every module in the list, with its rows.
    param([AllowNull()]$PublishedHash)
    $pattern = '^flightdecks/([A-Za-z0-9][A-Za-z0-9_-]*)/modules/([^/]+)/(.+)$'
    $found = foreach ($row in $PublishedHash) {
        $match = [regex]::Match($row.Path, $pattern)
        if (!$match.Success -or !($row.Version -as [version]) -or (Test-ModuleName $match.Groups[2].Value)) { continue }
        [pscustomobject]@{ Deck = $match.Groups[1].Value; Name = $match.Groups[2].Value; File = $match.Groups[3].Value; Path = $row.Path; Version = $row.Version; Hash = $row.Hash }
    }
    foreach ($group in $found | Group-Object Deck, Name) {
        $newest = ($group.Group.Version | Sort-Object { [version]$_ } | Select-Object -Last 1)
        $files = @($group.Group | Where-Object Version -EQ $newest)
        # A path must stay inside the module's folder.
        if ($files.File -match '(^|/)\.\.?(/|$)|[\\:]|//') { continue }
        [pscustomobject]@{ Deck = $files[0].Deck; Name = $files[0].Name; Version = $newest; Files = $files }
    }
}

function Get-PublishedModuleConfig {
    # Reads the config of a published module without installing it. Missing means that the module is no longer on GitHub.
    param([Parameter(Mandatory)]$Published, [Parameter(Mandatory)][string]$HashFileUrl)
    $file = $Published.Files | Where-Object File -EQ 'config.psd1'
    if (!$file) { return @{ Status = 'Missing' } }
    $temporary = Join-Path ([IO.Path]::GetTempPath()) "flightdeck-$([guid]::NewGuid().ToString('N')).psd1"
    try {
        Save-PublishedFile -Url (Get-PublishedFileUrl -HashFileUrl $HashFileUrl -Path $file.Path) -Path $temporary
        if ((Get-FileHash $temporary -Algorithm SHA256).Hash -ne $file.Hash) { return @{ Status = 'Different' } }
        return @{ Status = 'Read'; Config = (Import-PowerShellDataFile $temporary -ErrorAction Stop) }
    }
    catch { return @{ Status = "$($_.Exception.Response.StatusCode.value__)" -eq '404' ? 'Missing' : 'Unavailable' } }
    finally { Remove-Item $temporary -ErrorAction SilentlyContinue }
}

function Get-PublishedChangelog {
    # What is new in the version on GitHub: the part of its CHANGELOG.md above the installed version. Checked before it is shown.
    param([Parameter(Mandatory)][string]$Name, [AllowEmptyString()][string]$Installed, [AllowNull()]$PublishedHash, [Parameter(Mandatory)][string]$HashFileUrl)
    $file = (Get-PublishedModule $PublishedHash | Where-Object Name -EQ $Name | Select-Object -First 1).Files | Where-Object File -EQ 'CHANGELOG.md'
    if (!$file) { return 'This version has no changelog.' }
    $temporary = Join-Path ([IO.Path]::GetTempPath()) "flightdeck-$([guid]::NewGuid().ToString('N')).md"
    try {
        Save-PublishedFile -Url (Get-PublishedFileUrl -HashFileUrl $HashFileUrl -Path $file.Path) -Path $temporary
        if ((Get-FileHash $temporary -Algorithm SHA256).Hash -ne $file.Hash) { return 'The changelog does not match the published list. Try again in 5 minutes.' }
        $text = [IO.File]::ReadAllText($temporary) -replace '\r'
    }
    catch { return 'The changelog could not be downloaded from GitHub. Try again in 5 minutes.' }
    finally { Remove-Item $temporary -ErrorAction SilentlyContinue }

    # Each version starts with a heading such as "## 1.0.1". With no such heading, the whole file is shown.
    $start = [regex]::Match($text, '(?m)^## ')
    if (!$start.Success) { return $text.Trim() }
    $news = $text.Substring($start.Index)
    $end = $Installed ? [regex]::Match($news, "(?m)^## \[?v?$([regex]::Escape($Installed))(?![\d.])") : $null
    if ($end.Success -and $end.Index -gt 0) { $news = $news.Substring(0, $end.Index) }
    $news.Trim()
}

function Test-CoreVersion {
    # True when this core is new enough for the module.
    param([AllowEmptyString()][AllowNull()][string]$MinimumVersion)
    !$MinimumVersion -or [version](Get-FlightDeckConfig).Version -ge [version]$MinimumVersion
}

function Find-ModuleUpdate {
    # Compares the installed modules with the list. Kind is Update or New. Drafts and modules that are not listed are never included.
    param([Parameter(Mandatory)]$PublishedHash, [Parameter(Mandatory)][string]$HashFileUrl)
    $installed = @(Get-FlightDeckModule)
    $config = Get-FlightDeckConfig
    # The permissions that sign-in already asks for. Only others need a new approval.
    $asked = @($config.ReadPermissions) + @($installed | Where-Object { !$_.Problem -and !$_.Draft } | ForEach-Object ReadPermissions)
    # Exchange Online needs no approval, but the tech must know that the module uses it, and with which commands.
    $askedExchange = @($installed | Where-Object { !$_.Problem -and !$_.Draft } | ForEach-Object ExchangeReadCommands)
    foreach ($published in Get-PublishedModule $PublishedHash) {
        $here = $installed | Where-Object Name -EQ $published.Name | Select-Object -First 1
        if ($here -and ($here.Deck -ne $published.Deck -or $here.Draft -or !($here.Version -as [version]) -or [version]$here.Version -ge [version]$published.Version)) { continue }

        $details = Get-PublishedModuleConfig -Published $published -HashFileUrl $HashFileUrl
        if ($details.Status -eq 'Missing' -or (!$here -and $details.Status -ne 'Read')) { continue }
        $blocked = ''
        if ($details.Status -ne 'Read') { $blocked = 'GitHub does not have all of this version yet. Check again in 5 minutes.' }
        elseif (!(Test-CoreVersion "$($details.Config.MinimumCoreVersion)")) { $blocked = "This version needs core $($details.Config.MinimumCoreVersion) or later." }
        elseif (!(Test-Path (Join-Path $script:FlightDeckRoot 'flightdecks' $published.Deck))) { $blocked = "This PC has no $($published.Deck) deck. Get the newest Flight Deck first." }
        [pscustomobject]@{
            Kind           = $here ? 'Update' : 'New'
            Name           = $published.Name
            HasChangelog   = 'CHANGELOG.md' -in $published.Files.File
            Deck           = $published.Deck
            Title          = $details.Config.Title ? $details.Config.Title : ($here ? $here.Title : $published.Name)
            Description    = "$($details.Config.Description)"
            Installed      = $here ? $here.Version : ''
            Available      = $published.Version
            NewPermissions = @($details.Config.ReadPermissions | Where-Object { $_ -and $_ -notin $asked })
            NewExchange    = @($details.Config.ExchangeReadCommands | Where-Object { $_ -and $_ -notin $askedExchange })
            Blocked        = $blocked
        }
    }
}

function Find-CoreUpdate {
    # The newest listed core version, if it is newer than this one.
    param([Parameter(Mandatory)]$PublishedHash)
    $newest = $PublishedHash | Where-Object { $_.Path -eq 'core/config.psd1' -and $_.Version -as [version] } | Sort-Object { [version]$_.Version } | Select-Object -Last 1
    if ($newest -and [version]$newest.Version -gt [version](Get-FlightDeckConfig).Version) { $newest.Version }
}

function Update-UpdateState {
    # Checks for updates and saves the answer for the pages. Without a list, the last answer stays.
    param([Parameter(Mandatory)][hashtable]$State, [AllowNull()]$PublishedHash, [string]$HashFileUrl)
    try {
        if (!$PublishedHash) { $State.CheckFailed = $true; return }
        $found = @(Find-ModuleUpdate -PublishedHash $PublishedHash -HashFileUrl $HashFileUrl)
        $State.Updates = @($found | Where-Object Kind -EQ 'Update' | Sort-Object Title)
        $State.NewModules = @($found | Where-Object Kind -EQ 'New' | Sort-Object Title)
        $State.CoreVersion = "$(Find-CoreUpdate -PublishedHash $PublishedHash)"
        $State.CheckedAt = Get-Date
        $State.CheckFailed = $false
    }
    finally { $State.Ready = $true }
}

#endregion

#region Installing

function New-UpdateFolder {
    # .updates is inside the Flight Deck folder, because a folder can be swapped in one step only on the same drive.
    param([Parameter(Mandatory)][string]$Path)
    [void][IO.Directory]::CreateDirectory($Path)
    # Keeps the folder out of Git.
    $ignore = Join-Path $script:UpdateRoot '.gitignore'
    if (!(Test-Path $ignore)) { Write-SharedFile -Path $ignore -Text "*`n" }
}

function Move-WholeFolder {
    # Moves a folder in one step. OneDrive or an editor can lock a file for a moment, so a failed move is tried again.
    param([Parameter(Mandatory)][string]$From, [Parameter(Mandatory)][string]$To)
    foreach ($attempt in 1..10) {
        try { [IO.Directory]::Move($From, $To); return }
        catch {
            if ($attempt -eq 10) { throw }
            Start-Sleep -Milliseconds 300
        }
    }
}

function Remove-WholeFolder {
    # Only for folders in .updates. A file that is still locked is left for the next start.
    param([Parameter(Mandatory)][string]$Path)
    if (Test-Path $Path) { Remove-Item $Path -Recurse -Force -ErrorAction SilentlyContinue }
}

function Save-PublishedModule {
    # Downloads a module to .updates/download and checks it. Returns the folder, or stops with the reason.
    param([Parameter(Mandatory)]$Published, [Parameter(Mandatory)]$PublishedHash, [Parameter(Mandatory)][string]$HashFileUrl)
    $folder = Join-Path $script:UpdateRoot 'download' $Published.Name
    try {
        if (Test-Path $folder) { Remove-Item $folder -Recurse -Force -ErrorAction Stop }
        New-UpdateFolder $folder
        foreach ($file in $Published.Files) { [void][IO.Directory]::CreateDirectory((Split-Path (Join-Path $folder $file.File))) }
    }
    catch { throw "Flight Deck cannot write to $($script:UpdateRoot). Check that your account can change this folder. $($_.Exception.Message)" }

    foreach ($file in $Published.Files) {
        try { Save-PublishedFile -Url (Get-PublishedFileUrl -HashFileUrl $HashFileUrl -Path $file.Path) -Path (Join-Path $folder $file.File) }
        catch { throw "Could not download $($file.File) from GitHub. Try again in 5 minutes." }
    }
    $check = Get-FolderHashStatus -Path $folder -Prefix "flightdecks/$($Published.Deck)/modules/$($Published.Name)/" -Version $Published.Version -PublishedHash $PublishedHash
    if ($check.Status -ne 'Verified') { throw "The download does not match the published list. Try again in 5 minutes. Files that differ: $($check.Files -join ', ')." }

    $config = Import-PowerShellDataFile (Join-Path $folder 'config.psd1') -ErrorAction Stop
    $problem = Test-ModuleConfig -Config $config -ModulePath $folder
    if ($problem) { throw "The published version cannot run here. $problem" }
    if ("$($config.Version)" -ne $Published.Version) { throw 'The published version has a different version number in its config.psd1. Tell the maintainer.' }
    $folder
}

function Switch-ModuleFolder {
    # Moves the installed folder out and the new one in. If the second move fails, the installed folder goes back.
    param([Parameter(Mandatory)][string]$NewPath, [Parameter(Mandatory)][string]$ModulePath, [string]$OldPath)
    if (!$OldPath) {
        [void][IO.Directory]::CreateDirectory((Split-Path $ModulePath))
        return Move-WholeFolder -From $NewPath -To $ModulePath
    }
    New-UpdateFolder (Split-Path $OldPath)
    # If the PC stops between the two moves, the next start reads this record and puts the old folder back.
    $record = @{ module = [IO.Path]::GetRelativePath($script:FlightDeckRoot, $ModulePath); old = [IO.Path]::GetRelativePath($script:FlightDeckRoot, $OldPath) }
    Write-SharedFile -Path $script:SwapRecord -Text ($record | ConvertTo-Json)
    try { Move-WholeFolder -From $ModulePath -To $OldPath }
    catch { Remove-Item $script:SwapRecord; throw }
    try { Move-WholeFolder -From $NewPath -To $ModulePath }
    catch {
        Move-WholeFolder -From $OldPath -To $ModulePath
        Remove-Item $script:SwapRecord
        throw
    }
    Remove-Item $script:SwapRecord
}

function Restore-InterruptedUpdate {
    # Runs at launch. Puts a module back if Flight Deck or the PC stopped in the middle of a swap. Returns a note for Home.
    if (!(Test-Path $script:UpdateRoot)) { return }
    if (Test-Path $script:SwapRecord) {
        try {
            $record = Read-SharedFile $script:SwapRecord | ConvertFrom-Json -ErrorAction Stop
            $ModulePath = [IO.Path]::GetFullPath((Join-Path $script:FlightDeckRoot $record.module))
            $old = [IO.Path]::GetFullPath((Join-Path $script:FlightDeckRoot $record.old))
            $decks = Join-Path $script:FlightDeckRoot 'flightdecks' ''
            if (!$ModulePath.StartsWith($decks, 'OrdinalIgnoreCase') -or !$old.StartsWith((Join-Path $script:UpdateRoot ''), 'OrdinalIgnoreCase')) { throw 'The record is damaged.' }
            if (!(Test-Path $ModulePath) -and (Test-Path $old)) {
                Move-WholeFolder -From $old -To $ModulePath
                "The update of $(Split-Path $ModulePath -Leaf) did not finish, so its old version was put back. You can update it again."
            }
            Remove-Item $script:SwapRecord
        }
        # Keep everything in .updates, because it can hold the only copy of the module.
        catch { return "An update did not finish, and Flight Deck could not put the old version back. It is in the .updates folder. $($_.Exception.Message)" }
    }
    Remove-WholeFolder (Join-Path $script:UpdateRoot 'download')
    Remove-WholeFolder (Join-Path $script:UpdateRoot 'old')
}

function Add-GitChange {
    # In a Git clone, git pull refuses to replace files that it sees as local changes, even when they match GitHub.
    # Staging the module's folder prevents that. Flight Deck never commits, pulls or pushes. Returns false if it did not work.
    param([Parameter(Mandatory)][string]$ModulePath)
    if (!(Test-Path (Join-Path $script:FlightDeckRoot '.git'))) { return $true }
    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$git) { return $false }
    & $git.Source -C $script:FlightDeckRoot add --all -- ([IO.Path]::GetRelativePath($script:FlightDeckRoot, $ModulePath)) 2>&1 | Out-Null
    $LASTEXITCODE -eq 0
}

function Install-PublishedModule {
    # Installs or updates one module. Returns what happened, and never changes any other module, core or outputs.
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][hashtable]$Session, [AllowNull()]$PublishedHash, [string]$HashFileUrl, [switch]$ReplaceEdited)
    $result = [pscustomobject]@{ Name = $Name; Title = $Name; Succeeded = $false; Message = ''; SavedCopy = '' }
    $published = $null
    try {
        if (!$PublishedHash) { throw 'GitHub could not be reached. Nothing was changed.' }
        $published = Get-PublishedModule $PublishedHash | Where-Object Name -EQ $Name | Select-Object -First 1
        if (!$published) { throw 'This module is not in the published list.' }
        $module = Get-FlightDeckModule -Name $Name | Select-Object -First 1
        if ($module) { $result.Title = $module.Title }
        if ($module -and $module.Deck -ne $published.Deck) { throw "This module is in the $($module.Deck) deck here, but in the $($published.Deck) deck on GitHub." }
        if ($module.Draft) { throw 'This module is a draft on this PC, so it was not replaced.' }
        if ($module -and [version]$module.Version -ge [version]$published.Version) { throw "Version $($module.Version) is already installed." }
        $ModulePath = Join-Path $script:FlightDeckRoot 'flightdecks' $published.Deck 'modules' $published.Name
        if (!(Test-Path (Join-Path $script:FlightDeckRoot 'flightdecks' $published.Deck))) { throw "This PC has no $($published.Deck) deck. Get the newest Flight Deck first." }

        $download = Save-PublishedModule -Published $published -PublishedHash $PublishedHash -HashFileUrl $HashFileUrl
        $result.Title = (Import-PowerShellDataFile (Join-Path $download 'config.psd1')).Title

        # Starting a run needs the same lock, so no run can start while the folder is being replaced.
        $kept = ''
        [Threading.Monitor]::Enter($Session.SyncRoot)
        try {
            if ($Session.Run -and $Session.Run.Id.StartsWith("$Name/", 'OrdinalIgnoreCase')) { throw 'This module is running. Wait for the run to finish, then update it.' }
            $old = ''
            if ($module) {
                # Checked again here, because the files can have changed since the page was opened.
                $edited = (Get-ModuleHashStatus -Module (Get-FlightDeckModule -Name $Name) -PublishedHash $PublishedHash).Status -ne 'Verified'
                if ($edited -and !$ReplaceEdited) { throw 'This module was edited on this PC, so it was not replaced. Click Update to replace it.' }
                $copyName = "$Name-$($module.Version)-$(Get-Date -Format 'yyyyMMddHHmmss')"
                $old = Join-Path $script:UpdateRoot ($edited ? 'edited' : 'old') $copyName
                if ($edited) { $kept = ".updates/edited/$copyName" }
            }
            elseif (Test-Path $ModulePath) { throw 'This PC already has a folder with this name.' }
            try { Switch-ModuleFolder -NewPath $download -ModulePath $ModulePath -OldPath $old }
            catch {
                if (Test-Path $script:SwapRecord) { throw "The folder could not be replaced or put back. Restart Flight Deck to put the old version back. $($_.Exception.Message)" }
                throw "The folder could not be replaced, because a file or folder in it is in use or read-only. Close programs that use $ModulePath, then try again. $($_.Exception.Message)"
            }
            $check = Get-FolderHashStatus -Path $ModulePath -Prefix "flightdecks/$($published.Deck)/modules/$($published.Name)/" -Version $published.Version -PublishedHash $PublishedHash
        }
        finally { [Threading.Monitor]::Exit($Session.SyncRoot) }

        if ($old -and !$kept) { Remove-WholeFolder $old }
        $result.Succeeded = $true
        $result.Message = $module ? "Updated from $($module.Version) to $($published.Version)." : "Installed version $($published.Version)."
        if ($check.Status -ne 'Verified') { $result.Message += " These files changed right after the update: $($check.Files -join ', '). Read the script before you run it." }
        if ($kept) {
            $result.SavedCopy = $old
            $result.Message += " Your edited version is in $kept."
        }
        if (!(Add-GitChange $ModulePath)) { $result.Message += ' Git shows this module as a local change, and git pull can refuse to run.' }
    }
    catch { $result.Message = $_.Exception.Message }
    finally { if ($published) { Remove-WholeFolder (Join-Path $script:UpdateRoot 'download' $published.Name) } }
    $result
}

#endregion

Export-ModuleMember -Function *
