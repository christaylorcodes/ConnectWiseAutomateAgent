#Requires -Module Pester

<#
.SYNOPSIS
    Mocked behavioral tests for service operation functions.

.DESCRIPTION
    Tests Get-CWAAProxy, Restart-CWAA, Stop-CWAA, Start-CWAA, Reset-CWAA,
    Redo-CWAA and Repair-CWAAEmptyMac using Pester mocks.

    Supports dual-mode testing via $env:CWAA_TEST_LOAD_METHOD.

.NOTES
    Run with:
        Invoke-Pester Tests\ConnectWiseAutomateAgent.Mocked.ServiceOps.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:BootstrapResult = & "$PSScriptRoot\TestBootstrap.ps1"
}

AfterAll {
    Get-Module 'ConnectWiseAutomateAgent' -ErrorAction SilentlyContinue | Remove-Module -Force
}

# ---

Describe 'Get-CWAAProxy' {

    BeforeEach {
        # Reset module proxy state before each test to prevent cross-test pollution
        $module = Get-Module 'ConnectWiseAutomateAgent'
        & $module {
            $Script:LTProxy.Enabled = $False
            $Script:LTProxy.ProxyServerURL = ''
            $Script:LTProxy.ProxyUsername = ''
            $Script:LTProxy.ProxyPassword = ''
            $Script:LTServiceKeys.ServerPasswordString = ''
            $Script:LTServiceKeys.PasswordString = ''
        }
    }

    It 'returns proxy with Enabled=$false when no agent installed' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { return $null }
            Mock Get-CWAASettings { return $null }
            Get-CWAAProxy
        }
        $result.Enabled | Should -BeFalse
        $result.ProxyServerURL | Should -Be ''
    }

    It 'returns proxy with Enabled=$false when no proxy configured' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo {
                [PSCustomObject]@{ ServerPassword = 'fakeEncoded' }
            }
            Mock ConvertFrom-CWAASecurity { return 'decryptedpwd' }
            Mock Get-CWAASettings {
                [PSCustomObject]@{ ServerAddress = 'automate.example.com' }
            }
            Get-CWAAProxy
        }
        $result.Enabled | Should -BeFalse
    }

    It 'enables proxy when ProxyServerURL matches http pattern' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo {
                [PSCustomObject]@{ ServerPassword = 'fakeEncoded' }
            }
            Mock ConvertFrom-CWAASecurity { return 'decryptedpwd' }
            Mock Get-CWAASettings {
                [PSCustomObject]@{ ProxyServerURL = 'http://proxy.example.com:8080' }
            }
            Get-CWAAProxy
        }
        $result.Enabled | Should -BeTrue
        $result.ProxyServerURL | Should -Be 'http://proxy.example.com:8080'
    }

    It 'decodes proxy username and password via ConvertFrom-CWAASecurity' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo {
                [PSCustomObject]@{ ServerPassword = 'fakeEncoded'; Password = 'fakeAgentPwd' }
            }
            Mock ConvertFrom-CWAASecurity { return 'decryptedValue' }
            Mock Get-CWAASettings {
                [PSCustomObject]@{
                    ProxyServerURL = 'http://proxy.example.com:8080'
                    ProxyUsername  = 'encryptedUser'
                    ProxyPassword  = 'encryptedPass'
                }
            }
            Get-CWAAProxy

            # ConvertFrom-CWAASecurity should be called for ServerPassword, Password, ProxyUsername, and ProxyPassword
            Should -Invoke ConvertFrom-CWAASecurity -Scope It -Times 4

            # Verify the decryption chain: ServerPassword decoded first, then Password uses it as Key
            Should -Invoke ConvertFrom-CWAASecurity -Scope It -Times 1 -ParameterFilter {
                $InputString -eq 'fakeEncoded'
            }
            Should -Invoke ConvertFrom-CWAASecurity -Scope It -Times 1 -ParameterFilter {
                $InputString -eq 'fakeAgentPwd'
            }
        }
    }

    It 'populates ServerPasswordString in LTServiceKeys' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo {
                [PSCustomObject]@{ ServerPassword = 'fakeEncoded' }
            }
            Mock ConvertFrom-CWAASecurity { return 'theServerPwd' }
            Mock Get-CWAASettings { [PSCustomObject]@{} }

            Get-CWAAProxy

            $Script:LTServiceKeys.ServerPasswordString | Should -Be 'theServerPwd'
        }
    }

    It 'returns the $Script:LTProxy object' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { return $null }
            Mock Get-CWAASettings { return $null }
            Get-CWAAProxy
        }
        $result | Should -Not -BeNullOrEmpty
        $result | Get-Member -Name 'Enabled' | Should -Not -BeNullOrEmpty
        $result | Get-Member -Name 'ProxyServerURL' | Should -Not -BeNullOrEmpty
    }
}

