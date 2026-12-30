#Requires -Version 7.6
<#
.SYNOPSIS
  Scans every PowerShell file with PSScriptAnalyzer and Injection Hunter.
.DESCRIPTION
  GitHub runs this for every push and pull request. You can run it on your own PC too. It changes nothing.
  It stops with an error if PSScriptAnalyzer finds an error, if a file uses a command that the rules forbid, or if
  Injection Hunter finds something that is not in accepted.psd1. Other PSScriptAnalyzer notices do not stop it.

  PSScriptAnalyzer can crash or hang. So the scan runs in a second PowerShell process, which this script can end.
  A file is scanned again if the scanner did not finish it. After three tries the scan stops with an error that names
  the file. A file that was not scanned completely never counts as clean.
.PARAMETER Path
  The folder to scan. Without it, the folder of this repository.
.PARAMETER FileLimit
  How many seconds the scanner can work on one file before this script ends it.
.PARAMETER TotalLimit
  How many seconds the whole scan can take. GitHub ends the check after 10 minutes, without a reason.
.PARAMETER WorkFile
  Only for the second process. This script fills it in.
.EXAMPLE
  ./.github/scan/Invoke-CodeScan.ps1
#>
[CmdletBinding()]
param(
    [string]$Path = (Split-Path (Split-Path $PSScriptRoot)),
    [int]$FileLimit = 60,
    [int]$TotalLimit = 420,
    [string]$WorkFile
)

$ErrorActionPreference = 'Stop'

