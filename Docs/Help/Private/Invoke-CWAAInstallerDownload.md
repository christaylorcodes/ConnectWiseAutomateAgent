---
external help file:
Module Name: ConnectWiseAutomateAgent
online version:
schema: 2.0.0
---

# Invoke-CWAAInstallerDownload

## SYNOPSIS
Downloads an agent installer file, retrying when the server returns an empty or incomplete file.

## SYNTAX

```
Invoke-CWAAInstallerDownload -Url <String> -Path <String> [-FileName <String>] [-MinimumSizeKB <Int32>]
 [-MaxAttempts <Int32>] [-RetryDelaySeconds <Int32>] [<CommonParameters>]
```

## DESCRIPTION
Invoke-CWAAInstallerDownload is a private helper that downloads `-Url` to `-Path` with the module's shared WebClient (`$Script:LTServiceNetWebClient`) and checks the file with `Test-CWAADownloadIntegrity`.

Agents have occasionally received an empty file (a 0 KB `Agent_Install.zip`) from a server that served the same installer to other agents in the same run, and succeeded on a later run. The helper retries such a download, and a download that throws, before the install is abandoned. Each failed attempt writes a warning.

The helper never throws. `Install-CWAA` uses the return value to write its own error and Event 1002, so its End block and cleanup still run.

## EXAMPLES

### Example 1
```powershell
# Called internally by Install-CWAA.
if (-not (Invoke-CWAAInstallerDownload -Url $installer -Path "$env:windir\Temp\LabTech\Installer\Agent_Install.zip" -FileName 'Agent_Install.zip')) {
    Write-Error 'Could not download a complete Agent_Install.zip'
}
```

Downloads the installer, retrying up to 3 times, 5 seconds apart.

## PARAMETERS

### -Url
The installer URL to download.

```yaml
Type: String
Required: True
Position: Named
Default value: None
```

### -Path
Local path to save the file to.

```yaml
Type: String
Required: True
Position: Named
Default value: None
```

### -FileName
Display name used in messages. Defaults to the leaf of `-Path`.

```yaml
Type: String
Required: False
Position: Named
Default value: (extracted from Path)
```

### -MinimumSizeKB
Minimum expected size, passed to `Test-CWAADownloadIntegrity`.

```yaml
Type: Int32
Required: False
Position: Named
Default value: 1234
```

### -MaxAttempts
Maximum number of download attempts (1-10).

```yaml
Type: Int32
Required: False
Position: Named
Default value: 3
```

### -RetryDelaySeconds
Seconds to wait between attempts.

```yaml
Type: Int32
Required: False
Position: Named
Default value: 5
```

### CommonParameters
This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable, -InformationAction, -InformationVariable, -OutVariable, -OutBuffer, -PipelineVariable, -Verbose, -WarningAction, and -WarningVariable. For more information, see [about_CommonParameters](http://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

This function does not accept pipeline input.

## OUTPUTS

### Boolean
Returns `$true` when a file that passes the integrity check is in place. Returns `$false` when no attempt produced a complete file; undersized files are removed.

## NOTES

- **Private function** — not exported by the module.
- PowerShell 2.0 safe (deployment tier).

Author: Chris Taylor

## RELATED LINKS

[Install-CWAA](../ConnectWiseAutomateAgent/Install-CWAA.md)

[Test-CWAADownloadIntegrity](Test-CWAADownloadIntegrity.md)
