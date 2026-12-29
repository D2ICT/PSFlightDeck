# PowerShell Flight Deck

Find, review and run PowerShell scripts for Microsoft 365 from a local web page. Built for engineers in small teams and MSPs.

- Runs on your own PC. Only your PC can open the page.
- Every run is report-only. This version cannot change a tenant.
- Sign-in tokens stay in memory and are removed when you close the session.
- New versions of modules are on the Updates page. Each file is checked before it is installed.
- Logs and reports go to `outputs`, which is never committed to Git.

## Start

1. Install PowerShell 7.6 or later and the three modules listed in [core/README.md](core/README.md).
2. In this folder, run:

   ```powershell
   ./launch-FlightDeck.ps1
   ```

Use a Global Reader account to sign in. Press Ctrl+C in PowerShell to stop.

## Tested versions

Core version 0.2.x uses these PowerShell modules:

| Module | Version |
|---|---|
| Pode | 2.14.2 |
| Pode.Web | 1.0.0-rc1 (prerelease) |
| Microsoft.Graph.Authentication | 2.41.1 |

The install commands are in [core/README.md](core/README.md).

## Folders

| Folder | What it holds |
|---|---|
| `core` | The framework and its web pages |
| `flightdecks` | The decks and their modules |
| `outputs` | Logs and reports from your runs. Contains customer data |
| `moduleBuilder` | The tool that creates new modules |

To add a module, use the [module builder](moduleBuilder/README.md). Each new module gets its own `SKILL.md`, a guide with the rules for people and AI agents.
