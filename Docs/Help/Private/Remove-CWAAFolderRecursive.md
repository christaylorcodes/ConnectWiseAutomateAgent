---
external help file:
Module Name: ConnectWiseAutomateAgent
online version:
schema: 2.0.0
---

# Remove-CWAAFolderRecursive

## SYNOPSIS
Performs depth-first removal of a folder and all its contents.

## SYNTAX

```
Remove-CWAAFolderRecursive -Path <String> [-WhatIf] [-Confirm] [<CommonParameters>]
```

## DESCRIPTION
Remove-CWAAFolderRecursive is a private helper that removes a folder depth-first: the contents of each subfolder are removed before the subfolder itself, and the root folder last. This maximizes cleanup even when some files are locked by running processes, which is common during agent uninstall and update operations. Standard `Remove-Item -Recurse` can fail entirely if any single file is locked; this removes everything it can and leaves only the genuinely locked items.

**Links are never followed.** The tree is walked with .NET (`DirectoryInfo.GetFileSystemInfos`), not `Get-ChildItem -Recurse` or `Remove-Item -Recurse`. A junction or symbolic link anywhere in the tree, including the root, is deleted as a link with the non-recursive `Directory.Delete`, and its target is left untouched. The module runs elevated, and some agent folders (such as `C:\Windows\Temp\_ltupdate`) can inherit permissions that let standard users create entries inside them, so following a planted link could delete files elsewhere.

**Only trusted folders are walked.** Right before descending into any folder, the root included, it re-reads the folder's attributes and calls `Test-CWAATrustedFolder`. The folder must not be a link and must be owned by SYSTEM or Administrators. Standard users cannot delete or rename entries they do not own, so they cannot swap such a folder for a junction between the check and the walk. A folder that fails is only deleted as a single entry (which works only when it is empty), so its contents stay in place.

Read-only attributes are cleared before deleting. All removal is best effort; items that cannot be deleted are skipped and logged to the debug stream. The caller's `$WhatIfPreference` and `$ConfirmPreference` propagate automatically through PowerShell's preference variable mechanism.

Used by `Clear-CWAAAgentFolder` (called from `Uninstall-CWAA`) to remove the agent installation directory (`C:\Windows\LTSVC`) and update staging directory (`C:\Windows\Temp\_ltupdate`), and by `Update-CWAA`.

## EXAMPLES

### Example 1
```powershell
# Called internally by Uninstall-CWAA after stopping agent services.
Remove-CWAAFolderRecursive -Path "$env:windir\LTSVC"
```

Removes the agent installation directory using the three-pass depth-first strategy.

## PARAMETERS

### -Path
The full path to the folder to remove. If the path does not exist, the function returns silently.

```yaml
Type: String
Required: True
Position: Named
Default value: None
```

### -WhatIf
Shows what would happen if the cmdlet runs. The cmdlet is not run.

### -Confirm
Prompts you for confirmation before running the cmdlet.

### CommonParameters
This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable, -InformationAction, -InformationVariable, -OutVariable, -OutBuffer, -PipelineVariable, -Verbose, -WarningAction, and -WarningVariable. For more information, see [about_CommonParameters](http://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

This function does not accept pipeline input.

## OUTPUTS

This function produces no output. It removes the specified folder and its contents.

## NOTES

- **Private function** — not exported by the module.
- Supports `ShouldProcess` (`-WhatIf` / `-Confirm`) for the top-level removal decision; individual file/folder deletions within are not individually confirmed.
- If the path does not exist, the function returns silently with a debug message.
- Locked files are skipped silently — partial cleanup is preferred over total failure.

Author: Chris Taylor

## RELATED LINKS

[Uninstall-CWAA](../ConnectWiseAutomateAgent/Uninstall-CWAA.md)
