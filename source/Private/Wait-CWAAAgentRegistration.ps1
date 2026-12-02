function Wait-CWAAAgentRegistration {
    <#
    .SYNOPSIS
        Waits for a newly installed agent to get an ID, and handles a sign-up blocked by an empty MAC address.
    .DESCRIPTION
        Polls the agent ID every 5 seconds for up to $Script:CWAARegistrationTimeoutSec. Stops
        early when Test-CWAAEmptyMacSignup reports that the sign-up failed because a network
        adapter with no MAC address holds the preferred route: that sign-up never succeeds on
        its own.

        When that happens:
          - With -DisableMacLessAdapters, runs Repair-CWAAEmptyMac with the time left in the
            registration window (at least 180 seconds).
          - Without it, writes Event 1003 and returns a message that names the adapter.

        Returns that message, for Install-CWAA to write as its error in place of the generic
        "failed to register" one; otherwise returns nothing. The caller reads the agent ID
        itself afterwards.
    .PARAMETER DisableMacLessAdapters
        Run Repair-CWAAEmptyMac when the sign-up is blocked by an adapter with no MAC address.
    .NOTES
        Author: Chris Taylor
        Private function - not exported.
    .LINK
        https://github.com/christaylorcodes/ConnectWiseAutomateAgent
    #>
    [CmdletBinding()]
    Param(
        [switch]$DisableMacLessAdapters
    )

    Begin {
        Write-Debug "Starting $($MyInvocation.InvocationName)"
    }

    Process {
        $registrationStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        # A hashtable, because the condition runs in Wait-CWAACondition's scope and an
        # assignment there would not reach this one
        $registrationState = @{ EmptyMacSignup = $Null }
        $Null = Wait-CWAACondition -Condition {
            $agentId = Get-CWAAInfo -EA 0 -Verbose:$False -WhatIf:$False -Confirm:$False -Debug:$False | Select-Object -Expand 'ID' -EA 0
            if ($agentId -ge 1) { return $True }
            $signupCheck = Test-CWAAEmptyMacSignup -ErrorAction SilentlyContinue
            if ($signupCheck -and $signupCheck.IsEmptyMacSignup) {
                $registrationState.EmptyMacSignup = $signupCheck
                return $True
            }
            $False
        } -TimeoutSeconds $Script:CWAARegistrationTimeoutSec -IntervalSeconds 5 -Activity 'Agent registration'

        $emptyMacSignup = $registrationState.EmptyMacSignup
        if (-not $emptyMacSignup) { return }

        if ($DisableMacLessAdapters) {
            # Stay inside the registration window, but leave time for one sign-up
            $repairTimeoutSeconds = [Math]::Max(180, $Script:CWAARegistrationTimeoutSec - [int]$registrationStopwatch.Elapsed.TotalSeconds)
            Write-Verbose "$($emptyMacSignup.Reason) Disabling it until the agent signs up."
            # Continue: its errors are reported, and Install-CWAA goes on to report the outcome
            $Null = Repair-CWAAEmptyMac -TimeoutSeconds $repairTimeoutSeconds -Confirm:$False -ErrorAction Continue
            return
        }

        $emptyMacMessage = "The agent cannot sign up. $($emptyMacSignup.Reason) Disconnect the VPN, or run Repair-CWAAEmptyMac, or install again with -DisableMacLessAdapters."
        Write-CWAAEventLog -EventId 1003 -EntryType Warning -Message $emptyMacMessage
        return $emptyMacMessage
    }

    End {
        Write-Debug "Exiting $($MyInvocation.InvocationName)"
    }
}
