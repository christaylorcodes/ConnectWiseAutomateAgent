function Invoke-CWAAInstallerDownload {
    <#
    .SYNOPSIS
        Downloads an agent installer file, retrying when the server returns an empty or incomplete file.
    .DESCRIPTION
        Private helper that downloads Url to Path with the module's shared WebClient
        ($Script:LTServiceNetWebClient) and checks the result with Test-CWAADownloadIntegrity.
        Agents have occasionally received an empty file (a 0 KB Agent_Install.zip) from a
        server that served the same installer to other agents in the same run, so a short
        retry gives a transient failure another chance before the install is abandoned.

        Returns $true when a file that passes the integrity check is in place. Returns $false
        when no attempt produced a complete file, whether the download threw or was too small;
        each failed attempt writes a warning. It never throws, so the caller's error handling
        and End block still run.
    .PARAMETER Url
        The installer URL to download.
    .PARAMETER Path
        Local path to save the file to.
    .PARAMETER FileName
        Display name used in messages. Defaults to the leaf of Path.
    .PARAMETER MinimumSizeKB
        Minimum expected size, passed to Test-CWAADownloadIntegrity. Defaults to 1234 KB.
    .PARAMETER MaxAttempts
        Maximum number of download attempts. Defaults to 3.
    .PARAMETER RetryDelaySeconds
        Seconds to wait between attempts. Defaults to 5.
    .NOTES
        Version: 1.0.0
        Author: Chris Taylor
        Private function - not exported.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    Param(
        [Parameter(Mandatory = $True)]
        [string]$Url,

        [Parameter(Mandatory = $True)]
        [string]$Path,

        [Parameter()]
        [string]$FileName,

        [Parameter()]
        [int]$MinimumSizeKB = 1234,

        [Parameter()]
        [ValidateRange(1, 10)]
        [int]$MaxAttempts = 3,

        [Parameter()]
        [int]$RetryDelaySeconds = 5
    )

    Begin {
        Write-Debug "Starting $($MyInvocation.InvocationName)"
        if (-not $FileName) { $FileName = Split-Path $Path -Leaf }
    }

    Process {
        for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
            if ($attempt -gt 1) {
                Write-Verbose "Retrying $FileName download (attempt $attempt of $MaxAttempts) in $RetryDelaySeconds seconds."
                Start-Sleep -Seconds $RetryDelaySeconds
            }
            Try {
                $Script:LTServiceNetWebClient.DownloadFile($Url, $Path)
            }
            Catch {
                Write-Warning "Downloading $FileName failed (attempt $attempt of $MaxAttempts): $($_.Exception.Message)"
                continue
            }
            if (Test-CWAADownloadIntegrity -FilePath $Path -FileName $FileName -MinimumSizeKB $MinimumSizeKB) {
                return $true
            }
        }

        return $false
    }

    End {
        Write-Debug "Exiting $($MyInvocation.InvocationName)"
    }
}
