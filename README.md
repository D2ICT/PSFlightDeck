# PowerShell Flight Deck

Find, review and run PowerShell scripts for Microsoft 365 from a local web page. Built for engineers in small teams and MSPs.

- Runs on your own PC. Only your PC can open the page.
- Every module starts with a read-only report. A module that makes changes shows a preview next, and changes only what you approve.
- Sign-in tokens stay in memory and are removed when you close the session.
- New versions of modules are on the Updates page. Each file is checked before it is installed.
- Logs and reports go to `outputs`, which is never committed to Git.

## Start

1. Install PowerShell 7.6 or later and the three modules listed in [core/README.md](core/README.md).
2. In this folder, run:

   ```powershell
   ./launch-FlightDeck.ps1
   ```

Use a Global Reader account to sign in. An admin account is needed only to make changes. Press Ctrl+C in PowerShell to stop.

**If Microsoft shows "Need admin approval",** a Global Administrator must approve the read permissions once for that tenant, because a Global Reader cannot. Follow [these steps](core/README.md#fix-need-admin-approval).

## Tested versions

Core version 0.4.x uses these PowerShell modules:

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
