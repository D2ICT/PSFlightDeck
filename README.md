# PowerShell Flight Deck

**From loose scripts to a shared toolkit. 
Take your team from M365 ClickOps to DevOps, one script at a time.**

## Why it exists

Most technicians collect small PowerShell scripts over the years. Each script has its own style, variable names and log location. On a live customer tenant, you need to know what a script does before you run it.

AI agents can now write a script in minutes, which makes this more important. The Flight Deck framework gives every module the same shape, whether a person or an AI agent wrote it. Each one reports first, keeps a log and has tests.

## Why another PowerShell project?

Larger open source and commercial platforms exist, and they may suit you better. Flight Deck is for teams that want something small:

- **Nothing to host.** It runs on your own PC, and only your PC can open the page. No server or database is needed.
- **No third-party programs to run.** Flight Deck does not use `.exe` tools or Node.js. It is started with PowerShell, and needs only three PowerShell modules. Modules that use Exchange Online need one more.
- **Readable.** The framework and modules are PowerShell scripts. Review them yourself, or point your AI agent at the repository and ask for a review.
- **A first step from ClickOps to DevOps.** Your team shares scripts that look and behave the same way.

## Safe by design, open to review

- **Report first.** Every module starts with a read-only report. Sign in with a Global Reader account.
- **Changes need approval.** A module that makes changes shows a preview (`-WhatIf`) next. You sign in with an admin account, check the list, and type the tenant's domain to approve it. Only the listed changes are made, and each one is checked again.
- **Evidence you can keep.** Every run has its own folder with a timestamped log and an HTML report.
- **File checks.** The core, the module builder and published modules are compared with a published list of file hashes. You see a warning if a file changed. Your own modules show as Unlisted. (Code-Signing coming soon)
- **Tests included.** Every module ships with tests that you can run yourself.
- **Secrets stay out of scripts.** You sign in through Microsoft's window. Sign-in tokens stay in memory and are removed when you close the session.

A script is still code. Read any module that you did not get from the published list before you run it, especially with an admin account.

### Security guidance

The design takes account of common safe-scripting practice: no `Invoke-Expression` or encoded commands, least privilege, and input checks such as naming rules and text length limits. It aims to validate all input, and that work continues.

For guidance on securing PowerShell itself, see the Australian Cyber Security Centre's [Securing PowerShell in the enterprise](https://www.cyber.gov.au/publication/securing-powershell-in-the-enterprise). Flight Deck's scripts are **not digitally signed**, so it does not meet a policy that allows only signed scripts. Signing will be added in the future as the product matures.

GitHub also checks the code after every push and in every pull request:

- **Code scan.** PSScriptAnalyzer looks for errors and forbidden commands. Injection Hunter looks for places where typed text could run as code.
- **Module tests.** The tests of every module run.
- **Secret scan.** gitleaks looks for passwords, keys and tokens in every commit.

These checks warn. They do not block a push, so a red check means that the code needs attention before you use it. The results are on the [Actions page](https://github.com/D2ICT/PSFlightDeck/actions).

If a check is red, open it and read the last lines:

- **Code scan:** they name the file, the line and the problem. Rewrite the code so that the scan no longer reports it. If Injection Hunter reports safe code that you cannot rewrite, explain why it is safe. Only the maintainer adds it to the [accepted list](.github/scan/accepted.psd1).
- **Module tests:** correct the module, not the test, unless the test itself is wrong.
- **Secret scan:** replace the password, key or token immediately. Deleting it from the file is not enough, because it stays in the Git history.

## Easy to update

Flight Deck checks GitHub for new modules and newer versions when it starts.

1. Open **Updates**. The menu shows how many modules have an update.
2. Click **What's new** to read what changed.
3. Click **Update**, **Update all** or, for a new module, **Install**.

- All files are checked against the published hashes before any are replaced. If a check fails, your installed version stays.
- If you edited a module, Flight Deck asks first and keeps a copy of your version.
- No updates are installed until you choose them.
- If you use Git, `git pull` works too.

The core is updated separately. See [Get a newer core](core/README.md#get-a-newer-core).

## Add your own

Copy a module folder into a deck, and Flight Deck picks it up. Reports show the tenant's own logo if it has one.

## Quick start

You need Windows, PowerShell 7.6 or later, and a Global Reader account.

1. Install the modules:

   ```powershell
   Install-PSResource -Name Pode -Version 2.14.2
   Install-PSResource -Name Pode.Web -Version 1.0.0-rc1 -Prerelease
   Install-PSResource -Name Microsoft.Graph.Authentication -Version 2.41.1
   ```

   Modules that use Exchange Online, such as `Get-EmailTrace`, also need `Install-PSResource -Name ExchangeOnlineManagement -Version 3.10.1`.

2. Download or clone this repository. In its folder, run:

   ```powershell
   ./launch-FlightDeck.ps1
   ```

3. Open a module, click **Run report** and sign in.

Press Ctrl+C in PowerShell to stop.

## Before you use it in production

Follow best practice:

- Try it in a development or test tenant first.
- Read the module's README for its permissions and limits.
- Attach the log and report to the ticket. They contain customer data.

## Contribute

Modules from contributors are welcome.

1. Plan it and create it with the [module builder](moduleBuilder/README.md).
2. Let your AI agent build it from the module's `SKILL.md`.
3. Run `./Invoke-Tests.ps1` in the module's folder (needs Pester 5.5 or later).
4. Run it in a development tenant.
5. [Open a feature request](https://github.com/D2ICT/PSFlightDeck/issues/new). Remove all customer data. A maintainer reads every line before it is published.

## Folders

| Folder | What it holds |
|---|---|
| `core` | The framework and its web pages |
| `flightdecks` | The decks and their modules |
| `moduleBuilder` | The tool that creates new modules |
| `outputs` | Logs and reports from your runs. Contains customer data and is never committed to Git |

## License

[MIT](LICENSE)