# -----------------------------------------------------------------------------

Describe 'Restart-CWAA' {

    It 'writes error when services are not found' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { return $null }
            $null = Restart-CWAA -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable testErr
            $testErr | Should -Not -BeNullOrEmpty
            "$testErr" | Should -Match 'Services NOT Found'
        }
    }

    It 'calls Stop-CWAA then Start-CWAA on success' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Running' } }
            Mock Stop-CWAA {}
            Mock Start-CWAA {}

            Restart-CWAA -Confirm:$false
        }
        $result | Should -Match 'restarted successfully'
    }

    It 'writes error and stops when Stop-CWAA throws' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Running' } }
            Mock Stop-CWAA { throw 'Stop failed' }
            Mock Start-CWAA {}

            $null = Restart-CWAA -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable testErr
            $testErr | Should -Not -BeNullOrEmpty
            "$testErr" | Should -Match 'error stopping'
            Should -Invoke Start-CWAA -Times 0 -Scope It
        }
    }
}

# -----------------------------------------------------------------------------

Describe 'Stop-CWAA' {

    It 'writes error when services are not found' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { return $null }
            $null = Stop-CWAA -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable testErr
            $testErr | Should -Not -BeNullOrEmpty
            "$testErr" | Should -Match 'Services NOT Found'
        }
    }

    It 'outputs success message when services stop' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Stopped' } }
            Mock Invoke-CWAACommand {}
            Mock Get-Process { @() }
            Mock Stop-Process {}
            Mock Start-Sleep {}

            Stop-CWAA -Confirm:$false
        }
        $result | Should -Match 'stopped successfully'
    }

    It 'sends Kill VNC and Kill Trays commands' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Stopped' } }
            Mock Invoke-CWAACommand {}
            Mock Get-Process { @() }
            Mock Stop-Process {}
            Mock Start-Sleep {}

            Stop-CWAA -Confirm:$false

            Should -Invoke Invoke-CWAACommand -Times 1 -Scope It
        }
    }

    It 'attempts to terminate LabTech processes' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Stopped' } }
            Mock Invoke-CWAACommand {}
            Mock Get-Process { @() }
            Mock Stop-Process {}
            Mock Start-Sleep {}

            Stop-CWAA -Confirm:$false

            Should -Invoke Get-Process -Scope It
        }
    }
}

# -----------------------------------------------------------------------------

Describe 'Start-CWAA' {

    It 'writes error when services are not found' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { return $null }
            Mock Get-Service { return $null }
            $null = Start-CWAA -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable testErr
            $testErr | Should -Not -BeNullOrEmpty
            "$testErr" | Should -Match 'Services NOT Found'
        }
    }

    It 'outputs success when services reach running state' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ TrayPort = '42000' } }
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Running' } }
            Mock Set-Service {}
            Mock Invoke-CWAACommand {}
            Mock Start-Sleep {}
            Mock Stop-Process {}

            Start-CWAA -Confirm:$false
        }
        $result | Should -Match 'started successfully'
    }

    It 'sends Send Status command after successful start' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ TrayPort = '42000' } }
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Running' } }
            Mock Set-Service {}
            Mock Invoke-CWAACommand {}
            Mock Start-Sleep {}
            Mock Stop-Process {}

            Start-CWAA -Confirm:$false

            Should -Invoke Invoke-CWAACommand -Times 1 -Scope It -ParameterFilter { $Command -eq 'Send Status' }
        }
    }

    It 'ensures the WMI dependency service before starting the agent' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ TrayPort = '42000' } }
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Running' } }
            Mock Set-Service {}
            Mock Invoke-CWAACommand {}
            Mock Confirm-CWAADependencyService {}

            Start-CWAA -Confirm:$false

            Should -Invoke Confirm-CWAADependencyService -Times 1 -Scope It
        }
    }
}

