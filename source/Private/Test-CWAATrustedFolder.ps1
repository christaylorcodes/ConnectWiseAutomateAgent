function Test-CWAATrustedFolder {
    <#
    .SYNOPSIS
        Checks that a folder is safe to delete or rename with elevated rights.
    .DESCRIPTION
        Private helper used before the agent cleanup acts on a folder. Returns $true only
        when the folder:
          - is not a reparse point (junction or symbolic link), and
          - is owned by SYSTEM (S-1-5-18) or the Administrators group (S-1-5-32-544).

        Standard users can create folders in C:\Windows\Temp. Without this check, a user
        could plant a folder or junction with a name the cleanup matches (for example
        _ltupdate.old-<timestamp>) and have an elevated uninstall delete files through it.
        Folders created by the agent installer are owned by SYSTEM or Administrators.

        The owner is compared by SID, so the check works on non-English Windows.
        Any error reading the folder or its ACL returns $false.
    .PARAMETER Path
        The folder to check.
    .NOTES
        Author: Chris Taylor
        Private function - not exported.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    Param(
        [Parameter(Mandatory = $True)]
        [string]$Path
    )

    Try {
        $folder = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        if (-not $folder.PSIsContainer) {
            Write-Debug "'$Path' is not a folder."
            return $False
        }
        if ($folder.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            Write-Debug "'$Path' is a reparse point (junction or symbolic link)."
            return $False
        }
        $ownerSid = (Get-Acl -LiteralPath $Path -ErrorAction Stop).GetOwner([System.Security.Principal.SecurityIdentifier]).Value
        if (@('S-1-5-18', 'S-1-5-32-544') -contains $ownerSid) {
            return $True
        }
        Write-Debug "'$Path' is owned by $ownerSid, not SYSTEM or Administrators."
        return $False
    }
    Catch {
        Write-Debug "Could not check '$Path': $($_.Exception.Message)"
        return $False
    }
}
