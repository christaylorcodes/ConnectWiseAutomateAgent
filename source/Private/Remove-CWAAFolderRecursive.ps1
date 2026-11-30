function Remove-CWAAFolderRecursive {
    <#
    .SYNOPSIS
        Performs depth-first removal of a folder and all its contents, without following links.
    .DESCRIPTION
        Private helper that removes a folder depth-first: the contents of each subfolder are
        removed before the subfolder itself, and the root folder last. This removes as much as
        possible even when some files are locked by running processes, which is common during
        agent uninstall/update operations.

        The tree is walked with .NET directly, not with Get-ChildItem -Recurse or
        Remove-Item -Recurse, so that junctions and symbolic links are never followed. A link
        found anywhere in the tree (including the root) is removed as a link: the link itself
        is deleted and its target is left untouched. This matters because the module runs
        elevated and some agent folders (for example C:\Windows\Temp\_ltupdate) can inherit
        permissions that let standard users create entries inside them.

        A directory (the root included) is only walked when, checked immediately before
        descending, it is not a reparse point and is owned by SYSTEM or Administrators
        (Test-CWAATrustedFolder). Standard users cannot delete or rename entries they do not
        own, so they cannot swap such a directory for a junction between the check and the
        walk. A directory that fails the check is only deleted as a single entry (which
        succeeds only when it is empty), so its contents are left in place.

        Read-only attributes are cleared before deleting. All removal is best effort: an item
        that cannot be deleted is skipped and logged to the debug stream.

        The caller's $WhatIfPreference and $ConfirmPreference propagate automatically
        through PowerShell's preference variable mechanism.
    .NOTES
        Version: 2.1.0
        Author: Chris Taylor
        Private function - not exported.
    #>
    [CmdletBinding(SupportsShouldProcess = $True)]
    Param(
        [Parameter(Mandatory = $True)]
        [string]$Path,
        [switch]$ShowProgress
    )

    Begin {
        Write-Debug "Starting $($MyInvocation.InvocationName)"

        $reparsePoint = [System.IO.FileAttributes]::ReparsePoint

        # Deletes one entry without following it. A directory link is removed with the
        # non-recursive Directory.Delete, which deletes the link, not the target's contents.
        $removeEntry = {
            Param($Entry)
            Try {
                if ($Entry -is [System.IO.DirectoryInfo]) {
                    if ($Entry.Attributes -band $reparsePoint) {
                        [System.IO.Directory]::Delete($Entry.FullName)
                        return
                    }
                    if ($Entry.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
                        $Entry.Attributes = $Entry.Attributes -bxor [System.IO.FileAttributes]::ReadOnly
                    }
                    [System.IO.Directory]::Delete($Entry.FullName)
                }
                else {
                    $Entry.Attributes = [System.IO.FileAttributes]::Normal
                    $Entry.Delete()
                }
            }
            Catch {
                Write-Debug "Could not remove '$($Entry.FullName)': $($_.Exception.Message)"
            }
        }

        # Decides, immediately before descending, whether a directory may be walked. It must not be a
        # reparse point (fresh attributes, not the cached listing) and must be owned by SYSTEM or
        # Administrators. Standard users cannot delete or rename entries they do not own, so they
        # cannot swap such a directory for a junction between this check and the walk. Directories
        # that fail are only ever deleted as a single (empty) entry, never walked.
        $canDescend = {
            Param([System.IO.DirectoryInfo]$Directory)
            Try { $Directory.Refresh() } Catch { return $False }
            if ($Directory.Attributes -band $reparsePoint) { return $False }
            if (-not (Test-CWAATrustedFolder -Path $Directory.FullName)) {
                Write-Debug "Not descending into '$($Directory.FullName)': not owned by SYSTEM or Administrators."
                return $False
            }
            return $True
        }

        # Depth-first walk that only descends into directories $canDescend allows.
        $removeFolderContent = {
            Param([System.IO.DirectoryInfo]$Directory)
            $children = @()
            Try { $children = @($Directory.GetFileSystemInfos()) }
            Catch { Write-Debug "Could not list '$($Directory.FullName)': $($_.Exception.Message)" }
            $children | ForEach-Object {
                if (($_ -is [System.IO.DirectoryInfo]) -and (& $canDescend $_)) {
                    & $removeFolderContent $_
                }
                & $removeEntry $_
            }
        }
    }

    Process {
        if (-not (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue)) {
            Write-Debug "Path '$Path' does not exist. Nothing to remove."
            return
        }

        if ($PSCmdlet.ShouldProcess($Path, 'Remove Folder')) {
            Write-Debug "Removing Folder: $Path"
            $folderProgressId = 10
            $folderProgressActivity = "Removing folder: $Path"
            Try {
                if ($ShowProgress) { Write-Progress -Id $folderProgressId -Activity $folderProgressActivity -Status 'Removing contents' -PercentComplete 50 }
                $root = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
                if ($root -is [System.IO.DirectoryInfo]) {
                    if (& $canDescend $root) {
                        & $removeFolderContent $root
                    }
                    & $removeEntry $root
                }
                else {
                    Write-Debug "'$Path' is not a folder. Nothing removed."
                }
            }
            Catch {
                Write-Debug "Error removing folder '$Path': $($_.Exception.Message)"
            }
            finally {
                if ($ShowProgress) { Write-Progress -Id $folderProgressId -Activity $folderProgressActivity -Completed }
            }
        }
    }

    End {
        Write-Debug "Exiting $($MyInvocation.InvocationName)"
    }
}
