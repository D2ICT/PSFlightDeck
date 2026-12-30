# Flight decks

Each folder here is a deck. A deck holds modules, and each module is one script that you can run from Flight Deck.

```
flightdecks/
  reports/                    a deck
    config.psd1               name, description and order of the deck
    README.md                 its first paragraph is shown on the deck's page
    modules/
      Get-LicenseReport/      a module
        config.psd1           everything Flight Deck shows and needs for the module
        Get-LicenseReport.ps1
        ...
```

**Flight Deck gets its details from the `config.psd1` files.** There is one in each deck and one in each module. To change a name, a description, a permission or an option, change it there. The files hold settings only, and Flight Deck does not run them as scripts.

## Adding and removing

- **Decks:** add or delete a folder in `flightdecks`, then restart Flight Deck to update the menu.
- **Modules:** create one with `moduleBuilder/New-BuildModule.ps1`, which writes the `config.psd1` for you. You can also add a folder to a deck's `modules` folder and refresh the deck page to see it. Published modules that you do not have are on the Updates page.

The rules for changing a module are in its own `SKILL.md`.

## The deck's config.psd1

```powershell
@{
    Title       = 'Reports'
    Description = 'Summaries to share with a customer'
    Icon        = 'folder-outline'
    Order       = 3
}
```

| Field | Where it is used | If you leave it out |
|---|---|---|
| `Title` | The menu, Home and the deck's page | The folder name |
| `Description` | The deck's card on Home | "No description yet" |
| `Icon` | Not shown in the current design. Keep `folder-outline` | `folder-outline` |
| `Order` | The position in the menu and on Home. The lowest number is first | Last |

Restart Flight Deck after you change this file. If the file is missing or damaged, the deck still works and Home shows a warning.

## The module's config.psd1

This example is a report with one option:

```powershell
@{
    Title             = 'Track groups with disabled users'
    Description       = 'Finds groups that still contain blocked accounts'
    Details           = 'Lists each blocked account that is still in a group. It changes nothing.'
    Category          = 'M365'
    Author            = 'D2ICT'
    License           = 'MIT'
    Draft             = $false
    ToDo              = @()
    Version           = '1.0.0'
    Script            = 'Get-DisabledUserGroups.ps1'
    Mode              = 'ReadOnly'
    ReadPermissions   = @('GroupMember.Read.All', 'User.Read.All')
    UpdatePermissions = @()
    RequiredModules   = @(
        @{ Name = 'Microsoft.Graph.Authentication'; Version = '2.41.1' }
    )
    Parameters        = @(
        @{ Name = 'IncludeGuests'; Label = 'Include guest accounts'; Type = 'Switch'; Default = $false }
    )
}
```

### What the tech sees

| Field | Required | Rule | Where it is used |
|---|---|---|---|
| `Title` | Yes | Up to 50 characters | The deck's page and the top of the module's page |
| `Description` | Yes | Up to 200 characters | The deck's page, and below the title on the module's page |
| `Details` | Yes | What the module does, reports on and changes | The module's page, after the tech clicks Show details |
| `Category` | Yes | `M365`, `AD`, `Azure` or `Tool`. M365 includes Entra and Exchange | Checked, but not shown on a page yet |
| `Author` | Yes | A name or a company, not an email address. It is public | Checked, but not shown on a page yet |
| `License` | Yes | Always `MIT` | Checked, but not shown on a page |
| `Version` | Yes | Three numbers, such as `1.0.0` | The module's page, each run, and the file check |
| `Draft` | No | `$true` while the module is not finished | Shows a Draft label. The permissions of a draft are not requested at sign-in |
| `ToDo` | No | One sentence for each open task | The module's page, while it is a draft. It must be empty before `Draft` is `$false` |

### What Flight Deck needs to run it

