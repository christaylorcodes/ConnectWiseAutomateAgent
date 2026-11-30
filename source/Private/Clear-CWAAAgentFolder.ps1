function Clear-CWAAAgentFolder {
    <#
    .SYNOPSIS
        Removes an agent folder, renaming it out of the way if it cannot be deleted.
    .DESCRIPTION
        Private helper used by Uninstall-CWAA for the agent install folder (LTSVC) and the
        update staging folder (_ltupdate).

        Every folder is checked with Test-CWAATrustedFolder first and left alone (with a
        warning) if it is a junction or link, or not owned by SYSTEM or Administrators.
        Standard users can create folders in C:\Windows\Temp, so this stops a planted folder
        from steering an elevated delete.

        First removes sibling folders left by an earlier run ('<name>.old-<14 digits>' exactly).
        Then calls Remove-CWAAFolderRecursive once. If the folder still exists afterwards, it is
        renamed to '<name>.old-<yyyyMMddHHmmss>' in the same parent folder. Windows can
        refuse to delete a folder ("The directory is not empty") while something still
        holds a handle in it, and waiting does not help until a reboot. It still allows the
        rename, which frees the original path so a new install can proceed.

        The renamed folder is removed by a later run, normally after a reboot has released
        the handle. Under -WhatIf no rename is attempted.

        The folder is not renamed when Windows has file operations scheduled under it for the
        next reboot (PendingFileRenameOperations). Those entries are stored by path, so after a
        rename they would act on the new install's files. A warning is written instead, and the
        reboot that runs them clears the folder.

        A skipped or failed rename is reported as a warning, never thrown. The caller's remnant
        check then reports the folder as still present.
    .PARAMETER Path
        The folder to remove.
    .OUTPUTS
        An object with Path, Removed (the folder is gone and was not renamed) and RenamedTo
        (the new full path, or $null).
    .NOTES
        Author: Chris Taylor
        Private function - not exported.
    #>
    [CmdletBinding(SupportsShouldProcess = $True)]
    Param(
        [Parameter(Mandatory = $True)]
        [string]$Path
    )

    Write-Debug "Starting $($MyInvocation.InvocationName)"

    $removed = $True
    $renamedTo = $Null
    $folderName = Split-Path -Path $Path -Leaf
    $parentPath = Split-Path -Path $Path -Parent

    # Remove folders renamed out of the way by an earlier run (usually unlocked after a reboot).
    # Only exact '<name>.old-<14 digits>' sibling folders are touched.
    $renamedFolderPattern = '^' + [Regex]::Escape($folderName) + '\.old-\d{14}$'
    Get-ChildItem -LiteralPath $parentPath -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.PSIsContainer -and $_.Name -match $renamedFolderPattern } |
        ForEach-Object {
            # Standard users can create folders in Windows\Temp: never delete through a planted folder or junction
            if (Test-CWAATrustedFolder -Path $_.FullName) {
                Write-Verbose "Removing folder left by an earlier uninstall: $($_.FullName)"
                Remove-CWAAFolderRecursive -Path $_.FullName
            }
            else {
                Write-Warning "Skipped '$($_.FullName)': it is a junction or link, or not owned by SYSTEM or Administrators."
            }
        }

    if ((Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue) -and -not (Test-CWAATrustedFolder -Path $Path)) {
        Write-Warning "Did not delete or rename '$Path': it is a junction or link, or not owned by SYSTEM or Administrators. Check and remove it by hand."
        $removed = $False
    }
    elseif (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue) {
        Remove-CWAAFolderRecursive -Path $Path

        if (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue) {
            $removed = $False
            $newName = "$folderName.old-$(Get-Date -Format 'yyyyMMddHHmmss')"
            if ($WhatIfPreference -eq $True) {
                # Nothing is deleted under -WhatIf, so the folder always survives; do not suggest a rename.
                Write-Debug "WhatIf: skipping rename check for '$Path'."
            }
            else {
                # Operations Windows has scheduled for the next reboot (MoveFileEx delay-until-reboot) are
                # stored by path. After a rename they would act on the new install's files, so do not rename;
                # the reboot that runs them is what clears this folder anyway.
                $pendingOperations = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name 'PendingFileRenameOperations' -ErrorAction SilentlyContinue) |
                    Select-Object -ExpandProperty 'PendingFileRenameOperations' -ErrorAction SilentlyContinue
                $pathPattern = '^!?(\\\?\?\\)?' + [Regex]::Escape($Path.TrimEnd('\')) + '(\\|$)'
                $pendingForPath = @($pendingOperations | Where-Object { $_ -and $_ -match $pathPattern })

                if ($pendingForPath.Count -gt 0) {
                    Write-Warning "Could not delete '$Path' and did not rename it: Windows has $($pendingForPath.Count) file operation(s) scheduled under it for the next reboot, which would act on a new install's files. Reboot, then retry. Pending: $($pendingForPath -join '; ')"
                }
                elseif ($PSCmdlet.ShouldProcess($Path, "Rename locked folder to $newName")) {
                    Try {
                        # -Path, not -LiteralPath: Rename-Item has no -LiteralPath on PowerShell 2.0
                        Rename-Item -Path $Path -NewName $newName -Force -ErrorAction Stop -Confirm:$False -WhatIf:$False
                        $renamedTo = Join-Path $parentPath $newName
                        $renameMessage = "Could not delete '$Path'; renamed it to '$renamedTo' so a new install can use the original path. The next uninstall removes it once a reboot has released it, or delete it by hand after a reboot."
                        Write-Warning $renameMessage
                        Write-CWAAEventLog -EventId 1013 -EntryType Warning -Message $renameMessage
                    }
                    Catch {
                        Write-Warning "Could not delete or rename '$Path'. A reboot is needed before reinstalling. Error: $($_.Exception.Message)"
                    }
                }
            }
        }
    }

    Write-Debug "Exiting $($MyInvocation.InvocationName)"
    New-Object PSObject -Property @{
        Path      = $Path
        Removed   = $removed
        RenamedTo = $renamedTo
    }
}
