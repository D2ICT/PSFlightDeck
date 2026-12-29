# {{Title}}

{{Description}}

## What it does

{{Details}}

{{ModeText}}

## Before you run it

This module is in the {{Deck}} deck. Start Flight Deck, open the module and click Run report. Do not run the script directly.

<!-- update -->
Flight Deck guides you through three steps:

1. **Report:** sign in with a Global Reader account and run the report. It changes nothing.
2. **Preview:** click Sign in to make changes and use an admin account. It reads everything again and lists each change.
3. **Apply changes:** check the list, then type the tenant's domain to approve it. Only the listed changes are made, and each one is checked again.

Nothing is undone automatically. The reports keep the old values.

<!-- /update -->
**Read permissions**

{{ReadPermissions}}

**Update permissions**

{{UpdatePermissions}}

**PowerShell modules**

{{RequiredModules}}

## Options

{{Options}}

## Understand the result

| Result | Meaning |
|---|---|
| Pass | The script finished. It does not mean that no problems were found |
| Pass with warnings | The script finished, but some items failed. The report lists them |
| Fail | The script stopped. The run page says what happened and what to do |

The report shows Compliant or Not compliant for each item. An item that cannot be checked is never shown as Compliant.

## About

Script: `{{Name}}.ps1`. Category: {{Category}}. Author: {{Author}}. License: MIT.
