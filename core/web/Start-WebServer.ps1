<#
.SYNOPSIS
  The Flight Deck pages. launch-FlightDeck.ps1 starts this script. Do not run it yourself.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][int]$Port,
    [Parameter(Mandatory)][string]$Key,
    [Parameter(Mandatory)][hashtable]$Session,
    [Parameter(Mandatory)][hashtable]$Config,
    [AllowNull()]$PublishedHash,
    [Parameter(Mandatory)]$CoreCheck,
    [Parameter(Mandatory)]$BuilderCheck,
    [AllowEmptyString()][string]$UpdateNotice,
    [switch]$NoBrowser
)

$public = Join-Path $PSScriptRoot 'public'

Start-PodeServer -Threads 4 -ScriptBlock {
    # Listens on this PC only.
    Add-PodeEndpoint -Address localhost -Port $Port -Protocol Http
    New-PodeLogTerminalMethod | Enable-PodeErrorLogging
    Set-PodeState -Name 'session' -Value $Session | Out-Null
    Set-PodeState -Name 'config' -Value ([hashtable]::Synchronized($Config)) | Out-Null
    Set-PodeState -Name 'published' -Value ([hashtable]::Synchronized(@{ Rows = $PublishedHash; Core = $CoreCheck; Builder = $BuilderCheck })) | Out-Null
    Set-PodeState -Name 'updates' -Value (New-UpdateState) | Out-Null

    # Checking and installing run in the background, so that a slow answer from GitHub never blocks a page.
    Add-PodeTask -Name 'CheckUpdates' -ScriptBlock {
        $state = Get-PodeState -Name 'updates'
        Update-UpdateState -State $state -PublishedHash (Get-PodeState -Name 'published').Rows -HashFileUrl (Get-PodeState -Name 'config').HashFileUrl
    }
    Add-PodeTask -Name 'InstallUpdates' -ScriptBlock { Invoke-UpdateQueue }
    Register-PodeEvent -Type Running -Name 'CheckUpdates' -ScriptBlock { Invoke-PodeTask -Name 'CheckUpdates' | Out-Null }

    # Open the browser only once the server is ready to answer.
    if (!$NoBrowser) { Register-PodeEvent -Type Running -Name 'OpenBrowser' -ArgumentList "http://localhost:$Port/?key=$Key" -ScriptBlock { param($Url) Start-Process $Url } }
    Register-PodeEvent -Type Terminate -Name 'CloseSession' -ScriptBlock { Close-TenantSession -Session (Get-PodeState -Name 'session') }
    Add-PodeTimer -Name 'WatchSession' -Interval 1 -ScriptBlock { 
        $config = Get-PodeState -Name 'config'
        Update-TenantSession -Session (Get-PodeState -Name 'session') -IdleMinutes $config.IdleMinutes -ChangeIdleMinutes $config.ChangeIdleMinutes
    }

    Add-PodeMiddleware -Name 'LaunchKey' -ArgumentList $Key, $Port -ScriptBlock {
        param($Key, $Port)
        if ($WebEvent.Request.Host -notin "localhost:$Port", "127.0.0.1:$Port") { Set-PodeResponseStatus -Code 403; return $false }
        if ($WebEvent.Query['key'] -ceq $Key) {
            Set-PodeHeader -Name 'Set-Cookie' -Value "flightdeck=$Key; Path=/; HttpOnly; SameSite=Strict"
            Move-PodeResponseUrl -Url '/'
            return $false
        }
        if ((Get-PodeCookie -Name 'flightdeck').Value -cne $Key) { Set-PodeResponseStatus -Code 403; return $false }
        # Another program on this PC can also have a localhost address, and browsers treat it as the same site. Refuse its requests.
        $origin = Get-PodeHeader -Name 'Origin'
        if ($WebEvent.Method -ne 'get' -and $origin -notin "http://localhost:$Port", "http://127.0.0.1:$Port") { Set-PodeResponseStatus -Code 403; return $false }
        return $true
    }

    Initialize-PodeWebTemplates -Title 'PowerShell Flight Deck' -Theme Custom -NoPageFilter -FavIcon '/flightdeck/logo.svg' -Security Default
    Add-PodeWebCustomTheme -Name 'FlightDeck' -Base light -ColourScheme light -CodeTheme light -FontFamily 'Segoe UI', 'sans-serif' `
        -BackgroundColourConfig (New-PodeWebBackgroundColourConfig -Page '#ffffff' -Primary '#ffffff' -Secondary '#f2f4f7' -Tertiary '#f2f4f7') `
        -BorderColourConfig (New-PodeWebBorderColourConfig -Primary '#c9d0d7' -Secondary '#596d90' -Tertiary '#dce1e6') `
        -TextColourConfig (New-PodeWebTextColourConfig -Primary '#1f2733' -Secondary '#4d5963' -Tertiary '#1f2733' -Link '#596d90' -HoverPrimary '#3f4f6d' -HoverSecondary '#ffffff') `
        -NavColourConfig (New-PodeWebNavColourConfig -Background '#596d90' -Border '#596d90' -Text '#ffffff' -HoverText '#ffffff')
    Add-PodeStaticRoute -Path '/flightdeck' -Source $public
    Import-PodeWebStylesheet -Url '/flightdeck/flightdeck.css'
    Import-PodeWebJavaScript -Url '/flightdeck/flightdeck.js'

    # A report opens in its own tab. The sandbox stops a script inside it from reaching Flight Deck or the internet.
    Add-PodeRoute -Method Get -Path '/report' -ScriptBlock {
        $run = Get-FlightDeckRunById -Id $WebEvent.Query['value']
        $ReportPath = $run ? (Join-Path $run.Path 'report.html') : ''
        if (!$ReportPath -or !(Test-Path $ReportPath)) { Set-PodeResponseStatus -Code 404; return }
        Set-PodeHeader -Name 'Content-Security-Policy' -Value "sandbox allow-scripts; default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data:"
        Write-PodeHtmlResponse -Value (Read-SharedFile $ReportPath)
    }
    Add-PodeRoute -Method Get -Path '/menu' -ArgumentList $Port -ScriptBlock {
        param($Port)
        $updates = Get-PodeState -Name 'updates'
        $counts = @{}
        Get-FlightDeck | ForEach-Object { $counts["deck-$($_.Id -replace '\W', '-')"] = $_.Count }
        Write-PodeJsonResponse -Value @{ version = (Get-PodeState -Name 'config').Version; address = "localhost:$Port"; ready = $updates.Ready; updates = @($updates.Updates).Count; decks = $counts }
    }

    New-PodeWebPageGroup -Name 'Modules' -Icon 'view-module'

    # Home
    Add-PodeWebPage -Name 'Home' -Path '/' -HomePage -Icon 'home' -NoTitle -NoBreadcrumb -ArgumentList $UpdateNotice -ScriptBlock {
        param($UpdateNotice)
        Invoke-PageContent {
            $coreCheck = (Get-SharedItem 'published').Core
            if ($coreCheck.Status -eq 'Changed') {
                $files = $coreCheck.Files -join ', '
                New-PodeWebRaw -Value "<div class='fd-note fd-changed'><strong>Flight Deck's core files have been changed.</strong> They differ from the version published on GitHub. Continue only if you know who changed them and why.<br>$(ConvertTo-SafeHtml $files)</div>"
            }
            $builderCheck = (Get-SharedItem 'published').Builder
            if ($builderCheck.Status -eq 'Changed') {
                $files = $builderCheck.Files -join ', '
                New-PodeWebRaw -Value "<div class='fd-note fd-changed'><strong>The module builder's files have been changed.</strong> They differ from the version published on GitHub. Do not create modules with it unless you know who changed them and why.<br>$(ConvertTo-SafeHtml $files)</div>"
            }
            if ($UpdateNotice) { New-PodeWebRaw -Value "<div class='fd-note fd-update'>$(ConvertTo-SafeHtml $UpdateNotice)</div>" }
            $decks = @(Get-FlightDeck)
            foreach ($warning in $decks.Warning | Where-Object { $_ }) { New-PodeWebRaw -Value "<div class='fd-note fd-update'>$(ConvertTo-SafeHtml $warning)</div>" }
            $unreadable = @(Get-UnreadableRun)
            if ($unreadable) {
                New-PodeWebRaw -Value "<div class='fd-note fd-update'>$($unreadable.Count -eq 1 ? '1 run is' : "$($unreadable.Count) runs are") not shown, because run.json is empty or cannot be read: $(ConvertTo-SafeHtml ($unreadable[0..2] -join ', '))$($unreadable.Count -gt 3 ? ' and more' : '').</div>"
            }
            New-PodeWebHeader -Size 1 -Value 'Choose a flight deck'
            New-PodeWebGrid -Id 'decks' -Width 4 -Cells @(
                foreach ($deck in $decks) {
                    New-PodeWebCell -Content @(
                        New-PodeWebContainer -Id "deck-$($deck.Id -replace '\W', '-')" -NoBackground -Content @(
                            New-PodeWebLink -Value (ConvertTo-SafeHtml $deck.Title) -Url "/deck/$([uri]::EscapeDataString($deck.Id))" | Add-PodeWebClass -Value 'stretched-link'
                            New-PodeWebParagraph -Value (ConvertTo-SafeHtml $deck.Description)
                            New-PodeWebText -Value "$($deck.Count) module$($deck.Count -eq 1 ? '' : 's')" -Style Bold
                        )
                    )
                }
            )
            New-PodeWebRaw -Value "<h2 class='fd-h2'>Recent runs</h2><p class='fd-soft'>Read from the run.json files in the outputs folder.</p>"
            New-PodeWebTable -Name 'Recent runs' -Id 'recent-runs' -Paginate -PageSize 10 -Sort -Filter -NoExport -NoRefresh -Columns @(
                Initialize-PodeWebTableColumn -Key 'Script'
                Initialize-PodeWebTableColumn -Key 'Tenant'
                Initialize-PodeWebTableColumn -Key 'Result'
                Initialize-PodeWebTableColumn -Key 'When'
            ) -ScriptBlock {
                $request = $WebEvent.Data
                $page = Get-FlightDeckRunPage -Filter $request.Filter -SortColumn "$($request.SortColumn)" -SortDirection $request.SortDirection -PageIndex $request.PageIndex -PageSize $request.PageSize -ActiveRunId (Get-ActiveRunId)
                $rows = @(foreach ($run in $page.Items) {
                        [ordered]@{
                            Script = New-PodeWebLink -Value (ConvertTo-SafeHtml $run.Module) -Url (Get-RunUrl $run.Id)
                            Tenant = ConvertTo-SafeHtml $run.Tenant
                            Result = New-ResultBadge $run.Result
                            When   = $run.When
                        }
                    })
                if ($rows) {
                    $rows | Update-PodeWebTable -Id 'recent-runs' -PageIndex $page.PageIndex -TotalItemCount $page.Total
                    Update-PodeWebText -Id 'run-count' -Value "Showing $($page.First) to $($page.First + $rows.Count - 1) of $($page.Total) runs"
                }
                else {
                    Clear-PodeWebTable -Id 'recent-runs'
                    Update-PodeWebText -Id 'run-count' -Value ($request.Filter ? 'No runs match that search.' : 'No runs yet.')
                }
            }
            New-PodeWebText -Id 'run-count' -Value ' '
        }
    }

    # One page for each deck folder, nested under Modules
    $index = 0
    foreach ($deck in Get-FlightDeck) {
        Add-PodeWebPage -Name "deck-$($deck.Id -replace '\W', '-')" -DisplayName "$($deck.Title) ($($deck.Count))" -NoTitle -Path "/deck/$($deck.Id)" -Group 'Modules' -Icon $deck.Icon -Index ($index++) -NoBreadcrumb -ArgumentList $deck.Id -ScriptBlock {
            param($DeckId)
            Invoke-PageContent {
                $deck = Get-FlightDeck | Where-Object Id -EQ $DeckId
                if (!$deck) { return New-PodeWebAlert -Type Warning -Value 'This deck folder was removed. Restart Flight Deck to update the menu.' }
                New-PodeWebRaw -Value "<h1 class='fd-h1'>$(ConvertTo-SafeHtml $deck.Title)</h1><p class='fd-soft'>$(ConvertTo-SafeHtml $deck.Readme)</p>"
                if (!$deck.Count) { return New-PodeWebRaw -Value "<p class='fd-note fd-unlisted'>This deck has no modules yet.</p>" }
                New-PodeWebTable -Name 'Modules' -Id "modules-$($DeckId -replace '\W', '-')" -NoExport -NoRefresh -SimpleFilter -ArgumentList $DeckId -ScriptBlock {
                    param($DeckId)
                    $withUpdate = @((Get-SharedItem 'updates').Updates.Name)
                    foreach ($module in Get-FlightDeckModule -Deck $DeckId) {
                        [ordered]@{
                            Module = @((New-PodeWebLink -Value (ConvertTo-SafeHtml $module.Title) -Url "/module?value=$($module.Name)"), $(if ($module.Draft) { New-PodeWebBadge -Value 'Draft' -Colour Cyan }), (New-PodeWebParagraph -Value (ConvertTo-SafeHtml $module.Description))) | Where-Object { $_ }
                            Mode   = $module.Mode -eq 'Update' ? 'Can make changes' : 'Report only'
                            Updates = $module.Name -in $withUpdate ? (New-PodeWebLink -Value 'Update available' -Url '/updates') : ''
                            Check  = $module.Problem ? (New-PodeWebBadge -Value 'Config problem' -Colour Red) : (New-CheckBadge (Get-ModuleCheck $module).Status)
                        }
                    }
                }
            }
        }
    }

    # Module page
    Add-PodeWebPage -Name 'Module' -Path '/module' -Hide -NoTitle -NoBreadcrumb -NoBackArrow -ScriptBlock {
        Invoke-PageContent {
            $module = Get-FlightDeckModule -Name "$($WebEvent.Query['value'] -replace '[^A-Za-z0-9_-]')" | Select-Object -First 1
            if (!$module) { return New-PodeWebAlert -Type Warning -Value 'That module was not found.' }
            $deck = Get-FlightDeck | Where-Object Id -EQ $module.Deck
            New-PodeWebRaw -Value "<a class='fd-back' href='/deck/$([uri]::EscapeDataString($module.Deck))'>Back to $(ConvertTo-SafeHtml $deck.Title)</a><h1 class='fd-h1'>$(ConvertTo-SafeHtml $module.Title)</h1>$(Get-ModuleTextHtml $module)"
            if ($module.Draft) { New-PodeWebRaw -Value "<div class='fd-note fd-update'><strong>Draft.</strong> This module is not finished. Do not rely on its results. Its permissions are not requested at sign-in.$(if ($module.ToDo) { " Still to do:<ul>$(-join ($module.ToDo | ForEach-Object { "<li>$(ConvertTo-SafeHtml $_)</li>" }))</ul>" })</div>" }
            if ($module.Problem) { return New-PodeWebRaw -Value "<div class='fd-note fd-changed'><strong>This module cannot run.</strong> $(ConvertTo-SafeHtml $module.Problem)</div>" }

            $update = (Get-SharedItem 'updates').Updates | Where-Object Name -EQ $module.Name
            if ($update) { New-PodeWebRaw -Value "<div class='fd-note fd-update'>Version $(ConvertTo-SafeHtml $update.Available) is available. You have $(ConvertTo-SafeHtml $module.Version). <a href='/updates'>Go to Updates</a></div>" }

            $check = Get-ModuleCheck $module
            $notes = @{
                Verified    = 'All files match the published versions on GitHub.'
                Changed     = 'This script differs from the published version. Read it before you run it.'
                Unlisted    = "This script is not in the published list. It may be your own or a colleague's."
                Unavailable = (Get-SharedItem 'config').HashFileUrl ? 'The published list on GitHub could not be reached, so the files were not compared.' : 'Flight Deck is not published on GitHub yet, so there is no list to compare the files with. Read the script before you run it.'
            }
            New-PodeWebRaw -Value "<div class='fd-note fd-$($check.Status.ToLowerInvariant())'><strong>$(Get-CheckLabel $check.Status).</strong> $(ConvertTo-SafeHtml $notes[$check.Status])</div>"

            if ($module.Mode -eq 'Update') { New-PodeWebRaw -Value (Get-StepHtml -Current 1) }
            New-PodeWebGrid -Id 'module-grid' -Cells @(
                New-PodeWebCell -Width '6' -Content @(
                    New-PodeWebForm -Name 'Run' -Id "run-form-$($module.Name)" -SubmitText 'Run report' -ArgumentList $module.Name -Content @(
                        foreach ($parameter in $module.Parameters) {
                            if ($parameter.Type -eq 'Switch') { New-PodeWebCheckbox -Name $parameter.Name -DisplayName $parameter.Label -Selected:([bool]$parameter.Default) }
                            else { New-PodeWebTextbox -Name $parameter.Name -DisplayName $parameter.Label -Value "$($parameter.Default)" }
                        }
                        # A form needs at least one element, and a module may have no options.
                        New-PodeWebRaw -Value '<span></span>'
                    ) -ScriptBlock {
                        param($Name)
                        Invoke-FormRun -Name $Name -Data $WebEvent.Data
                    }
                    New-PodeWebButton -Name 'View script' -Id "view-$($module.Name)" -Colour Light -ArgumentList $module.Name -ScriptBlock { param($Name) Show-PodeWebModal -Id "script-$Name" }
                    New-PodeWebRaw -Value "<p class='fd-soft'>$($module.Mode -eq 'Update' ? 'Starts with step 1. It lists what is there now and changes nothing.' : 'Reads data only. It cannot change the tenant.')$((Test-ExchangeModule $module) ? ' The first run in a session opens a second Microsoft window, for Exchange Online. Use the same account.' : '')</p>"
                )
                New-PodeWebCell -Width '6' -Content (New-PodeWebRaw -Value (Get-FactHtml (Get-ModuleFact $module)))
            )
            New-PodeWebModal -Name (Split-Path $module.Script -Leaf) -Id "script-$($module.Name)" -Size Large -CloseText 'Close' -Content @(
                # The invoke script first, then the config and functions it uses.
                foreach ($file in @(Get-Item $module.Script) + @(Get-ChildItem $module.Path -File | Where-Object Extension -In '.ps1', '.psd1') + @(Get-ChildItem (Join-Path $module.Path 'functions') -File -ErrorAction SilentlyContinue) | Select-Object -Unique) {
                    New-PodeWebRaw -Value "<h2 class='fd-file'>$(ConvertTo-SafeHtml ([IO.Path]::GetRelativePath($module.Path, $file.FullName).Replace('\', '/')))</h2>"
                    New-PodeWebCodeBlock -Value (Get-Content $file.FullName -Raw) -NoHighlight
                }
            )
            if ($check.Status -eq 'Changed') { New-ChangedScriptDialog -Module $module -Files $check.Files }
        }
    }

    # Run page
    Add-PodeWebPage -Name 'Run' -Path '/run' -Hide -NoTitle -NoBackArrow -ScriptBlock {
        Invoke-PageContent {
            $run = Get-FlightDeckRunById -Id $WebEvent.Query['value'] -ActiveRunId (Get-ActiveRunId)
            if (!$run) { return New-PodeWebAlert -Type Warning -Value 'That run was not found.' }
            # The module may have been removed since. The run still shows.
            $module = Get-FlightDeckModule -Name $run.Module | Select-Object -First 1
            Set-PodeWebBreadcrumb -Items @(
                New-Breadcrumb -Name 'Home' -Url '/'
                if ($module) {
                    New-Breadcrumb -Name (Get-FlightDeck | Where-Object Id -EQ $module.Deck).Title -Url "/deck/$([uri]::EscapeDataString($module.Deck))"
                    New-Breadcrumb -Name $run.Module -Url "/module?value=$($run.Module)"
                }
                else { New-Breadcrumb -Name $run.Module -Url '/' }
                New-Breadcrumb -Name $run.RunId -Url '#' -Active
            )
            $hasReport = $run.Result -ne 'Running' -and (Test-Path (Join-Path $run.Path 'report.html')) -and (Get-Item (Join-Path $run.Path 'report.html')).Length
            New-PodeWebGrid -Id 'run-grid' -Cells @(
                New-PodeWebCell -Width '3' -Content @(
                    if ($module -and !$module.Problem) {
                        New-PodeWebButton -Name 'New Run' -Id "new-$($run.Module)" -FullWidth -DataValue $run.Tenant -ArgumentList $run.Module -ScriptBlock { param($Name) Invoke-NewRun -Name $Name -LastTenant $WebEvent.Data['Value'] }
                    }
                    New-PodeWebContainer -Id 'run-list' -NoBackground -Content @(
                        New-PodeWebText -Value 'Runs' -Style Bold
                        foreach ($other in Get-FlightDeckRun -Module $run.Module -ActiveRunId (Get-ActiveRunId) | Sort-Object SortKey -Descending) {
                            New-PodeWebLink -Value "$($other.When)`n$(ConvertTo-SafeHtml $other.Tenant)" -Url (Get-RunUrl $other.Id) |
                                Add-PodeWebClass -Value 'run-row', "run-$($other.Result.ToLowerInvariant() -replace ' ', '-')", ($other.Id -eq $run.Id ? 'run-open' : 'run-other')
                        }
                    )
                )
                New-PodeWebCell -Width '9' -Content @(
                    New-PodeWebRaw -Value "<h1 class='fd-runtitle'>$(ConvertTo-SafeHtml $run.Module)<br><span>$($run.When)</span></h1>"
                    # The page looks the same as during the run itself, so without this the tech can miss the Microsoft window.
                    $waiting = $run.Result -eq 'Running' -and (Test-SignInWait (Get-RunLog $run))
                    if ($waiting) {
                        New-PodeWebBadge -Value 'Waiting for sign-in' -Colour Yellow
                        New-PodeWebRaw -Value "<div class='fd-note fd-waiting' role='alert'><strong>Sign in to Exchange Online to continue.</strong> Look for a second Microsoft window. It can be behind your browser.</div>"
                    }
                    else { New-ResultBadge $run.Result }
                    if ($run.Result -eq 'Pass with warnings') { New-PodeWebRaw -Value "<span class='fd-soft fd-why'>Some items failed. The report lists them.</span>" }
                    if ($hasReport) { New-PodeWebButton -Name 'Open report' -Id 'open-report' -Url "/report?value=$([uri]::EscapeDataString($run.Id))" -NewTab -Icon 'open-in-new' }
                    if ($run.Result -eq 'Fail') { New-PodeWebRaw -Value (Get-FailureHtml (Get-RunLog $run)) }
                    if ($module.Mode -eq 'Update' -and !$module.Problem) {
                        New-PodeWebRaw -Value (Get-RunStepHtml $run)
                        New-NextStep -Run $run -Module $module
                    }
                    New-PodeWebGrid -Id 'run-facts' -Cells @(
                        foreach ($fact in @(@('Tenant', $run.Tenant), @('Mode', (@{ Preview = 'Preview'; Applied = 'Changes applied' }["$($run.Mode)"] ?? 'Report only')), @('Version', ($run.Version ? $run.Version : 'Unknown')), @('File check', ($run.HashVerified ? 'Verified' : 'Not verified')))) {
                            New-PodeWebCell -Content @((New-PodeWebParagraph -Value $fact[0]), (New-PodeWebText -Value (ConvertTo-SafeHtml $fact[1]) -Style Bold))
                        }
                    )
                    if ($run.Result -eq 'Running') {
                        New-PodeWebProgress -Name 'Run progress' -Id 'run-progress' -Value (Get-RunProgress (Get-RunLog $run)) -Striped -Animated -HideLabel
                        New-PodeWebButton -Name 'Stop run' -Id 'stop-run' -Colour Light -DataValue $run.Id -ScriptBlock { Stop-SessionRun -Session (Get-SharedItem 'session') -Id $WebEvent.Data['Value'] }
                        New-PodeWebTimer -Id "timer-$($run.Id -replace '\W', '-')$($waiting ? '-waiting' : '')" -Interval 1 -ArgumentList $run.Id, $waiting -ScriptBlock {
                            # Pode.Web keeps the arguments of the first timer with an Id, so each state has its own Id.
                            param($Id, $Waiting)
                            $run = Get-FlightDeckRunById -Id $Id -ActiveRunId (Get-ActiveRunId)
                            $log = Get-RunLog $run
                            Update-LogBlock $log
                            Update-PodeWebProgress -Id 'run-progress' -Value (Get-RunProgress $log)
                            if ($run.Result -ne 'Running' -or (Test-SignInWait $log) -ne $Waiting) { Reset-PodeWebPage }
                        }
                    }
                    New-PodeWebTabs -Id 'run-tabs' -Tabs @(
                        New-PodeWebTab -Name 'Log' -Content (New-LogBlock (Get-RunLog $run))
                        New-PodeWebTab -Name 'Files' -Content @(
                            $folder = "outputs/$(ConvertTo-SafeHtml $run.Id)"
                            New-PodeWebRaw -Value "<dl class='fd-facts'><div><dt>Report</dt><dd>$($hasReport ? "<a href='/report?value=$([uri]::EscapeDataString($run.Id))' target='_blank' rel='noopener'>$folder/report.html</a>" : 'No report.html in this run')</dd></div><div><dt>Log</dt><dd>$folder/log.txt</dd></div></dl>"
                        )
                        New-PodeWebTab -Name 'run.json' -Content (New-PodeWebCodeBlock -Value (Read-SharedFile (Join-Path $run.Path 'run.json')) -NoHighlight)
                    )
                )
            )
            if ($module -and !$module.Problem) {
                $check = Get-ModuleCheck $module
                if ($check.Status -eq 'Changed') { New-ChangedScriptDialog -Module $module -Files $check.Files }
            }
        }
    }

    # Updates page. Pode.Web keeps the first ArgumentList of each button and table, so they read what can change from the shared state.
    Add-PodeWebPage -Name 'Updates' -Path '/updates' -Icon 'update' -NoTitle -NoBreadcrumb -ScriptBlock {
        Invoke-PageContent {
            $updates = Get-SharedItem 'updates'
            $config = Get-SharedItem 'config'
            $queue = @($updates.Queue)
            $busy = [bool]$queue
            $checked = $updates.CheckedAt ? "Last checked $($updates.CheckedAt.ToString('d MMM yyyy, HH:mm', [cultureinfo]::InvariantCulture))." : ($updates.Ready ? 'Not checked yet.' : 'Checking for updates.')
            New-PodeWebContainer -Id 'updates-head' -NoBackground -Content @(
                New-PodeWebRaw -Value "<div><h1 class='fd-h1'>Updates</h1><p class='fd-soft'>$checked</p></div>"
                New-PodeWebButton -Name 'Check again' -Id 'check-again' -Colour Light -Disabled:$busy -ScriptBlock {
                    $updates = Get-SharedItem 'updates'
                    if (![Threading.Monitor]::TryEnter($updates.Gate)) { return Show-PodeWebToast -Title 'Already updating' -Message 'Wait for the current updates to finish.' }
                    try { $updates.Results = @(); Update-UpdateCheck } finally { [Threading.Monitor]::Exit($updates.Gate) }
                    Reset-PodeWebPage
                }
            )
            if ($busy -or !$updates.Ready) {
                # Shows the page again when a module is finished.
                New-PodeWebTimer -Id "updates-timer-$($queue.Count)-$($updates.Ready)" -Interval 1 -ArgumentList $queue.Count, $updates.Ready -ScriptBlock {
                    param($Count, $Ready)
                    $updates = Get-SharedItem 'updates'
                    if (@($updates.Queue).Count -ne $Count -or $updates.Ready -ne $Ready) { Reset-PodeWebPage }
                }
            }
            $results = @($updates.Results)
            if ($results) {
                New-PodeWebRaw -Value (-join (Get-UpdateResultHtml $results))
                $saved = @($results | Where-Object SavedCopy)
                if ($saved) { New-PodeWebContainer -Id 'saved-copies' -NoBackground -Content @($saved | ForEach-Object { New-SavedCopyButton -Result $_ -ShowTitle:($saved.Count -gt 1) }) }
            }
            if ($updates.CheckFailed) { New-PodeWebRaw -Value "<div class='fd-note fd-unavailable'><strong>Could not check for updates.</strong> The published list on GitHub could not be reached. Your modules still work.</div>" }
            if ($updates.CoreVersion) { New-PodeWebRaw -Value (Get-CoreUpdateHtml -Version $updates.CoreVersion -Installed $config.Version) }

            $items = @($updates.Updates)
            if ($items) {
                $editedFiles = Get-EditedUpdate
                $ready = Get-ReadyUpdate
                $editedReady = @($ready | Where-Object { $editedFiles.ContainsKey($_) })
                New-PodeWebContainer -Id 'updates-bar' -NoBackground -Content @(
                    New-PodeWebText -Value ($items.Count -eq 1 ? '1 module has an update available' : "$($items.Count) modules have an update available") -Style Bold
                    # With one module, its own Update button does the same.
                    if ($ready.Count -gt 1) {
                        New-PodeWebButton -Name 'Update all' -Id 'update-all' -Disabled:$busy -DataValue ($editedReady ? 'ask' : 'start') -ScriptBlock {
                            if ($WebEvent.Data['Value'] -eq 'ask') { return Show-PodeWebModal -Id 'edited-all' }
                            Start-ModuleUpdate -Name (Get-ReadyUpdate)
                        }
                    }
                )
                New-PodeWebTable -Name 'Updates' -Id 'updates' -DataColumn 'Name' -NoExport -NoRefresh -Columns @(
                    Initialize-PodeWebTableColumn -Key 'Name' -Name 'Module'
                    Initialize-PodeWebTableColumn -Key 'Deck'
                    Initialize-PodeWebTableColumn -Key 'Installed'
                    Initialize-PodeWebTableColumn -Key 'Available'
                    Initialize-PodeWebTableColumn -Key 'Action'
                ) -ScriptBlock {
                    $updates = Get-SharedItem 'updates'
                    $queue = @($updates.Queue)
                    $titles = Get-DeckTitle
                    $editedFiles = Get-EditedUpdate
                    foreach ($item in $updates.Updates) {
                        $isEdited = $editedFiles.ContainsKey($item.Name)
                        [ordered]@{
                            Name      = @((New-PodeWebText -Value $item.Title -Style Bold), (New-PodeWebParagraph -Value $item.Name), (New-PodeWebRaw -Value "$(-join (Get-UpdateNoteHtml -Item $item -Edited $isEdited)) "), $(if ($item.HasChangelog) { New-WhatsNewButton -Name $item.Name })) | Where-Object { $_ }
                            Deck      = ConvertTo-SafeHtml $titles[$item.Deck]
                            Installed = $item.Installed
                            Available = $item.Available
                            Action    = New-PodeWebButton -Name (Get-QueueLabel -Name $item.Name -Action 'Update' -Queue $queue) -Id "update-$($item.Name)" -Disabled:($queue -or $item.Blocked) -DataValue ($isEdited ? 'ask' : 'start') -ArgumentList $item.Name -ScriptBlock {
                                param($Name)
                                if ($WebEvent.Data['Value'] -eq 'ask') { return Show-PodeWebModal -Id "edited-$Name" }
                                Start-ModuleUpdate -Name $Name
                            }
                        }
                    }
                }
                foreach ($name in $editedReady) { New-EditedModuleDialog -Id "edited-$name" -Name $name -Files $editedFiles[$name] }
                if ($editedReady -and $ready.Count -gt 1) { New-EditedModuleDialog -Id 'edited-all' -Files @($editedReady | ForEach-Object { $editedFiles[$_] }) }
            }
            elseif ($updates.CheckedAt) { New-PodeWebRaw -Value "<p class='fd-note fd-verified'>All modules are up to date.</p>" }

            if ($items -or $updates.NewModules) { New-WhatsNewDialog }
            if ($updates.NewModules) {
                New-PodeWebRaw -Value "<h2 class='fd-h2 fd-gap'>New modules</h2><p class='fd-soft'>On GitHub, but not on this PC. Each one is added to its deck.</p>"
                New-PodeWebTable -Name 'New modules' -Id 'new-modules' -DataColumn 'Name' -NoExport -NoRefresh -Columns @(
                    Initialize-PodeWebTableColumn -Key 'Name' -Name 'Module'
                    Initialize-PodeWebTableColumn -Key 'Deck'
                    Initialize-PodeWebTableColumn -Key 'Version'
                    Initialize-PodeWebTableColumn -Key 'Action'
                ) -ScriptBlock {
                    $updates = Get-SharedItem 'updates'
                    $queue = @($updates.Queue)
                    $titles = Get-DeckTitle
                    foreach ($item in $updates.NewModules) {
                        [ordered]@{
                            Name    = @((New-PodeWebText -Value $item.Title -Style Bold), (New-PodeWebParagraph -Value (ConvertTo-SafeHtml $item.Description)), (New-PodeWebRaw -Value "$(-join (Get-UpdateNoteHtml -Item $item)) "), $(if ($item.HasChangelog) { New-WhatsNewButton -Name $item.Name })) | Where-Object { $_ }
                            Deck    = ConvertTo-SafeHtml ($titles[$item.Deck] ?? $item.Deck)
                            Version = $item.Available
                            Action  = New-PodeWebButton -Name (Get-QueueLabel -Name $item.Name -Action 'Install' -Queue $queue) -Id "install-$($item.Name)" -Disabled:($queue -or $item.Blocked) -ArgumentList $item.Name -ScriptBlock { param($Name) Start-ModuleUpdate -Name $Name }
                        }
                    }
                }
            }
        }
    }
}