# =============================================================================
# Tier 3: Orchestration Logic
# =============================================================================

Describe 'Reset-CWAA' {

    It 'resets all three values when no switches specified' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '100'; LocationID = '1'; MAC = 'AA:BB:CC' } }
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Running' } }
            Mock Stop-CWAA {}
            Mock Start-CWAA {}
            Mock Remove-ItemProperty {}
            Mock Start-Sleep {}

            Reset-CWAA -NoWait -Confirm:$false

            Should -Invoke Remove-ItemProperty -Scope It -ParameterFilter { $Name -eq 'ID' }
            Should -Invoke Remove-ItemProperty -Scope It -ParameterFilter { $Name -eq 'LocationID' }
            Should -Invoke Remove-ItemProperty -Scope It -ParameterFilter { $Name -eq 'MAC' }
        }
    }

    It 'resets only ID when -ID specified' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '100'; LocationID = '1'; MAC = 'AA:BB:CC' } }
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Running' } }
            Mock Stop-CWAA {}
            Mock Start-CWAA {}
            Mock Remove-ItemProperty {}
            Mock Start-Sleep {}

            Reset-CWAA -ID -NoWait -Confirm:$false

            Should -Invoke Remove-ItemProperty -Scope It -ParameterFilter { $Name -eq 'ID' } -Times 1
            Should -Invoke Remove-ItemProperty -Scope It -ParameterFilter { $Name -eq 'LocationID' } -Times 0
            Should -Invoke Remove-ItemProperty -Scope It -ParameterFilter { $Name -eq 'MAC' } -Times 0
        }
    }

    It 'resets only LocationID when -Location specified' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '100'; LocationID = '1'; MAC = 'AA:BB:CC' } }
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Running' } }
            Mock Stop-CWAA {}
            Mock Start-CWAA {}
            Mock Remove-ItemProperty {}
            Mock Start-Sleep {}

            Reset-CWAA -Location -NoWait -Confirm:$false

            Should -Invoke Remove-ItemProperty -Scope It -ParameterFilter { $Name -eq 'LocationID' } -Times 1
            Should -Invoke Remove-ItemProperty -Scope It -ParameterFilter { $Name -eq 'ID' } -Times 0
            Should -Invoke Remove-ItemProperty -Scope It -ParameterFilter { $Name -eq 'MAC' } -Times 0
        }
    }

    It 'resets only MAC when -MAC specified' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '100'; LocationID = '1'; MAC = 'AA:BB:CC' } }
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Running' } }
            Mock Stop-CWAA {}
            Mock Start-CWAA {}
            Mock Remove-ItemProperty {}
            Mock Start-Sleep {}

            Reset-CWAA -MAC -NoWait -Confirm:$false

            Should -Invoke Remove-ItemProperty -Scope It -ParameterFilter { $Name -eq 'MAC' } -Times 1
            Should -Invoke Remove-ItemProperty -Scope It -ParameterFilter { $Name -eq 'ID' } -Times 0
            Should -Invoke Remove-ItemProperty -Scope It -ParameterFilter { $Name -eq 'LocationID' } -Times 0
        }
    }

    It 'throws terminating error when probe detected without -Force' {
        {
            InModuleScope 'ConnectWiseAutomateAgent' {
                Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '100'; Probe = '1' } }
                Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Running' } }

                Reset-CWAA -NoWait -Confirm:$false -ErrorAction Stop
            }
        } | Should -Throw '*Probe*Denied*'
    }

    It 'proceeds when probe detected with -Force' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '100'; Probe = '1'; LocationID = '1'; MAC = 'AA:BB:CC' } }
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Running' } }
            Mock Stop-CWAA {}
            Mock Start-CWAA {}
            Mock Remove-ItemProperty {}
            Mock Start-Sleep {}

            { Reset-CWAA -Force -NoWait -Confirm:$false } | Should -Not -Throw
        }
    }

    It 'writes error when services are not found' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '100'; LocationID = '1'; MAC = 'AA:BB:CC' } }
            Mock Get-Service { return $null }

            $null = Reset-CWAA -NoWait -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable testErr
            $testErr | Should -Not -BeNullOrEmpty
            "$testErr" | Should -Match 'Services NOT Found'
        }
    }

    It 'outputs OLD ID line with current values' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '42'; LocationID = '7'; MAC = 'DE:AD:BE:EF' } }
            Mock Get-Service { [PSCustomObject]@{ Name = 'LTService'; Status = 'Running' } }
            Mock Stop-CWAA {}
            Mock Start-CWAA {}
            Mock Remove-ItemProperty {}
            Mock Start-Sleep {}

            Reset-CWAA -NoWait -Confirm:$false
        }
        $result | Should -Contain 'OLD ID: 42 LocationID: 7 MAC: DE:AD:BE:EF'
    }
}

