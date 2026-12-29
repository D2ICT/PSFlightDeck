function Update-ModuleItem {
    # Removes one user from one group. The script calls this only after the tech approves.
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)]$Value)
    if (!$Item.groupId -or !$Item.userId) { throw 'The group ID or user ID is missing, so nothing was removed.' }
    if ($PSCmdlet.ShouldProcess($Item.displayName, "Change the membership to '$Value'")) {
        # The request must end in /$ref. Without it, Graph can delete the user itself.
        Invoke-MgGraphRequest -Method DELETE -Uri "v1.0/groups/$($Item.groupId)/members/$($Item.userId)/`$ref" -ErrorAction Stop | Out-Null
    }
}