| Field | Required | Rule | What it does |
|---|---|---|---|
| `Script` | Yes | The folder name with `.ps1` | The script that Run report starts |
| `Mode` | Yes | `ReadOnly` for a name that starts with `Get-`. `Update` for `Set-`, `Add-`, `New-` and `Remove-` | Shows Report only or Can make changes. For now, every run is report-only |
| `ReadPermissions` | Yes | Microsoft Graph permissions with `Read` or `ReadBasic` in the name. Use the least access that works | Requested at sign-in |
| `UpdatePermissions` | For `Update` | Empty for `ReadOnly` | Shown on the module's page. Not requested yet |
| `ExchangeReadCommands` | For Exchange Online | The full name of each Exchange Online command that the script uses to read, such as `Get-Mailbox`. Each must start with `Get-`. `*` is not allowed | Flight Deck signs in to Exchange Online at the first run and loads only these commands. Shown on the module's page |
| `ExchangeUpdateCommands` | For Exchange Online, in an `Update` module | The full name of each Exchange Online command that makes a change, such as `Add-MailboxPermission` | Loaded only after Sign in to make changes. Shown on the module's page |
| `RequiredModules` | Yes | The name and lowest version of each PowerShell module. Use `@()` if there are none. Leave out `ExchangeOnlineManagement`, because Flight Deck adds it | Checked before the script starts. The run fails with an install command if one is missing |
| `MinimumCoreVersion` | No | Three numbers, such as `0.2.0`. The lowest core version that the module works with. Add it if the module uses something that an older core does not have | The Updates page does not install the module on an older core, and an older core does not run it |
| `Parameters` | No | See below | The options above Run report |

A module that uses Exchange Online needs `MinimumCoreVersion` `0.6.0` or later, also when it only reports. If it needs nothing from Microsoft Graph, use `ReadPermissions = @()`. An `Update` module needs `UpdatePermissions`, `ExchangeUpdateCommands` or both.

Each entry in `Parameters` is one option for the tech:

| Part | Rule |
|---|---|
| `Name` | The same name as in `param(...)` in the script. You cannot use `Tenant`, `LogPath`, `ReportPath`, `WhatIf` or `Confirm` |
| `Label` | The text next to the option |
| `Type` | `Switch` for a tick box, or `Text` for a text box |
| `Default` | The value at the start. An empty text is always allowed here |
| `Pattern` and `Hint` | For `Text`. `Pattern` is a regular expression, and the whole text must match it. `Hint` is the sentence that the tech sees if it does not, such as `Type a sign-in name, such as alex@contoso.com.` |
| `Choices` | For `Text`, in place of `Pattern`. The list of texts that the tech can type, in the same letter case |

Give every `Text` option a `Pattern` or `Choices`, and set `MinimumCoreVersion` to `0.5.0` or later. Flight Deck checks the text before a run starts. If it is not allowed, the message shows below the box and nothing runs. An option without them still works, but only its length and line breaks are checked.

An empty text is checked too. To let the tech leave an option empty, use a pattern such as `([0-9]{1,3})?`, or add `''` to `Choices`.

```powershell
        @{ Name = 'Location'; Label = 'Country code'; Type = 'Text'; Default = ''; Pattern = '[A-Z]{2}'; Hint = 'Type a country code of two capital letters, such as NZ.' }
        @{ Name = 'State'; Label = 'State of the account'; Type = 'Text'; Default = 'All'; Choices = @('All', 'Enabled', 'Disabled') }
```

If the tech must fill in at least one of several `Text` options, but it does not matter which, list their names in `AtLeastOne`, next to `Parameters`. Flight Deck then shows a message before the run starts. Keep the same check in the script, because core before 0.6.1 ignores this field.

```powershell
    AtLeastOne = @('SenderAddress', 'RecipientAddress')
```

### After you change it

1. Increase `Version`, and add the change to the module's `CHANGELOG.md`. Any changed file in a module needs a new version.
2. Run `Invoke-Tests.ps1` in the module's folder.
3. Refresh the module's page. If you changed a permission, close all tenant sessions and sign in again.

If a rule is broken, the module shows **Config problem** and cannot run. Its page says what to correct. A published module also shows **Changed** until its new version is in the published list.

Never put a tenant name, domain, person, password or key in a `config.psd1`.