# -----------------------------------------------------------------------------

Describe 'Redo-CWAA' {

    It 'reads server from current agent settings' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ Server = @('automate.example.com'); LocationID = '1' } }
            Mock Get-CWAAInfoBackup { return $null }
            Mock Uninstall-CWAA {}
            Mock Install-CWAA {}
            Mock Start-Sleep {}

            Redo-CWAA -InstallerToken 'abc123' -Confirm:$false -ErrorAction SilentlyContinue

            Should -Invoke Uninstall-CWAA -Times 1 -Scope It
            Should -Invoke Install-CWAA -Times 1 -Scope It
        }
    }

    It 'falls back to backup settings when current is null' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { return $null }
            Mock Get-CWAAInfoBackup { [PSCustomObject]@{ Server = @('backup.example.com'); LocationID = '2' } }
            Mock Uninstall-CWAA {}
            Mock Install-CWAA {}
            Mock Start-Sleep {}

            Redo-CWAA -InstallerToken 'abc123' -Confirm:$false -ErrorAction SilentlyContinue

            Should -Invoke Install-CWAA -Times 1 -Scope It
        }
    }

    It 'throws terminating error when probe detected without -Force' {
        {
            InModuleScope 'ConnectWiseAutomateAgent' {
                Mock Get-CWAAInfo { [PSCustomObject]@{ Probe = '1'; Server = @('automate.example.com'); LocationID = '1' } }
                Mock Get-CWAAInfoBackup { return $null }

                Redo-CWAA -InstallerToken 'abc123' -Confirm:$false -ErrorAction Stop
            }
        } | Should -Throw '*Probe*Denied*'
    }

    It 'proceeds when probe detected with -Force' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ Probe = '1'; Server = @('automate.example.com'); LocationID = '1' } }
            Mock Get-CWAAInfoBackup { return $null }
            Mock Uninstall-CWAA {}
            Mock Install-CWAA {}
            Mock Start-Sleep {}

            { Redo-CWAA -InstallerToken 'abc123' -Force -Confirm:$false -ErrorAction SilentlyContinue } | Should -Not -Throw
        }
    }

    It 'calls New-CWAABackup when -Backup specified' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ Server = @('automate.example.com'); LocationID = '1' } }
            Mock Get-CWAAInfoBackup { return $null }
            Mock New-CWAABackup {}
            Mock Uninstall-CWAA {}
            Mock Install-CWAA {}
            Mock Start-Sleep {}

            Redo-CWAA -InstallerToken 'abc123' -Backup -Confirm:$false -ErrorAction SilentlyContinue

            Should -Invoke New-CWAABackup -Times 1 -Scope It
        }
    }
}

