function Test-CWAAEmptyMacSignup {
    <#
    .SYNOPSIS
        Tests whether the agent cannot sign up because a network adapter with no MAC address holds the preferred route.
    .DESCRIPTION
        When the preferred route goes through an adapter with no MAC address (WireGuard VPN
        adapters such as NordLynx), LTService records an empty MAC and the Automate server
        rejects every sign-up ("Empty MAC Blacklisted").

        A blank MAC value in the registry does not show this on its own: a registered agent can
        record a blank MAC too. IsEmptyMacSignup is $true only when all of these hold:
          1. The agent has no ID.
          2. LTErrors.txt has a "Failed Signup" entry written since LTService last started.
          3. A connected adapter with no MAC address holds the preferred default route.
        CanWorkAround is $true when, in addition:
          4. Another connected adapter that has a MAC address also has a default route, so the
             computer stays online if the adapter in 3 is disabled.

        Checks are run in that order and stop at the first that fails, so the WMI queries only
        run once a sign-up has failed.

        Returns an object with IsEmptyMacSignup, CanWorkAround, AgentId, FailedSignupTime,
        PreferredAdapter, FallbackAdapter (adapter objects from Get-CWAAConnectedAdapter) and
        Reason (the first check that failed, or a description of the problem).
    .NOTES
        Author: Chris Taylor
        Private function - not exported.
    .LINK
        https://github.com/christaylorcodes/ConnectWiseAutomateAgent
    #>
    [CmdletBinding()]
    Param()

    Begin {
        Write-Debug "Starting $($MyInvocation.InvocationName)"
    }

    Process {
        $result = New-Object PSObject -Property @{
            IsEmptyMacSignup = $False
            CanWorkAround    = $False
            AgentId          = $Null
            FailedSignupTime = $Null
            PreferredAdapter = $Null
            FallbackAdapter  = $Null
            Reason           = ''
        }

        # 1. The agent has no ID
        $agentInfo = Get-CWAAInfo -EA 0 -Verbose:$False -WhatIf:$False -Confirm:$False -Debug:$False
        $agentId = $agentInfo | Select-Object -Expand 'ID' -EA 0
        $result.AgentId = $agentId
        if ($agentId -ge 1) {
            $result.Reason = "The agent is registered with ID $agentId."
            return $result
        }

        # 2. A "Failed Signup" entry since LTService started
        $serviceStartTime = $Null
        Try {
            $serviceProcessId = Get-CWAAWmiObject -Query "SELECT ProcessId FROM Win32_Service WHERE Name='LTService'" | Select-Object -Expand 'ProcessId' -EA 0
            if ($serviceProcessId -gt 0) {
                $serviceStartTime = Get-Process -Id $serviceProcessId -ErrorAction Stop | Select-Object -Expand 'StartTime' -EA 0
            }
        }
        Catch {
            Write-Debug "Unable to read the LTService start time: $($_.Exception.Message)"
        }
        if (-not $serviceStartTime) {
            $result.Reason = 'LTService is not running.'
            return $result
        }

        $basePath = $agentInfo | Select-Object -Expand 'BasePath' -EA 0
        if (-not $basePath) { $basePath = $Script:CWAAInstallPath }
        $errorLogPath = Join-Path $basePath 'LTErrors.txt'
        $errorLogFile = Get-Item -LiteralPath $errorLogPath -ErrorAction SilentlyContinue
        if (-not $errorLogFile -or $errorLogFile.LastWriteTime -lt $serviceStartTime) {
            $result.Reason = 'No sign-up failure has been logged since LTService started.'
            return $result
        }

        # Entries look like "LTService  v260.246<tab> - 12/1/2026 2:26:48 PM<tab> - Message:::".
        # The agent writes the timestamp in the system culture, so parse with that first.
        $signupEntries = @((Get-Content -LiteralPath $errorLogPath -ErrorAction SilentlyContinue) -join ' ' -split ':::' |
            Where-Object { $_ -match 'Sign\s?up' })
        $lastSignupEntry = $signupEntries | Select-Object -Last 1
        if (-not $lastSignupEntry -or $lastSignupEntry -notmatch 'Failed Sign\s?up') {
            $result.Reason = 'No sign-up failure has been logged since LTService started.'
            return $result
        }
        $failedSignupTime = $Null
        $entryFields = $lastSignupEntry -split "`t"
        if ($entryFields.Count -ge 2) {
            $timestampText = $entryFields[1] -replace '^\s*-\s*', ''
            $parsedTime = [datetime]::MinValue
            foreach ($culture in @([System.Globalization.CultureInfo]::CurrentCulture, [System.Globalization.CultureInfo]::InvariantCulture)) {
                if ([datetime]::TryParse($timestampText.Trim(), $culture, [System.Globalization.DateTimeStyles]::None, [ref]$parsedTime)) {
                    $failedSignupTime = $parsedTime
                    break
                }
            }
        }
        # With no readable timestamp, the newest sign-up entry being a failure written since the
        # service started (checked through the file's write time above) is the evidence.
        if ($failedSignupTime -and $failedSignupTime -lt $serviceStartTime.AddSeconds(-1)) {
            $result.Reason = 'No sign-up failure has been logged since LTService started.'
            return $result
        }
        $result.FailedSignupTime = $failedSignupTime

        # 3. A connected adapter with no MAC holds the preferred default route
        $routedAdapters = @(Get-CWAAConnectedAdapter | Where-Object { $Null -ne $_.DefaultRouteMetric -or $_.SplitDefaultRoute })
        $splitRouteAdapters = @($routedAdapters | Where-Object { $_.SplitDefaultRoute })
        $routeCandidates = if ($splitRouteAdapters.Count -gt 0) { $splitRouteAdapters } else { $routedAdapters }
        $preferredAdapter = $routeCandidates | Sort-Object -Property 'DefaultRouteMetric' | Select-Object -First 1
        if (-not $preferredAdapter -or $preferredAdapter.HasMac) {
            $result.Reason = 'Sign-up failed, but the preferred route is not through an adapter without a MAC address.'
            return $result
        }
        $result.PreferredAdapter = $preferredAdapter
        $result.IsEmptyMacSignup = $True
        $result.Reason = "Network adapter '$($preferredAdapter.Name)' has no MAC address and holds the preferred route, so the agent reports an empty MAC and Automate rejects its sign-up."

        # 4. Another adapter with a MAC has a default route
        $fallbackAdapter = $routedAdapters | Where-Object { $_.HasMac -and $Null -ne $_.DefaultRouteMetric } |
            Sort-Object -Property 'DefaultRouteMetric' | Select-Object -First 1
        if ($fallbackAdapter) {
            $result.FallbackAdapter = $fallbackAdapter
            $result.CanWorkAround = $True
        }
        else {
            $result.Reason += ' No other adapter with a MAC address has a default route, so disabling it would leave the computer offline.'
        }
        return $result
    }

    End {
        Write-Debug "Exiting $($MyInvocation.InvocationName)"
    }
}
