function Invoke-CWAAMsiInstaller {
    <#
    .SYNOPSIS
        Executes the Automate agent MSI installer with retry logic.
    .DESCRIPTION
        Launches msiexec.exe with the provided arguments, then polls for the LTService
        service for up to RetryDelaySeconds, because the service often registers a few
        seconds after msiexec returns. Only when the poll times out is the attempt counted
        as failed and msiexec run again, up to MaxAttempts. The msiexec exit code is
        included in retry warnings and in the final error, along with the MSI log path
        when LogPath is given. Redacts server passwords from verbose output.
    .PARAMETER InstallerArguments
        The full argument string to pass to msiexec.exe (e.g., '/i "path\Agent_Install.msi" SERVERADDRESS=... /qn').
    .PARAMETER LogPath
        Path of the MSI log written by the installer. Included in the error when the install fails.
    .PARAMETER MaxAttempts
        Maximum number of install attempts before giving up. Defaults to $Script:CWAAInstallMaxAttempts.
    .PARAMETER RetryDelaySeconds
        Seconds to poll for the LTService service after each msiexec run. Defaults to $Script:CWAAInstallRetryDelaySeconds.
    .NOTES
        Version: 1.1.0
        Author: Chris Taylor
        Private function - not exported.
    .LINK
        https://github.com/christaylorcodes/ConnectWiseAutomateAgent
    #>
    [CmdletBinding(SupportsShouldProcess = $True)]
    [OutputType([bool])]
    Param(
        [Parameter(Mandatory = $True)]
        [string]$InstallerArguments,

        [Parameter()]
        [string]$LogPath,

        [Parameter()]
        [int]$MaxAttempts = $Script:CWAAInstallMaxAttempts,

        [Parameter()]
        [int]$RetryDelaySeconds = $Script:CWAAInstallRetryDelaySeconds
    )

    Begin {
        Write-Debug "Starting $($MyInvocation.InvocationName)"

        # Common Windows Installer exit codes, so a failure explains itself in the script output.
        $msiExitCodeText = @{
            1603 = 'fatal error during installation'
            1618 = 'another installation is already in progress'
            1619 = 'the installer package could not be opened'
            1625 = 'installation is prohibited by system policy'
            1641 = 'a restart was started'
            3010 = 'a restart is required'
        }
        $formatExitCode = {
            param($code)
            if ($null -eq $code) { return 'unknown' }
            if ($msiExitCodeText.ContainsKey([int]$code)) { return "$code, $($msiExitCodeText[[int]$code])" }
            return "$code"
        }
    }

    Process {
        if (-not $PSCmdlet.ShouldProcess("msiexec.exe $InstallerArguments", 'Execute Install')) {
            return $true
        }
        if ($RetryDelaySeconds -lt 1) { $RetryDelaySeconds = 1 }

        $installAttempt = 0
        $exitCode = $null
        $serviceInstalled = $false
        Do {
            if ($installAttempt -gt 0) {
                Write-Warning "Service Failed to Install (msiexec exit code $(& $formatExitCode $exitCode)). Retrying." -WarningAction 'Continue'
            }
            $installAttempt++

            if (-not (Get-Service 'LTService' -EA 0)) {
                $redactedArguments = $InstallerArguments -replace 'SERVERPASS="[^"]*"', 'SERVERPASS="REDACTED"'
                Write-Verbose "Launching Installation Process: msiexec.exe $redactedArguments"
                $msiProcess = Start-Process -Wait -PassThru -FilePath "${env:windir}\system32\msiexec.exe" -ArgumentList $InstallerArguments -WorkingDirectory $env:TEMP
                $exitCode = $null
                if ($msiProcess) { $exitCode = $msiProcess.ExitCode }
                Write-Verbose "msiexec.exe exited with code $(& $formatExitCode $exitCode)."
            }

            # The service often registers a few seconds after msiexec returns; poll before counting a failure.
            $serviceInstalled = [bool](Wait-CWAACondition -Condition {
                    [bool](Get-Service 'LTService' -EA 0)
                } -TimeoutSeconds $RetryDelaySeconds -IntervalSeconds ([Math]::Min(5, $RetryDelaySeconds)) -Activity 'LTService registration after msiexec')
        } Until ($installAttempt -ge $MaxAttempts -or $serviceInstalled)

        if (-not $serviceInstalled) {
            $errorMessage = "LTService was not installed. Installation failed after $MaxAttempts attempts. Last msiexec exit code: $(& $formatExitCode $exitCode)."
            if ($LogPath) { $errorMessage += " Check the MSI log: $LogPath" }
            Write-Error $errorMessage
            return $false
        }

        return $true
    }

    End {
        Write-Debug "Exiting $($MyInvocation.InvocationName)"
    }
}