if ($WorkFile) {
    # The second process. It writes one line when it starts a file and one when it is done, so that the first process knows where it stopped.
    $work = Get-Content -LiteralPath $WorkFile -Raw | ConvertFrom-Json
    Import-Module PSScriptAnalyzer
    foreach ($file in $work.Files) {
        Add-Content -LiteralPath $work.Output -Value (@{ Name = $file.Name; Done = $false } | ConvertTo-Json -Compress)
        $crashes = @()
        $findings = @()
        try {
            $code = [IO.File]::ReadAllText($file.Path)
            # The templates of the module builder have places to fill in, such as {{Name}}. Without them, the code can be read.
            if ($file.Name.EndsWith('.txt')) { $code = $code -replace '\{\{\w+\}\}' }
            # When a rule crashes, the other rules must still finish. With Stop, the scanner is cut off halfway and can hang.
            $findings += @(Invoke-ScriptAnalyzer -ScriptDefinition $code -ErrorAction SilentlyContinue -ErrorVariable +crashes | Select-Object *, @{ n = 'Hunter'; e = { $false } })
            $findings += @(Invoke-ScriptAnalyzer -ScriptDefinition $code -CustomRulePath $work.Hunter -ErrorAction SilentlyContinue -ErrorVariable +crashes | Select-Object *, @{ n = 'Hunter'; e = { $true } })
        }
        catch { $crashes += $_ }
        $result = @{
            Name     = $file.Name
            Done     = $true
            # The first line of the stack names the rule that crashed.
            Crashes  = @($crashes | ForEach-Object { "$_ $("$($_.Exception.StackTrace)".Split("`n")[0].Trim())".Trim().TrimEnd('.') })
            Findings = @($findings | ForEach-Object { @{ Hunter = $_.Hunter; Rule = $_.RuleName; Severity = "$($_.Severity)"; Line = $_.Line; Message = $_.Message; Text = $_.Extent.Text } })
        }
        Add-Content -LiteralPath $work.Output -Value ($result | ConvertTo-Json -Depth 5 -Compress)
    }
    return
}

$missing = @('PSScriptAnalyzer', 'InjectionHunter' | Where-Object { !(Get-Module -ListAvailable $_) })
if ($missing) { throw "Install these first: $($missing -join ', '). Run: $(($missing | ForEach-Object { "Install-PSResource -Name $_" }) -join '; ')" }
$hunter = (Get-Module -ListAvailable InjectionHunter | Sort-Object Version | Select-Object -Last 1).Path -replace '\.psd1$', '.psm1'
$accepted = @((Import-PowerShellDataFile (Join-Path $PSScriptRoot 'accepted.psd1')).Accepted)
# PSScriptAnalyzer calls these warnings. Here they stop the scan.
$forbidden = 'PSAvoidUsingInvokeExpression', 'PSAvoidUsingAllowUnencryptedAuthentication', 'PSAvoidUsingBrokenHashAlgorithms'

$root = (Resolve-Path $Path).Path
# The private folders, run files and downloaded updates are not published, so they are left out.
$files = @(Get-ChildItem $root -File -Recurse -Force -Include '*.ps1', '*.psm1', '*.psd1', '*.ps1.txt' | ForEach-Object {
        $name = [IO.Path]::GetRelativePath($root, $_.FullName).Replace('\', '/')
        if ($name -notmatch '^(\.git|\.updates|agents|outputs|website)/') { [pscustomobject]@{ Name = $name; Path = $_.FullName } }
    })
if (!$files) { throw "No PowerShell files were found in $root." }

$tries = 3
$clock = [Diagnostics.Stopwatch]::StartNew()
$scanned = @{}
$failures = @{}
$folder = Join-Path ([IO.Path]::GetTempPath()) "CodeScan-$([guid]::NewGuid().ToString('n'))"
[void][IO.Directory]::CreateDirectory($folder)
try {
    for ($try = 1; $try -le $tries; $try++) {
        $left = @($files | Where-Object { !$scanned.ContainsKey($_.Name) })
        # After a hang, a new process carries on with the files after that one, in the same try.
        while ($left -and $clock.Elapsed.TotalSeconds -lt $TotalLimit) {
            $list = Join-Path $folder "$([guid]::NewGuid().ToString('n')).json"
            $output = "$list.out"
            [IO.File]::WriteAllText($output, '')
            @{ Files = $left; Hunter = $hunter; Output = $output } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $list
            $start = [Diagnostics.ProcessStartInfo]::new([Environment]::ProcessPath)
            foreach ($argument in '-NoProfile', '-NonInteractive', '-File', $PSCommandPath, '-WorkFile', $list) { $start.ArgumentList.Add($argument) }
            $start.UseShellExecute = $false
            # The rules of the scanner run at the same time and can get in each other's way. On one processor that is less likely.
            if ($try -gt 1) { $start.Environment['DOTNET_PROCESSOR_COUNT'] = '1' }
            $process = [Diagnostics.Process]::Start($start)
            $size = 0
            $quiet = [Diagnostics.Stopwatch]::StartNew()
            while (!$process.WaitForExit(250)) {
                $now = [IO.FileInfo]::new($output).Length
                if ($now -ne $size) { $size = $now; $quiet.Restart() }
                if ($quiet.Elapsed.TotalSeconds -gt $FileLimit -or $clock.Elapsed.TotalSeconds -gt $TotalLimit) { break }
            }
            $ended = $process.HasExited
            if (!$ended) { $process.Kill($true); $process.WaitForExit() }

            $current = ''
            $seen = @()
            foreach ($line in [IO.File]::ReadAllLines($output)) {
                # A process that was ended can leave half a line. That file is not done.
                try { $entry = $line | ConvertFrom-Json } catch { continue }
                if (!$entry.Done) { $current = $entry.Name; continue }
                $current = ''
                $seen += $entry.Name
                if ($entry.Crashes) { $failures[$entry.Name] = "the scanner crashed: $($entry.Crashes[0])" }
                else { $scanned[$entry.Name] = @($entry.Findings) }
            }
            if ($current) {
                $seen += $current
                $failures[$current] = $ended ? 'the scanner stopped' : 'the scanner did not finish'
            }
            if (!$seen) { throw 'The scanner did not start. The reason is above this line, if there is one.' }
            foreach ($name in $seen | Where-Object { !$scanned.ContainsKey($_) }) { Write-Host "Try $try of $tries, $($name): $($failures[$name])." -ForegroundColor Yellow }
            $left = @($left | Where-Object { $_.Name -notin $seen })
        }
    }
}
finally { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction Ignore }

$unread = @($files | Where-Object { !$scanned.ContainsKey($_.Name) })
$problems = @()
$used = @()
foreach ($file in $files | Where-Object { $scanned.ContainsKey($_.Name) }) {
    foreach ($finding in $scanned[$file.Name]) {
        if ($finding.Hunter) {
            $match = @($accepted | Where-Object { $_.File -eq $file.Name -and $_.Rule -eq $finding.Rule -and $_.Text -ceq $finding.Text })
            if ($match) { $used += $match; continue }
        }
        elseif ($finding.Severity -notin 'Error', 'ParseError' -and $finding.Rule -notin $forbidden) { continue }
        $problems += "$($file.Name), line $($finding.Line): $($finding.Rule). $($finding.Message)`n    $($finding.Text)"
    }
}

foreach ($entry in $accepted | Where-Object { $_ -notin $used -and $_.File -notin $unread.Name }) { Write-Warning "accepted.psd1 lists $($entry.Text) in $($entry.File), but it was not found. Remove that entry." }
$problems | ForEach-Object { Write-Host $_ -ForegroundColor Red }
foreach ($file in $unread) { Write-Host "$($file.Name): not scanned, $($failures[$file.Name] ?? 'there was no time left')." -ForegroundColor Red }
if ($problems) { throw "The scan found $($problems.Count) problem$($problems.Count -eq 1 ? '' : 's') in $($files.Count) files. Correct the code. Only a maintainer adds a finding to accepted.psd1, after a review." }
if ($unread) { throw "$($unread.Count) of $($files.Count) files could not be scanned, so this scan does not count. This is a fault of the scanner, and not a finding in the code. Run the scan again." }
Write-Host "Scanned $($files.Count) files. No problems were found. Findings that were reviewed before: $($used.Count)."