# -----------------------------------------------------------------------------

Describe 'Repair-CWAAEmptyMac' {

    BeforeEach {
        # State the mocks read and record. Global, because the mocks run in the module's scope.
        $global:CWAATest = @{
            AgentId        = '-1'
            Registered     = $true
            EnableResult   = 0
            CreateExitCode = 0
            AdapterCalls   = New-Object System.Collections.ArrayList
            TaskXml        = $null
            TaskDeleted    = $false
            Adapters       = @(
                [PSCustomObject]@{ Name = 'NordLynx'; DeviceID = '30'; HasMac = $false; DefaultRouteMetric = 6; SplitDefaultRoute = $false }
                [PSCustomObject]@{ Name = 'Wi-Fi'; DeviceID = '1'; HasMac = $true; DefaultRouteMetric = 30; SplitDefaultRoute = $false }
            )
        }

        Mock -ModuleName 'ConnectWiseAutomateAgent' Get-CWAAInfo { [PSCustomObject]@{ ID = $global:CWAATest.AgentId; MAC = '' } }
        Mock -ModuleName 'ConnectWiseAutomateAgent' Test-CWAAServiceExists { $true }
        Mock -ModuleName 'ConnectWiseAutomateAgent' Get-CWAAConnectedAdapter { $global:CWAATest.Adapters }
        Mock -ModuleName 'ConnectWiseAutomateAgent' Get-CWAAWmiObject {
            $deviceId = [regex]::Match($Query, "DeviceID='(\d+)'").Groups[1].Value
            $wmiAdapter = [PSCustomObject]@{ DeviceID = $deviceId }
            $wmiAdapter | Add-Member -MemberType ScriptMethod -Name Disable -Value {
                $null = $global:CWAATest.AdapterCalls.Add("Disable $($this.DeviceID)")
                [PSCustomObject]@{ ReturnValue = 0 }
            }
            $wmiAdapter | Add-Member -MemberType ScriptMethod -Name Enable -Value {
                $null = $global:CWAATest.AdapterCalls.Add("Enable $($this.DeviceID)")
                [PSCustomObject]@{ ReturnValue = $global:CWAATest.EnableResult }
            }
            $wmiAdapter
        }
        Mock -ModuleName 'ConnectWiseAutomateAgent' schtasks {
            if ($args -contains '/CREATE') {
                $xmlPath = $args[[array]::IndexOf($args, '/XML') + 1]
                $global:CWAATest.TaskXml = [xml](Get-Content -LiteralPath $xmlPath -Raw)
                $global:LASTEXITCODE = $global:CWAATest.CreateExitCode
            }
            elseif ($args -contains '/DELETE') {
                $global:CWAATest.TaskDeleted = $true
                $global:LASTEXITCODE = 0
            }
        }
        Mock -ModuleName 'ConnectWiseAutomateAgent' Start-Sleep {}
        Mock -ModuleName 'ConnectWiseAutomateAgent' Restart-CWAA {
            $null = $global:CWAATest.AdapterCalls.Add('Restart')
        }
        Mock -ModuleName 'ConnectWiseAutomateAgent' Wait-CWAACondition {
            if ($global:CWAATest.Registered) { $global:CWAATest.AgentId = '100833' }
            $global:CWAATest.Registered
        }
        Mock -ModuleName 'ConnectWiseAutomateAgent' Write-CWAAEventLog {}
    }

    AfterEach {
        Remove-Variable -Name 'CWAATest' -Scope Global -ErrorAction SilentlyContinue
    }

    It 'makes no change when the agent already has an ID' {
        $global:CWAATest.AgentId = '100833'
        $result = Repair-CWAAEmptyMac -Confirm:$false
        $result.Action | Should -Be 'None'
        $result.Success | Should -BeTrue
        $result.AgentId | Should -Be '100833'
        Should -Invoke -ModuleName 'ConnectWiseAutomateAgent' Get-CWAAConnectedAdapter -Times 0 -Scope It
        Should -Invoke -ModuleName 'ConnectWiseAutomateAgent' schtasks -Times 0 -Scope It
    }

    It 'writes an error and disables nothing when no adapter without a MAC has a default route' {
        $global:CWAATest.Adapters = @($global:CWAATest.Adapters[1])
        $result = Repair-CWAAEmptyMac -Confirm:$false -ErrorVariable repairErrors -ErrorAction SilentlyContinue
        "$repairErrors" | Should -Match 'no connected network adapter without a MAC address'
        $result.Action | Should -Be 'None'
        $result.Success | Should -BeFalse
        $global:CWAATest.AdapterCalls | Should -HaveCount 0
        Should -Invoke -ModuleName 'ConnectWiseAutomateAgent' schtasks -Times 0 -Scope It
    }

    It 'writes an error and disables nothing when no adapter with a MAC has a default route' {
        $global:CWAATest.Adapters[1].DefaultRouteMetric = $null
        $result = Repair-CWAAEmptyMac -Confirm:$false -ErrorVariable repairErrors -ErrorAction SilentlyContinue
        "$repairErrors" | Should -Match 'offline'
        $result.Success | Should -BeFalse
        $global:CWAATest.AdapterCalls | Should -HaveCount 0
        Should -Invoke -ModuleName 'ConnectWiseAutomateAgent' schtasks -Times 0 -Scope It
    }

    It 'disables the adapter, restarts, waits for the ID, enables it again and removes the safety task' {
        $result = Repair-CWAAEmptyMac -Confirm:$false
        $result.Success | Should -BeTrue
        $result.Action | Should -Be 'DisabledAdapters'
        $result.AgentId | Should -Be '100833'
        @($result.AdaptersDisabled) | Should -Be @('NordLynx')
        @($global:CWAATest.AdapterCalls) | Should -Be @('Disable 30', 'Restart', 'Enable 30')
        $global:CWAATest.TaskDeleted | Should -BeTrue
        Should -Invoke -ModuleName 'ConnectWiseAutomateAgent' Wait-CWAACondition -Times 1 -Exactly -Scope It -ParameterFilter { $TimeoutSeconds -eq 600 }
        Should -Invoke -ModuleName 'ConnectWiseAutomateAgent' Write-CWAAEventLog -Times 1 -Scope It -ParameterFilter { $EventId -eq 2040 }
        Should -Invoke -ModuleName 'ConnectWiseAutomateAgent' Write-CWAAEventLog -Times 1 -Scope It -ParameterFilter { $EventId -eq 2041 }
    }

    It 'registers a safety task that runs late after sleep, at an ISO start time, and enables the adapter' {
        $null = Repair-CWAAEmptyMac -TimeoutSeconds 300 -Confirm:$false
        $task = $global:CWAATest.TaskXml
        $task | Should -Not -BeNullOrEmpty
        $task.Task.Settings.StartWhenAvailable | Should -Be 'true'
        $task.Task.Principals.Principal.UserId | Should -Be 'S-1-5-18'
        $startBoundary = $task.Task.Triggers.TimeTrigger.StartBoundary
        $startBoundary | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$'
        $startTime = [datetime]::ParseExact($startBoundary, 'yyyy-MM-ddTHH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)
        ($startTime - (Get-Date)).TotalSeconds | Should -BeGreaterThan 500
        ($startTime - (Get-Date)).TotalSeconds | Should -BeLessThan 700
        $encodedScript = ($task.Task.Actions.Exec.Arguments -split ' ')[-1]
        $safetyScript = [System.Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encodedScript))
        $safetyScript | Should -Match "@\('30'\)"
        $safetyScript | Should -Match 'Enable\(\)'
        $safetyScript | Should -Match '/DELETE'
    }

    It 'enables the adapter again and reports a failure when the agent does not sign up in time' {
        $global:CWAATest.Registered = $false
        $result = Repair-CWAAEmptyMac -Confirm:$false -ErrorVariable repairErrors -ErrorAction SilentlyContinue
        $result.Success | Should -BeFalse
        "$repairErrors" | Should -Match 'did not sign up'
        @($global:CWAATest.AdapterCalls) | Should -Contain 'Enable 30'
        $global:CWAATest.TaskDeleted | Should -BeTrue
        Should -Invoke -ModuleName 'ConnectWiseAutomateAgent' Write-CWAAEventLog -Times 1 -Scope It -ParameterFilter { $EventId -eq 2042 }
    }

    It 'enables the adapter again when the restart throws' {
        Mock -ModuleName 'ConnectWiseAutomateAgent' Restart-CWAA { throw 'Service did not stop' }
        $result = Repair-CWAAEmptyMac -Confirm:$false -ErrorVariable repairErrors -ErrorAction SilentlyContinue
        $result.Success | Should -BeFalse
        "$repairErrors" | Should -Match 'Service did not stop'
        @($global:CWAATest.AdapterCalls) | Should -Be @('Disable 30', 'Enable 30')
        $global:CWAATest.TaskDeleted | Should -BeTrue
    }

    It 'keeps the safety task and logs 2043 when the adapter cannot be enabled again' {
        $global:CWAATest.EnableResult = 5
        $null = Repair-CWAAEmptyMac -Confirm:$false -ErrorVariable repairErrors -ErrorAction SilentlyContinue
        "$repairErrors" | Should -Match "Failed to enable network adapter 'NordLynx'"
        $global:CWAATest.TaskDeleted | Should -BeFalse
        Should -Invoke -ModuleName 'ConnectWiseAutomateAgent' Write-CWAAEventLog -Times 1 -Scope It -ParameterFilter { $EventId -eq 2043 -and $EntryType -eq 'Error' }
    }

    It 'disables nothing when the safety task cannot be registered' {
        $global:CWAATest.CreateExitCode = 1
        $result = Repair-CWAAEmptyMac -Confirm:$false -ErrorVariable repairErrors -ErrorAction SilentlyContinue
        "$repairErrors" | Should -Match 'no adapter was disabled'
        $result.Action | Should -Be 'None'
        $global:CWAATest.AdapterCalls | Should -HaveCount 0
    }

    It 'makes no changes with -WhatIf' {
        $result = Repair-CWAAEmptyMac -WhatIf
        $result.Action | Should -Be 'None'
        $global:CWAATest.AdapterCalls | Should -HaveCount 0
        Should -Invoke -ModuleName 'ConnectWiseAutomateAgent' schtasks -Times 0 -Scope It
        Should -Invoke -ModuleName 'ConnectWiseAutomateAgent' Restart-CWAA -Times 0 -Scope It
    }

    It 'is available as Repair-LTEmptyMac' {
        (Get-Alias 'Repair-LTEmptyMac').ResolvedCommand.Name | Should -Be 'Repair-CWAAEmptyMac'
    }
}

Describe 'Redo-CWAA -DisableMacLessAdapters' {

    It 'passes -DisableMacLessAdapters to Install-CWAA' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ Server = @('automate.example.com'); LocationID = '1' } }
            Mock Get-CWAAInfoBackup { return $null }
            Mock Uninstall-CWAA {}
            Mock Install-CWAA {}
            Mock Start-Sleep {}

            Redo-CWAA -InstallerToken 'abc123' -DisableMacLessAdapters -Confirm:$false -ErrorAction SilentlyContinue

            Should -Invoke Install-CWAA -Times 1 -Exactly -Scope It -ParameterFilter { $DisableMacLessAdapters -eq $true }
        }
    }

    It 'does not pass it when not set' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ Server = @('automate.example.com'); LocationID = '1' } }
            Mock Get-CWAAInfoBackup { return $null }
            Mock Uninstall-CWAA {}
            Mock Install-CWAA {}
            Mock Start-Sleep {}

            Redo-CWAA -InstallerToken 'abc123' -Confirm:$false -ErrorAction SilentlyContinue

            Should -Invoke Install-CWAA -Times 1 -Exactly -Scope It -ParameterFilter { -not $DisableMacLessAdapters }
        }
    }
}
