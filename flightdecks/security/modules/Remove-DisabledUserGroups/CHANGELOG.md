# Changelog: Remove-DisabledUserGroups

Every version of this module, newest first.

## 1.0.1

- Flight Deck checks the sign-in name before the script starts. A text that is empty or not a full sign-in name shows a message, and nothing runs.
- Needs core 0.5.0 or later. The script, the permissions and the results did not change.

## 1.0.0

- Reads the real data. The first finished version.
- Works on one disabled user. The sign-in name is required.
- Removes direct group memberships. Lists the groups that it must not change as skipped.
- Needs the permissions User.Read.All, GroupMember.Read.All and GroupMember.ReadWrite.All.

## 0.1.0

- Created with the module builder. A draft with sample data.
