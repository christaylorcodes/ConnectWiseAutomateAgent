---
external help file:
Module Name: ConnectWiseAutomateAgent
online version:
schema: 2.0.0
---

# Clear-CWAAAgentFolder

## SYNOPSIS
Removes an agent folder, renaming it out of the way if it cannot be deleted.

## SYNTAX

```
Clear-CWAAAgentFolder -Path <String> [-WhatIf] [-Confirm] [<CommonParameters>]
```

## DESCRIPTION
Clear-CWAAAgentFolder is a private helper used by `Uninstall-CWAA` for the agent install folder (`C:\Windows\LTSVC`) and the update staging folder (`C:\Windows\Temp\_ltupdate`).

Removal never follows junctions or symbolic links (see `Remove-CWAAFolderRecursive`), so a link planted in `C:\Windows\Temp` cannot steer an elevated delete elsewhere.

1. Removes sibling folders left by an earlier run. Only names matching `<name>.old-<14 digits>` exactly are touched.
2. Calls `Remove-CWAAFolderRecursive` on the folder. If the folder is still there, waits 2 seconds and calls it once more.
3. If the folder still exists, renames it to `<name>.old-<yyyyMMddHHmmss>` in the same parent folder, writes a warning, and logs Event 1013.

Windows can refuse to delete a folder ("The directory is not empty") while something still holds a handle in it, even when the folder looks empty. Waiting does not help; a reboot does. The rename is still allowed, and it frees the original path so a new install can proceed straight away. `Uninstall-CWAA` removes renamed folders on a later run, normally after a reboot has released them.

The single short retry covers a brief hold, such as antivirus scanning a file. A handle that outlasts it is in practice not released until a reboot.

Before renaming, the helper checks `PendingFileRenameOperations` and `PendingFileRenameOperations2` (file operations Windows has scheduled for the next reboot). If any entry points under the folder, with or without a prefix such as `!` or `*1`, it does not rename and writes a warning instead: the entries are stored by path, so after a rename they would act on the new install's files. The reboot that runs them clears the folder anyway.

Under `-WhatIf` no rename is attempted, because nothing was deleted.

A skipped or failed rename is reported as a warning and never thrown. The caller's remnant check then reports the folder as still present.

## EXAMPLES

### Example 1
```powershell
# Called internally by Uninstall-CWAA after services are removed.
$result = Clear-CWAAAgentFolder -Path "$env:windir\LTSVC"
if ($result.RenamedTo) { "Renamed to $($result.RenamedTo)" }
```

## PARAMETERS

### -Path
The full path to the folder to remove. If the path does not exist, the function does nothing and reports `Removed = $true`.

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

An object with these properties:

- `Path`: the folder that was processed.
- `Removed`: `$true` when the folder is gone without a rename.
- `RenamedTo`: the full path of the renamed folder, or `$null`.

## NOTES

- **Private function**, not exported by the module.
- Deployment tier: runs on PowerShell 2.0 / .NET 3.5.
- Event 1013 (Warning) is written when a folder is renamed.

Author: Chris Taylor

## RELATED LINKS

[Uninstall-CWAA](../ConnectWiseAutomateAgent/Uninstall-CWAA.md)

[Remove-CWAAFolderRecursive](Remove-CWAAFolderRecursive.md)
