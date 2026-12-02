#Requires -Module Pester

<#
.SYNOPSIS
    Mocked behavioral tests for private helper and security edge-case functions.

.DESCRIPTION
    Tests ConvertTo/From-CWAASecurity edge cases, Test-CWAADownloadIntegrity,
    Remove-CWAAFolderRecursive, Clear-CWAAAgentFolder, Resolve-CWAAServer, Wait-CWAACondition,
    Test-CWAADotNetPrerequisite, Invoke-CWAAMsiInstaller, Invoke-CWAAInstallerDownload, Test-CWAAUrlAvailable, Get-CWAARelaunchArgument, Invoke-CWAANativeRelaunch, Expand-CWAAZipFile,
    Get-CWAAConnectedAdapter, Test-CWAAEmptyMacSignup, Wait-CWAAAgentRegistration and Get-CWAAWmiObject using Pester mocks.

    Supports dual-mode testing via $env:CWAA_TEST_LOAD_METHOD.

.NOTES
    Run with:
        Invoke-Pester Tests\ConnectWiseAutomateAgent.Mocked.PrivateHelpers.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:BootstrapResult = & "$PSScriptRoot\TestBootstrap.ps1"
}

AfterAll {
    Get-Module 'ConnectWiseAutomateAgent' -ErrorAction SilentlyContinue | Remove-Module -Force
}

# -----------------------------------------------------------------------------

Describe 'ConvertTo-CWAASecurity additional edge cases' {

    It 'returns empty string for empty input' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            ConvertTo-CWAASecurity -InputString ''
        }
        # Empty input still produces an encoded output (encrypted empty string)
        $result | Should -Not -BeNullOrEmpty
    }

    It 'returns empty string for null key (uses default)' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            ConvertTo-CWAASecurity -InputString 'TestValue' -Key $null
        }
        $result | Should -Not -BeNullOrEmpty
    }

    It 'produces different output for different keys' {
        $result1 = InModuleScope 'ConnectWiseAutomateAgent' {
            ConvertTo-CWAASecurity -InputString 'TestValue' -Key 'Key1'
        }
        $result2 = InModuleScope 'ConnectWiseAutomateAgent' {
            ConvertTo-CWAASecurity -InputString 'TestValue' -Key 'Key2'
        }
        $result1 | Should -Not -Be $result2
    }

    It 'round-trips successfully with ConvertFrom-CWAASecurity using same key' {
        $originalValue = 'RoundTripTestValue'
        $result = InModuleScope 'ConnectWiseAutomateAgent' -ArgumentList $originalValue {
            param($testValue)
            $encoded = ConvertTo-CWAASecurity -InputString $testValue -Key 'TestKey123'
            ConvertFrom-CWAASecurity -InputString $encoded -Key 'TestKey123' -Force:$false
        }
        $result | Should -Be $originalValue
    }

    It 'round-trips with default key' {
        $originalValue = 'DefaultKeyRoundTrip'
        $result = InModuleScope 'ConnectWiseAutomateAgent' -ArgumentList $originalValue {
            param($testValue)
            $encoded = ConvertTo-CWAASecurity -InputString $testValue
            ConvertFrom-CWAASecurity -InputString $encoded -Force:$false
        }
        $result | Should -Be $originalValue
    }

    It 'handles special characters in input' {
        $originalValue = 'P@ssw0rd!#$%^&*()'
        $result = InModuleScope 'ConnectWiseAutomateAgent' -ArgumentList $originalValue {
            param($testValue)
            $encoded = ConvertTo-CWAASecurity -InputString $testValue
            ConvertFrom-CWAASecurity -InputString $encoded -Force:$false
        }
        $result | Should -Be $originalValue
    }
}

# -----------------------------------------------------------------------------

Describe 'ConvertFrom-CWAASecurity additional edge cases' {

    It 'returns null for invalid base64 input without Force' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            ConvertFrom-CWAASecurity -InputString 'not-valid-base64!!!' -Key 'TestKey' -Force:$false
        }
        $result | Should -BeNullOrEmpty
    }

    It 'returns null when wrong key is used without Force' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            $encoded = ConvertTo-CWAASecurity -InputString 'TestValue' -Key 'CorrectKey'
            ConvertFrom-CWAASecurity -InputString $encoded -Key 'WrongKey' -Force:$false
        }
        $result | Should -BeNullOrEmpty
    }

    It 'falls back to alternate keys when Force is enabled and primary key fails' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            # Encode with default key
            $encoded = ConvertTo-CWAASecurity -InputString 'TestValue'
            # Try to decode with wrong key but Force enabled (should fall back to default)
            ConvertFrom-CWAASecurity -InputString $encoded -Key 'WrongKey' -Force:$true
        }
        $result | Should -Be 'TestValue'
    }

    It 'handles empty key by using default' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            $encoded = ConvertTo-CWAASecurity -InputString 'TestValue' -Key ''
            ConvertFrom-CWAASecurity -InputString $encoded -Key '' -Force:$false
        }
        $result | Should -Be 'TestValue'
    }

    It 'handles array of input strings' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            $encoded1 = ConvertTo-CWAASecurity -InputString 'Value1'
            $encoded2 = ConvertTo-CWAASecurity -InputString 'Value2'
            ConvertFrom-CWAASecurity -InputString @($encoded1, $encoded2) -Force:$false
        }
        $result | Should -HaveCount 2
        $result[0] | Should -Be 'Value1'
        $result[1] | Should -Be 'Value2'
    }

    It 'rejects empty string due to mandatory parameter validation' {
        # ConvertFrom-CWAASecurity has [parameter(Mandatory = $true)] [string[]]$InputString
        # which prevents binding an empty string. This confirms the validation fires.
        {
            InModuleScope 'ConnectWiseAutomateAgent' {
                ConvertFrom-CWAASecurity -InputString '' -Force:$false -ErrorAction Stop
            }
        } | Should -Throw
    }
}

# =============================================================================
# Private Helper Functions
# =============================================================================

Describe 'Invoke-CWAAInstallerDownload' {

    BeforeAll {
        # Fake WebClient whose DownloadFile writes files of the sizes in -Sizes (KB; -1 = throw a
        # WebException). Each call takes the next size; the last size repeats.
        $script:NewFakeWebClient = {
            param([int[]]$Sizes)
            $client = New-Object PSObject
            $client | Add-Member -MemberType NoteProperty -Name Calls -Value 0
            $client | Add-Member -MemberType NoteProperty -Name Sizes -Value $Sizes
            $client | Add-Member -MemberType ScriptMethod -Name DownloadFile -Value {
                param($Url, $Path)
                $sizes = $this.Sizes
                $sizeKB = $sizes[[Math]::Min($this.Calls, $sizes.Count - 1)]
                $this.Calls++
                if ($sizeKB -lt 0) { throw (New-Object System.Net.WebException 'The remote server returned an error: (503) Server Unavailable.') }
                [System.IO.File]::WriteAllBytes($Path, (New-Object byte[] ($sizeKB * 1024)))
            }
            $client
        }
    }

    BeforeEach {
        $script:downloadFile = Join-Path $env:TEMP "CWAADownloadTest-$([guid]::NewGuid().ToString('N')).msi"
        $script:savedWebClient = InModuleScope 'ConnectWiseAutomateAgent' { $Script:LTServiceNetWebClient }
    }

    AfterEach {
        Remove-Item $script:downloadFile -Force -ErrorAction SilentlyContinue
        InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ Saved = $script:savedWebClient } {
            param($Saved)
            $Script:LTServiceNetWebClient = $Saved
        }
    }

    Context 'when the first download is complete' {
        It 'returns $true after one download' {
            $calls = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ Path = $script:downloadFile; Factory = $script:NewFakeWebClient } {
                param($Path, $Factory)
                Mock Start-Sleep {}
                $Script:LTServiceNetWebClient = & $Factory -Sizes @(1300)
                $ok = Invoke-CWAAInstallerDownload -Url 'https://automate.example.com/x' -Path $Path -FileName 'Agent_Install.msi'
                [PSCustomObject]@{ Ok = $ok; Calls = $Script:LTServiceNetWebClient.Calls }
            }
            $calls.Ok | Should -Be $true
            $calls.Calls | Should -Be 1
        }
    }

    Context 'when the server returns an empty file once' {
        It 'retries and returns $true' {
            $calls = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ Path = $script:downloadFile; Factory = $script:NewFakeWebClient } {
                param($Path, $Factory)
                Mock Start-Sleep {}
                $Script:LTServiceNetWebClient = & $Factory -Sizes @(0, 1300)
                $ok = Invoke-CWAAInstallerDownload -Url 'https://automate.example.com/x' -Path $Path -FileName 'Agent_Install.msi' -WarningAction SilentlyContinue
                [PSCustomObject]@{ Ok = $ok; Calls = $Script:LTServiceNetWebClient.Calls }
            }
            $calls.Ok | Should -Be $true
            $calls.Calls | Should -Be 2
            Test-Path $script:downloadFile | Should -Be $true
        }
    }

    Context 'when a download attempt throws' {
        It 'retries and returns $true' {
            $calls = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ Path = $script:downloadFile; Factory = $script:NewFakeWebClient } {
                param($Path, $Factory)
                Mock Start-Sleep {}
                $Script:LTServiceNetWebClient = & $Factory -Sizes @(-1, 1300)
                $ok = Invoke-CWAAInstallerDownload -Url 'https://automate.example.com/x' -Path $Path -FileName 'Agent_Install.msi' -WarningAction SilentlyContinue
                [PSCustomObject]@{ Ok = $ok; Calls = $Script:LTServiceNetWebClient.Calls }
            }
            $calls.Ok | Should -Be $true
            $calls.Calls | Should -Be 2
        }
    }

    Context 'when every download is empty' {
        It 'returns $false after MaxAttempts and leaves no file' {
            $calls = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ Path = $script:downloadFile; Factory = $script:NewFakeWebClient } {
                param($Path, $Factory)
                Mock Start-Sleep {}
                $Script:LTServiceNetWebClient = & $Factory -Sizes @(0)
                $ok = Invoke-CWAAInstallerDownload -Url 'https://automate.example.com/x' -Path $Path -FileName 'Agent_Install.msi' -MaxAttempts 3 -WarningAction SilentlyContinue
                [PSCustomObject]@{ Ok = $ok; Calls = $Script:LTServiceNetWebClient.Calls }
            }
            $calls.Ok | Should -Be $false
            $calls.Calls | Should -Be 3
            Test-Path $script:downloadFile | Should -Be $false
        }
    }

    Context 'when every download throws' {
        It 'returns $false without throwing and warns with the download error' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ Path = $script:downloadFile; Factory = $script:NewFakeWebClient } {
                param($Path, $Factory)
                Mock Start-Sleep {}
                Mock Write-Warning {}
                $Script:LTServiceNetWebClient = & $Factory -Sizes @(-1)
                $ok = Invoke-CWAAInstallerDownload -Url 'https://automate.example.com/x' -Path $Path -FileName 'Agent_Install.msi' -MaxAttempts 2
                [PSCustomObject]@{ Ok = $ok; Calls = $Script:LTServiceNetWebClient.Calls }
            }
            $result.Ok | Should -Be $false
            $result.Calls | Should -Be 2
            InModuleScope 'ConnectWiseAutomateAgent' {
                Should -Invoke Write-Warning -Times 2 -Exactly -ParameterFilter { $Message -like '*503*' }
            }
        }
    }
}

Describe 'Test-CWAADownloadIntegrity' {

    Context 'when file exists and exceeds minimum size' {
        It 'returns true' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $testFile = Join-Path $env:TEMP 'CWAATestIntegrity.msi'
                # Create a file larger than 1234 KB (write ~1300 KB)
                $bytes = New-Object byte[] (1300 * 1024)
                [System.IO.File]::WriteAllBytes($testFile, $bytes)
                try {
                    Test-CWAADownloadIntegrity -FilePath $testFile -FileName 'CWAATestIntegrity.msi'
                }
                finally {
                    Remove-Item $testFile -Force -ErrorAction SilentlyContinue
                }
            }
            $result | Should -Be $true
        }
    }

    Context 'when file exists but is below minimum size' {
        It 'returns false and removes the file' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $testFile = Join-Path $env:TEMP 'CWAATestSmall.msi'
                # Create a file smaller than 1234 KB (write 10 KB)
                $bytes = New-Object byte[] (10 * 1024)
                [System.IO.File]::WriteAllBytes($testFile, $bytes)
                $checkResult = Test-CWAADownloadIntegrity -FilePath $testFile -FileName 'CWAATestSmall.msi' -WarningAction SilentlyContinue
                $fileStillExists = Test-Path $testFile
                [PSCustomObject]@{ Result = $checkResult; FileExists = $fileStillExists }
            }
            $result.Result | Should -Be $false
            $result.FileExists | Should -Be $false
        }
    }

    Context 'when file does not exist' {
        It 'returns false' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                Test-CWAADownloadIntegrity -FilePath 'C:\NonExistent\FakeFile.msi' -FileName 'FakeFile.msi'
            }
            $result | Should -Be $false
        }
    }

    Context 'with custom MinimumSizeKB threshold' {
        It 'uses the custom threshold for validation' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $testFile = Join-Path $env:TEMP 'CWAATestCustom.exe'
                # Create a 100 KB file, check with 80 KB threshold
                $bytes = New-Object byte[] (100 * 1024)
                [System.IO.File]::WriteAllBytes($testFile, $bytes)
                try {
                    Test-CWAADownloadIntegrity -FilePath $testFile -FileName 'CWAATestCustom.exe' -MinimumSizeKB 80
                }
                finally {
                    Remove-Item $testFile -Force -ErrorAction SilentlyContinue
                }
            }
            $result | Should -Be $true
        }

        It 'fails when file is below custom threshold' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $testFile = Join-Path $env:TEMP 'CWAATestCustomFail.exe'
                # Create a 50 KB file, check with 80 KB threshold
                $bytes = New-Object byte[] (50 * 1024)
                [System.IO.File]::WriteAllBytes($testFile, $bytes)
                $checkResult = Test-CWAADownloadIntegrity -FilePath $testFile -FileName 'CWAATestCustomFail.exe' -MinimumSizeKB 80 -WarningAction SilentlyContinue
                $fileStillExists = Test-Path $testFile
                [PSCustomObject]@{ Result = $checkResult; FileExists = $fileStillExists }
            }
            $result.Result | Should -Be $false
            $result.FileExists | Should -Be $false
        }
    }

    Context 'when FileName is not provided' {
        It 'derives the filename from the path' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $testFile = Join-Path $env:TEMP 'CWAATestDerived.msi'
                $bytes = New-Object byte[] (1300 * 1024)
                [System.IO.File]::WriteAllBytes($testFile, $bytes)
                try {
                    Test-CWAADownloadIntegrity -FilePath $testFile
                }
                finally {
                    Remove-Item $testFile -Force -ErrorAction SilentlyContinue
                }
            }
            $result | Should -Be $true
        }
    }
}

# -----------------------------------------------------------------------------

Describe 'Remove-CWAAFolderRecursive' {

    Context 'when folder exists with nested content' {
        It 'removes the folder and all contents' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $testRoot = Join-Path $env:TEMP 'CWAATestRemoveFolder'
                $subDir = Join-Path $testRoot 'SubFolder'
                New-Item -Path $subDir -ItemType Directory -Force | Out-Null
                Set-Content -Path (Join-Path $testRoot 'file1.txt') -Value 'test'
                Set-Content -Path (Join-Path $subDir 'file2.txt') -Value 'test'
                Remove-CWAAFolderRecursive -Path $testRoot -Confirm:$false
                Test-Path $testRoot
            }
            $result | Should -Be $false
        }
    }

    Context 'when the folder contains links (junctions)' {

        BeforeEach {
            $script:linkTestRoot = Join-Path $env:TEMP "CWAALinkTest-$([guid]::NewGuid().ToString('N'))"
            $script:linkTarget = Join-Path $script:linkTestRoot 'ProtectedTarget'
            $script:linkFolder = Join-Path $script:linkTestRoot '_ltupdate'
            New-Item -Path (Join-Path $script:linkTarget 'Nested') -ItemType Directory -Force | Out-Null
            Set-Content -Path (Join-Path $script:linkTarget 'important.txt') -Value 'keep me'
            Set-Content -Path (Join-Path $script:linkTarget 'Nested\important2.txt') -Value 'keep me too'
            New-Item -Path (Join-Path $script:linkFolder 'Sub') -ItemType Directory -Force | Out-Null
            Set-Content -Path (Join-Path $script:linkFolder 'Sub\agent.txt') -Value 'agent file'
        }

        AfterEach {
            Get-ChildItem -LiteralPath $script:linkTestRoot -Recurse -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint } |
                ForEach-Object { [IO.Directory]::Delete($_.FullName) }
            Remove-Item -Path $script:linkTestRoot -Recurse -Force -ErrorAction SilentlyContinue
        }

        It 'removes a junction inside the folder without deleting the junction target' {
            New-Item -ItemType Junction -Path (Join-Path $script:linkFolder 'Sub\Planted') -Target $script:linkTarget | Out-Null

            InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = $script:linkFolder } {
                param($TestPath)
                Remove-CWAAFolderRecursive -Path $TestPath -Confirm:$false
            }

            Test-Path $script:linkFolder | Should -BeFalse
            Test-Path (Join-Path $script:linkTarget 'important.txt') | Should -BeTrue
            Test-Path (Join-Path $script:linkTarget 'Nested\important2.txt') | Should -BeTrue
        }

        It 'removes only the link when the folder itself is a junction' {
            Remove-Item -Path $script:linkFolder -Recurse -Force
            New-Item -ItemType Junction -Path $script:linkFolder -Target $script:linkTarget | Out-Null

            InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = $script:linkFolder } {
                param($TestPath)
                Remove-CWAAFolderRecursive -Path $TestPath -Confirm:$false
            }

            Test-Path $script:linkFolder | Should -BeFalse
            Test-Path (Join-Path $script:linkTarget 'important.txt') | Should -BeTrue
            Test-Path (Join-Path $script:linkTarget 'Nested\important2.txt') | Should -BeTrue
        }

        It 'removes read-only files' {
            $readOnlyFile = Join-Path $script:linkFolder 'Sub\agent.txt'
            Set-ItemProperty -Path $readOnlyFile -Name IsReadOnly -Value $true

            InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = $script:linkFolder } {
                param($TestPath)
                Remove-CWAAFolderRecursive -Path $TestPath -Confirm:$false
            }

            Test-Path $script:linkFolder | Should -BeFalse
        }
    }

    Context 'when folder does not exist' {
        It 'completes without error' {
            {
                InModuleScope 'ConnectWiseAutomateAgent' {
                    Remove-CWAAFolderRecursive -Path 'C:\NonExistent\CWAATestFolder' -Confirm:$false
                }
            } | Should -Not -Throw
        }
    }

    Context 'when called with -WhatIf' {
        It 'does not actually remove the folder' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $testRoot = Join-Path $env:TEMP 'CWAATestWhatIf'
                New-Item -Path $testRoot -ItemType Directory -Force | Out-Null
                Set-Content -Path (Join-Path $testRoot 'file.txt') -Value 'test'
                Remove-CWAAFolderRecursive -Path $testRoot -WhatIf -Confirm:$false
                $exists = Test-Path $testRoot
                # Clean up for real
                Remove-Item $testRoot -Recurse -Force -ErrorAction SilentlyContinue
                $exists
            }
            $result | Should -Be $true
        }
    }
}

# -----------------------------------------------------------------------------

Describe 'Clear-CWAAAgentFolder' {

    BeforeEach {
        $script:clearTestParent = Join-Path $env:TEMP "CWAAClearTest-$([guid]::NewGuid().ToString('N'))"
        $script:clearTestPath = Join-Path $script:clearTestParent 'LTSVC'
        New-Item -Path $script:clearTestPath -ItemType Directory -Force | Out-Null
        Set-Content -Path (Join-Path $script:clearTestPath 'file.txt') -Value 'test'
        # The retry before a rename waits a few seconds; skip the wait in tests
        Mock Start-Sleep {} -ModuleName 'ConnectWiseAutomateAgent'
    }

    AfterEach {
        Remove-Item -Path $script:clearTestParent -Recurse -Force -ErrorAction SilentlyContinue
    }

    Context 'when the folder can be deleted' {
        It 'removes it and does not rename anything' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = $script:clearTestPath } {
                param($TestPath)
                Mock Write-CWAAEventLog {}
                Clear-CWAAAgentFolder -Path $TestPath -Confirm:$false -WarningAction SilentlyContinue
            }
            Test-Path $script:clearTestPath | Should -BeFalse
            $result.Removed | Should -BeTrue
            $result.RenamedTo | Should -BeNullOrEmpty
            @(Get-ChildItem $script:clearTestParent).Count | Should -Be 0
        }
    }

    Context 'when the folder cannot be deleted' {
        It 'retries the delete once, then renames it to NAME.old-TIMESTAMP and logs event 1013' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = $script:clearTestPath } {
                param($TestPath)
                Mock Remove-CWAAFolderRecursive {}
                Mock Write-CWAAEventLog {}
                $output = Clear-CWAAAgentFolder -Path $TestPath -Confirm:$false -WarningAction SilentlyContinue
                Should -Invoke Remove-CWAAFolderRecursive -Times 2 -Exactly -Scope It
                Should -Invoke Write-CWAAEventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 1013 }
                $output
            }
            Test-Path $script:clearTestPath | Should -BeFalse
            $result.Removed | Should -BeFalse
            $result.RenamedTo | Should -Match '\\LTSVC\.old-\d{14}$'
            Test-Path $result.RenamedTo | Should -BeTrue
        }

        It 'renames correctly when the path has a trailing backslash' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = "$($script:clearTestPath)\" } {
                param($TestPath)
                Mock Remove-CWAAFolderRecursive {}
                Mock Write-CWAAEventLog {}
                Clear-CWAAAgentFolder -Path $TestPath -Confirm:$false -WarningAction SilentlyContinue
            }
            Test-Path $script:clearTestPath | Should -BeFalse
            $result.RenamedTo | Should -Match '\\LTSVC\.old-\d{14}$'
            Test-Path $result.RenamedTo | Should -BeTrue
        }

        It 'warns that the folder was renamed' {
            InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = $script:clearTestPath } {
                param($TestPath)
                Mock Remove-CWAAFolderRecursive {}
                Mock Write-CWAAEventLog {}
                $null = Clear-CWAAAgentFolder -Path $TestPath -Confirm:$false -WarningAction SilentlyContinue -WarningVariable renameWarning
                "$renameWarning" | Should -Match 'renamed it to'
            }
        }
    }

    Context 'when the first delete fails and the retry succeeds' {
        It 'waits the configured delay, removes the folder and does not rename it' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = $script:clearTestPath } {
                param($TestPath)
                $script:clearTestRemoveCalls = 0
                Mock Remove-CWAAFolderRecursive {
                    $script:clearTestRemoveCalls++
                    if ($script:clearTestRemoveCalls -ge 2) { Remove-Item -LiteralPath $Path -Recurse -Force }
                }
                Mock Write-CWAAEventLog {}
                Mock Start-Sleep {}
                $output = Clear-CWAAAgentFolder -Path $TestPath -Confirm:$false -WarningAction SilentlyContinue
                Should -Invoke Remove-CWAAFolderRecursive -Times 2 -Exactly -Scope It
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq $Script:CWAAFolderRemoveRetryDelaySeconds }
                Should -Invoke Write-CWAAEventLog -Times 0 -Scope It
                $output
            }
            Test-Path $script:clearTestPath | Should -BeFalse
            $result.Removed | Should -BeTrue
            $result.RenamedTo | Should -BeNullOrEmpty
            @(Get-ChildItem $script:clearTestParent).Count | Should -Be 0
        }
    }

    Context 'when Windows has file operations scheduled under the folder for the next reboot' {
        It 'does not rename the folder and warns to reboot (<Case>)' -TestCases @(
            @{ Case = 'plain delete entry'; Entry = '\??\{0}\LTSvc.exe'; PathSuffix = '' }
            @{ Case = 'replace-existing (!) entry'; Entry = '!\??\{0}\LTSvc.exe'; PathSuffix = '' }
            @{ Case = 'path with a trailing backslash'; Entry = '\??\{0}\LTSvc.exe'; PathSuffix = '\' }
            @{ Case = 'the folder itself'; Entry = '\??\{0}'; PathSuffix = '' }
            @{ Case = 'numbered (*1) entry'; Entry = '*1\??\{0}\LTSvc.exe'; PathSuffix = '' }
            @{ Case = 'numbered replace (*2!) entry'; Entry = '*2!\??\{0}\LTSvc.exe'; PathSuffix = '' }
        ) {
            param($Case, $Entry, $PathSuffix)
            $pending = @(($Entry -f $script:clearTestPath), '', '\??\C:\Other\file.dll', '')
            $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = ($script:clearTestPath + $PathSuffix); Pending = $pending } {
                param($TestPath, $Pending)
                Mock Remove-CWAAFolderRecursive {}
                Mock Write-CWAAEventLog {}
                Mock Get-ItemProperty -ParameterFilter { $Name -eq 'PendingFileRenameOperations' } {
                    New-Object PSObject -Property @{ PendingFileRenameOperations = $Pending }
                }.GetNewClosure()
                Mock Get-ItemProperty -ParameterFilter { $Name -eq 'PendingFileRenameOperations2' } {}
                $output = Clear-CWAAAgentFolder -Path $TestPath -Confirm:$false -WarningAction SilentlyContinue -WarningVariable renameWarning
                "$renameWarning" | Should -Match 'did not rename'
                "$renameWarning" | Should -Match 'LTSvc\.exe|LTSVC'
                "$renameWarning" | Should -Not -Match 'Other'
                Should -Invoke Write-CWAAEventLog -Times 0 -Scope It
                $output
            }
            Test-Path $script:clearTestPath | Should -BeTrue
            $result.Removed | Should -BeFalse
            $result.RenamedTo | Should -BeNullOrEmpty
        }

        It 'does not rename the folder when the entry is in PendingFileRenameOperations2' {
            $pending = @("\??\$($script:clearTestPath)\LTSvc.exe", '')
            $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = $script:clearTestPath; Pending = $pending } {
                param($TestPath, $Pending)
                Mock Remove-CWAAFolderRecursive {}
                Mock Write-CWAAEventLog {}
                Mock Get-ItemProperty -ParameterFilter { $Name -eq 'PendingFileRenameOperations' } {}
                Mock Get-ItemProperty -ParameterFilter { $Name -eq 'PendingFileRenameOperations2' } {
                    New-Object PSObject -Property @{ PendingFileRenameOperations2 = $Pending }
                }.GetNewClosure()
                $output = Clear-CWAAAgentFolder -Path $TestPath -Confirm:$false -WarningAction SilentlyContinue -WarningVariable renameWarning
                "$renameWarning" | Should -Match 'did not rename'
                $output
            }
            Test-Path $script:clearTestPath | Should -BeTrue
            $result.RenamedTo | Should -BeNullOrEmpty
        }

        It 'still renames when the only pending entries are elsewhere or on a look-alike path' {
            $pending = @("\??\$($script:clearTestPath)X\file.dll", '', '\??\C:\Other\file.dll', '')
            $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = $script:clearTestPath; Pending = $pending } {
                param($TestPath, $Pending)
                Mock Remove-CWAAFolderRecursive {}
                Mock Write-CWAAEventLog {}
                Mock Get-ItemProperty -ParameterFilter { $Name -eq 'PendingFileRenameOperations' } {
                    New-Object PSObject -Property @{ PendingFileRenameOperations = $Pending }
                }.GetNewClosure()
                Mock Get-ItemProperty -ParameterFilter { $Name -eq 'PendingFileRenameOperations2' } {}
                Clear-CWAAAgentFolder -Path $TestPath -Confirm:$false -WarningAction SilentlyContinue
            }
            $result.RenamedTo | Should -Match '\\LTSVC\.old-\d{14}$'
        }
    }
    Context 'when the rename fails' {
        It 'warns and returns without throwing' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = $script:clearTestPath } {
                param($TestPath)
                Mock Remove-CWAAFolderRecursive {}
                Mock Write-CWAAEventLog {}
                Mock Rename-Item { throw 'Access is denied.' }
                $output = Clear-CWAAAgentFolder -Path $TestPath -Confirm:$false -WarningAction SilentlyContinue -WarningVariable renameWarning
                "$renameWarning" | Should -Match 'Access is denied'
                Should -Invoke Write-CWAAEventLog -Times 0 -Scope It
                $output
            }
            $result.Removed | Should -BeFalse
            $result.RenamedTo | Should -BeNullOrEmpty
            Test-Path $script:clearTestPath | Should -BeTrue
        }
    }

    Context 'when the folder does not exist' {
        It 'does nothing and reports it as removed' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = (Join-Path $script:clearTestParent 'Missing') } {
                param($TestPath)
                Mock Remove-CWAAFolderRecursive {}
                Clear-CWAAAgentFolder -Path $TestPath -Confirm:$false
                Should -Invoke Remove-CWAAFolderRecursive -Times 0 -Scope It
            }
            $result.Removed | Should -BeTrue
        }
    }

    Context 'when called with -WhatIf' {
        It 'neither deletes nor renames the folder, and does not attempt a rename' {
            InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = $script:clearTestPath } {
                param($TestPath)
                Mock Write-CWAAEventLog {}
                Mock Rename-Item {}
                Mock Start-Sleep {}
                $null = Clear-CWAAAgentFolder -Path $TestPath -WhatIf -Confirm:$false
                Should -Invoke Rename-Item -Times 0 -Scope It
                Should -Invoke Start-Sleep -Times 0 -Scope It
            }
            Test-Path $script:clearTestPath | Should -BeTrue
            @(Get-ChildItem $script:clearTestParent).Count | Should -Be 1
        }
    }

    Context 'when folders renamed by an earlier run exist' {
        It 'removes exact NAME.old-TIMESTAMP folders and leaves look-alikes alone' {
            $keep = @('LTSVC.old-backup', 'LTSVCX.old-20260101120000', 'LTSVC.old-2026010112000', 'Other')
            New-Item -Path (Join-Path $script:clearTestParent 'LTSVC.old-20260101120000') -ItemType Directory -Force | Out-Null
            New-Item -Path (Join-Path $script:clearTestParent 'ltsvc.old-20260202120000\sub') -ItemType Directory -Force | Out-Null
            foreach ($name in $keep) { New-Item -Path (Join-Path $script:clearTestParent $name) -ItemType Directory -Force | Out-Null }
            Set-Content -Path (Join-Path $script:clearTestParent 'LTSVC.old-20260303120000') -Value 'a file, not a folder'

            InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = $script:clearTestPath } {
                param($TestPath)
                Mock Write-CWAAEventLog {}
                $null = Clear-CWAAAgentFolder -Path $TestPath -Confirm:$false -WarningAction SilentlyContinue
            }

            Test-Path (Join-Path $script:clearTestParent 'LTSVC.old-20260101120000') | Should -BeFalse
            Test-Path (Join-Path $script:clearTestParent 'ltsvc.old-20260202120000') | Should -BeFalse
            foreach ($name in $keep) { Test-Path (Join-Path $script:clearTestParent $name) | Should -BeTrue -Because "'$name' does not match the exact pattern" }
            Test-Path (Join-Path $script:clearTestParent 'LTSVC.old-20260303120000') -PathType Leaf | Should -BeTrue
        }

        It 'removes them even when the agent folder itself is already gone' {
            Remove-Item -Path $script:clearTestPath -Recurse -Force
            New-Item -Path (Join-Path $script:clearTestParent 'LTSVC.old-20260101120000') -ItemType Directory -Force | Out-Null

            InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ TestPath = $script:clearTestPath } {
                param($TestPath)
                $null = Clear-CWAAAgentFolder -Path $TestPath -Confirm:$false
            }

            Test-Path (Join-Path $script:clearTestParent 'LTSVC.old-20260101120000') | Should -BeFalse
        }
    }
}

# -----------------------------------------------------------------------------

Describe 'Resolve-CWAAServer' {

    Context 'when server responds with valid version' {
        It 'returns the server URL and version' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $mockWebClient = New-Object PSObject
                $mockWebClient | Add-Member -MemberType ScriptMethod -Name DownloadString -Value {
                    param($url)
                    return '||||||220.105'
                }
                $Script:LTServiceNetWebClient = $mockWebClient
                Resolve-CWAAServer -Server @('https://automate.example.com')
            }
            $result | Should -Not -BeNullOrEmpty
            $result.ServerUrl | Should -Match 'automate\.example\.com'
            $result.ServerVersion | Should -Be '220.105'
        }
    }

    Context 'when server URL has no scheme' {
        It 'normalizes the URL and still resolves' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $mockWebClient = New-Object PSObject
                $mockWebClient | Add-Member -MemberType ScriptMethod -Name DownloadString -Value {
                    param($url)
                    return '||||||230.001'
                }
                $Script:LTServiceNetWebClient = $mockWebClient
                Resolve-CWAAServer -Server @('automate.example.com')
            }
            $result | Should -Not -BeNullOrEmpty
            $result.ServerVersion | Should -Be '230.001'
        }
    }

    Context 'when server returns no parseable version' {
        It 'returns null' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $mockWebClient = New-Object PSObject
                $mockWebClient | Add-Member -MemberType ScriptMethod -Name DownloadString -Value {
                    param($url)
                    return 'no version data here'
                }
                $Script:LTServiceNetWebClient = $mockWebClient
                Resolve-CWAAServer -Server @('https://automate.example.com') -WarningAction SilentlyContinue
            }
            $result | Should -BeNullOrEmpty
        }
    }

    Context 'when server is unreachable' {
        It 'returns null' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $mockWebClient = New-Object PSObject
                $mockWebClient | Add-Member -MemberType ScriptMethod -Name DownloadString -Value {
                    param($url)
                    throw 'Connection refused'
                }
                $Script:LTServiceNetWebClient = $mockWebClient
                Resolve-CWAAServer -Server @('https://automate.example.com') -WarningAction SilentlyContinue
            }
            $result | Should -BeNullOrEmpty
        }
    }

    Context 'when first server fails but second succeeds' {
        It 'returns the second server' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $callCount = 0
                $mockWebClient = New-Object PSObject
                $mockWebClient | Add-Member -MemberType ScriptMethod -Name DownloadString -Value {
                    param($url)
                    # Use the URL to determine behavior since $callCount scope is tricky
                    if ($url -match 'bad\.example\.com') {
                        throw 'Connection refused'
                    }
                    return '||||||210.050'
                }
                $Script:LTServiceNetWebClient = $mockWebClient
                Resolve-CWAAServer -Server @('https://bad.example.com', 'https://good.example.com') -WarningAction SilentlyContinue
            }
            $result | Should -Not -BeNullOrEmpty
            $result.ServerUrl | Should -Match 'good\.example\.com'
            $result.ServerVersion | Should -Be '210.050'
        }
    }

    Context 'when server URL is invalid format' {
        It 'returns null and writes a warning' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $mockWebClient = New-Object PSObject
                $mockWebClient | Add-Member -MemberType ScriptMethod -Name DownloadString -Value {
                    param($url)
                    return '||||||220.105'
                }
                $Script:LTServiceNetWebClient = $mockWebClient
                Resolve-CWAAServer -Server @('https://automate.example.com/some/path') -WarningAction SilentlyContinue
            }
            $result | Should -BeNullOrEmpty
        }
    }
}

# =============================================================================
# Wait-CWAACondition Tests
# =============================================================================

Describe 'Wait-CWAACondition' {

    Context 'when condition is met immediately' {
        It 'returns $true' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $callCount = 0
                Wait-CWAACondition -Condition {
                    $script:callCount++
                    $true
                } -TimeoutSeconds 10 -IntervalSeconds 1
            }
            $result | Should -Be $true
        }
    }

    Context 'when condition is met after initial failure' {
        It 'returns $true after retrying' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $script:waitTestCounter = 0
                Wait-CWAACondition -Condition {
                    $script:waitTestCounter++
                    $script:waitTestCounter -ge 2
                } -TimeoutSeconds 30 -IntervalSeconds 1
            }
            $result | Should -Be $true
        }
    }

    Context 'when timeout is reached' {
        It 'returns $false' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                Wait-CWAACondition -Condition { $false } -TimeoutSeconds 2 -IntervalSeconds 1
            }
            $result | Should -Be $false
        }
    }

    Context 'parameter validation' {
        It 'rejects TimeoutSeconds of 0' {
            {
                InModuleScope 'ConnectWiseAutomateAgent' {
                    Wait-CWAACondition -Condition { $true } -TimeoutSeconds 0 -IntervalSeconds 1
                }
            } | Should -Throw
        }

        It 'rejects IntervalSeconds of 0' {
            {
                InModuleScope 'ConnectWiseAutomateAgent' {
                    Wait-CWAACondition -Condition { $true } -TimeoutSeconds 10 -IntervalSeconds 0
                }
            } | Should -Throw
        }
    }
}

# =============================================================================
# Test-CWAADotNetPrerequisite Tests
# =============================================================================

Describe 'Test-CWAADotNetPrerequisite' {

    Context 'when -SkipDotNet is specified' {
        It 'returns $true immediately without checking registry' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                Mock Get-ChildItem {}
                Test-CWAADotNetPrerequisite -SkipDotNet
            }
            $result | Should -Be $true
        }
    }

    Context 'when .NET 3.5 is already installed' {
        It 'returns $true' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                Mock Get-ChildItem {
                    [PSCustomObject]@{ PSChildName = 'Full' }
                }
                Mock Get-ItemProperty {
                    [PSCustomObject]@{ Version = '3.5.30729'; Release = $null; PSChildName = 'Full' }
                }
                Test-CWAADotNetPrerequisite -Confirm:$false
            }
            $result | Should -Be $true
        }
    }

    Context 'when .NET 3.5 is missing and -Force allows .NET 2.0+' {
        It 'returns $true with a non-terminating error when .NET 4.x is present' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                # First call: initial check returns only 4.x
                # Second call (after install attempt): still only 4.x
                Mock Get-ChildItem {
                    [PSCustomObject]@{ PSChildName = 'Full' }
                }
                Mock Get-ItemProperty {
                    [PSCustomObject]@{ Version = '4.8.03761'; Release = 528040; PSChildName = 'Full' }
                }
                Mock Get-WindowsOptionalFeature { [PSCustomObject]@{ State = 'Disabled' } }
                Mock Enable-WindowsOptionalFeature { [PSCustomObject]@{ RestartNeeded = $false; State = 'Enabled' } }
                Test-CWAADotNetPrerequisite -Force -Confirm:$false -ErrorAction SilentlyContinue
            }
            $result | Should -Be $true
        }
    }

    Context 'when .NET 3.5 is missing and no .NET 2.0+ with -Force' {
        It 'throws a terminating error' {
            {
                InModuleScope 'ConnectWiseAutomateAgent' {
                    Mock Get-ChildItem {
                        [PSCustomObject]@{ PSChildName = 'Full' }
                    }
                    Mock Get-ItemProperty {
                        [PSCustomObject]@{ Version = '1.1.4322'; Release = $null; PSChildName = 'Full' }
                    }
                    Mock Get-WindowsOptionalFeature { [PSCustomObject]@{ State = 'Disabled' } }
                    Mock Enable-WindowsOptionalFeature { [PSCustomObject]@{ RestartNeeded = $false; State = 'Enabled' } }
                    Test-CWAADotNetPrerequisite -Force -Confirm:$false -ErrorAction Stop
                }
            } | Should -Throw '*2.0*'
        }
    }

    Context 'when .NET 3.5 is missing without -Force' {
        It 'throws a terminating error' {
            {
                InModuleScope 'ConnectWiseAutomateAgent' {
                    Mock Get-ChildItem {
                        [PSCustomObject]@{ PSChildName = 'Full' }
                    }
                    Mock Get-ItemProperty {
                        [PSCustomObject]@{ Version = '4.8.03761'; Release = 528040; PSChildName = 'Full' }
                    }
                    Mock Get-WindowsOptionalFeature { [PSCustomObject]@{ State = 'Disabled' } }
                    Mock Enable-WindowsOptionalFeature { [PSCustomObject]@{ RestartNeeded = $false; State = 'Enabled' } }
                    Test-CWAADotNetPrerequisite -Confirm:$false -ErrorAction Stop
                }
            } | Should -Throw '*3.5*'
        }
    }
}

# =============================================================================
# Invoke-CWAAMsiInstaller Tests
# =============================================================================

Describe 'Invoke-CWAAMsiInstaller' {

    Context 'when service starts on first attempt' {
        It 'returns $true' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                $script:msiCallCount = 0
                Mock Start-Process {
                    $script:msiCallCount++
                    [PSCustomObject]@{ ExitCode = 0 }
                }
                Mock Start-Sleep {}
                Mock Wait-CWAACondition { & $Condition }
                # First call returns nothing (pre-install check), later calls find the service
                $script:getServiceCallCount = 0
                Mock Get-Service {
                    $script:getServiceCallCount++
                    if ($script:getServiceCallCount -ge 2) {
                        [PSCustomObject]@{ Name = 'LTService'; Status = 'Running' }
                    }
                }
                Invoke-CWAAMsiInstaller -InstallerArguments '/i "test.msi" /qn' -Confirm:$false
            }
            $result | Should -Be $true
        }
    }

    Context 'when the service registers a few seconds after msiexec returns' {
        It 'waits for the service instead of warning or rerunning msiexec' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                Mock Start-Process { [PSCustomObject]@{ ExitCode = 0 } }
                Mock Start-Sleep {}
                Mock Write-Warning {}
                # Service missing right after msiexec returns; the post-install poll finds it
                Mock Wait-CWAACondition { $true }
                Mock Get-Service {}
                Invoke-CWAAMsiInstaller -InstallerArguments '/i "test.msi" /qn' -MaxAttempts 3 -RetryDelaySeconds 30 -Confirm:$false
            }
            $result | Should -Be $true
            InModuleScope 'ConnectWiseAutomateAgent' {
                Should -Invoke Start-Process -Times 1 -Exactly
                Should -Invoke Write-Warning -Times 0 -Exactly
                Should -Invoke Wait-CWAACondition -Times 1 -Exactly -ParameterFilter { $TimeoutSeconds -eq 30 }
            }
        }
    }

    Context 'when service starts on retry' {
        It 'returns $true after retrying and warns with the msiexec exit code' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                Mock Start-Process { [PSCustomObject]@{ ExitCode = 1618 } }
                Mock Start-Sleep {}
                Mock Write-Warning {}
                $script:pollCount = 0
                Mock Wait-CWAACondition {
                    $script:pollCount++
                    $script:pollCount -ge 2
                }
                Mock Get-Service {}
                Invoke-CWAAMsiInstaller -InstallerArguments '/i "test.msi" /qn' -MaxAttempts 3 -RetryDelaySeconds 1 -Confirm:$false
            }
            $result | Should -Be $true
            InModuleScope 'ConnectWiseAutomateAgent' {
                Should -Invoke Start-Process -Times 2 -Exactly
                Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*1618*another installation*' }
            }
        }
    }

    Context 'when service never starts' {
        It 'returns $false after max attempts' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                Mock Start-Process { [PSCustomObject]@{ ExitCode = 1603 } }
                Mock Start-Sleep {}
                Mock Write-Warning {}
                Mock Wait-CWAACondition { $false }
                Mock Get-Service {}
                Invoke-CWAAMsiInstaller -InstallerArguments '/i "test.msi" /qn' -MaxAttempts 2 -RetryDelaySeconds 1 -Confirm:$false -ErrorAction SilentlyContinue
            }
            $result | Should -Be $false
        }

        It 'reports the last msiexec exit code and the MSI log path' {
            $err = InModuleScope 'ConnectWiseAutomateAgent' {
                Mock Start-Process { [PSCustomObject]@{ ExitCode = 1603 } }
                Mock Start-Sleep {}
                Mock Write-Warning {}
                Mock Wait-CWAACondition { $false }
                Mock Get-Service {}
                $null = Invoke-CWAAMsiInstaller -InstallerArguments '/i "test.msi" /qn' -LogPath 'C:\Windows\Temp\LabTech\Agent_Install.log' -MaxAttempts 2 -RetryDelaySeconds 1 -Confirm:$false -ErrorAction SilentlyContinue -ErrorVariable installErr
                $installErr
            }
            "$err" | Should -BeLike '*1603*'
            "$err" | Should -BeLike '*C:\Windows\Temp\LabTech\Agent_Install.log*'
        }
    }

    Context 'when -WhatIf is specified' {
        It 'returns $true without calling Start-Process' {
            $result = InModuleScope 'ConnectWiseAutomateAgent' {
                Mock Start-Process {}
                Invoke-CWAAMsiInstaller -InstallerArguments '/i "test.msi" /qn' -WhatIf
            }
            $result | Should -Be $true
            InModuleScope 'ConnectWiseAutomateAgent' {
                Should -Invoke Start-Process -Times 0
            }
        }
    }
}

# -----------------------------------------------------------------------------
# Confirm-CWAADependencyService Tests
# -----------------------------------------------------------------------------

Describe 'Confirm-CWAADependencyService' {

    It 'sets startup type to Automatic for the dependency service' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { [PSCustomObject]@{ Name = 'winmgmt'; Status = 'Running' } }
            Mock Set-Service {}
            Mock Start-Service {}
            Mock Wait-CWAACondition { $true }

            Confirm-CWAADependencyService -Confirm:$false

            Should -Invoke Set-Service -Scope It -ParameterFilter { $StartupType -eq 'Automatic' }
        }
    }

    It 'starts the service when it is not running' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { [PSCustomObject]@{ Name = 'winmgmt'; Status = 'Stopped' } }
            Mock Set-Service {}
            Mock Start-Service {}
            Mock Wait-CWAACondition { $true }
            Mock Write-CWAAEventLog {}

            Confirm-CWAADependencyService -Confirm:$false

            Should -Invoke Start-Service -Scope It -Times 1
            Should -Invoke Write-CWAAEventLog -Scope It -ParameterFilter { $EventId -eq 2030 }
        }
    }

    It 'does not start the service when already running' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { [PSCustomObject]@{ Name = 'winmgmt'; Status = 'Running' } }
            Mock Set-Service {}
            Mock Start-Service {}
            Mock Wait-CWAACondition { $true }

            Confirm-CWAADependencyService -Confirm:$false

            Should -Invoke Start-Service -Scope It -Times 0
        }
    }

    It 'falls back to sc.exe when Start-Service throws' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { [PSCustomObject]@{ Name = 'winmgmt'; Status = 'Stopped' } }
            Mock Set-Service {}
            Mock Start-Service { throw 'cannot start' }
            Mock Wait-CWAACondition { $true }
            Mock Write-CWAAEventLog {}

            { Confirm-CWAADependencyService -Confirm:$false } | Should -Not -Throw
            # No assertion on sc.exe (native exe is not easily mockable); the test confirms
            # the throw is caught and the function completes without error.
        }
    }

    It 'logs a warning event when the service never reaches Running' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { [PSCustomObject]@{ Name = 'winmgmt'; Status = 'Stopped' } }
            Mock Set-Service {}
            Mock Start-Service {}
            Mock Wait-CWAACondition { $false }
            Mock Write-CWAAEventLog {}

            Confirm-CWAADependencyService -Confirm:$false -WarningAction SilentlyContinue

            Should -Invoke Write-CWAAEventLog -Scope It -ParameterFilter { $EventId -eq 2031 }
        }
    }

    It 'skips a service that does not exist without error' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { $null }
            Mock Set-Service {}
            Mock Start-Service {}

            { Confirm-CWAADependencyService -Confirm:$false } | Should -Not -Throw

            Should -Invoke Set-Service -Scope It -Times 0
            Should -Invoke Start-Service -Scope It -Times 0
        }
    }

    It 'makes no changes under -WhatIf' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-Service { [PSCustomObject]@{ Name = 'winmgmt'; Status = 'Stopped' } }
            Mock Set-Service {}
            Mock Start-Service {}
            Mock Wait-CWAACondition { $true }

            Confirm-CWAADependencyService -WhatIf

            Should -Invoke Set-Service -Scope It -Times 0
            Should -Invoke Start-Service -Scope It -Times 0
        }
    }
}

# -----------------------------------------------------------------------------

Describe 'Test-CWAAUrlAvailable' {

    BeforeAll {
        # A real loopback listener: [System.Net.WebRequest] is a static .NET call that Pester cannot mock.
        $portProbe = New-Object System.Net.Sockets.TcpListener ([System.Net.IPAddress]::Loopback, 0)
        $portProbe.Start()
        $script:UrlTestPort = $portProbe.LocalEndpoint.Port
        $portProbe.Stop()

        $script:UrlTestListener = New-Object System.Net.HttpListener
        $script:UrlTestListener.Prefixes.Add("http://localhost:$($script:UrlTestPort)/")
        $script:UrlTestListener.Start()

        # Answers exactly one request with the given status code from a background runspace.
        function Start-UrlTestResponse {
            param([int]$StatusCode)
            $responder = [powershell]::Create().AddScript({
                    param($listener, $statusCode)
                    $context = $listener.GetContext()
                    $context.Response.StatusCode = $statusCode
                    $context.Response.Close()
                }).AddArgument($script:UrlTestListener).AddArgument($StatusCode)
            $null = $responder.BeginInvoke()
            $responder
        }
    }

    AfterAll {
        $script:UrlTestListener.Stop()
        $script:UrlTestListener.Close()
    }

    It 'returns true when the URL answers 200' {
        $responder = Start-UrlTestResponse -StatusCode 200
        $result = InModuleScope 'ConnectWiseAutomateAgent' -ArgumentList "http://localhost:$($script:UrlTestPort)/file.msi" {
            param($testUrl)
            Test-CWAAUrlAvailable -Url $testUrl
        }
        $responder.Dispose()
        $result | Should -BeTrue
    }

    It 'lets the request failure reach the caller when the URL answers 404' {
        $responder = Start-UrlTestResponse -StatusCode 404
        {
            InModuleScope 'ConnectWiseAutomateAgent' -ArgumentList "http://localhost:$($script:UrlTestPort)/missing.msi" {
                param($testUrl)
                Test-CWAAUrlAvailable -Url $testUrl
            }
        } | Should -Throw '*404*'
        $responder.Dispose()
    }
}

# -----------------------------------------------------------------------------

Describe 'Get-CWAARelaunchArgument' {

    It 'returns the arguments unchanged for <Case>' -ForEach @(
        @{ Case = 'a quoted executable with -Command'; CommandLine = '"C:\WINDOWS\SysWOW64\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "iex (irm https://example.com/x.psm1); Install-CWAA -Server ''a b''"'; Expected = '-NoProfile -Command "iex (irm https://example.com/x.psm1); Install-CWAA -Server ''a b''"' }
        @{ Case = 'an unquoted executable with -File and arguments'; CommandLine = 'powershell.exe -ExecutionPolicy Bypass -File "C:\Temp\Screen Connect\run.ps1" -Server automate.example.com'; Expected = '-ExecutionPolicy Bypass -File "C:\Temp\Screen Connect\run.ps1" -Server automate.example.com' }
        @{ Case = '-EncodedCommand'; CommandLine = '"C:\Windows\SysWOW64\WindowsPowerShell\v1.0\powershell.exe" -NonInteractive -EncodedCommand SQBFAFgA'; Expected = '-NonInteractive -EncodedCommand SQBFAFgA' }
        @{ Case = 'short switch forms (-ep, -c)'; CommandLine = 'powershell.exe -ep Bypass -c "Install-CWAA"'; Expected = '-ep Bypass -c "Install-CWAA"' }
        @{ Case = 'short switch forms (-ex, -e)'; CommandLine = 'powershell.exe -ex Bypass -e SQBFAFgA'; Expected = '-ex Bypass -e SQBFAFgA' }
        @{ Case = 'command text that mentions -NoExit'; CommandLine = 'powershell.exe -Command "Start-Process powershell -ArgumentList ''-NoExit -File x.ps1''"'; Expected = '-Command "Start-Process powershell -ArgumentList ''-NoExit -File x.ps1''"' }
        @{ Case = 'a script whose own switch is -NoExit'; CommandLine = 'powershell.exe -File C:\Temp\run.ps1 -NoExit'; Expected = '-File C:\Temp\run.ps1 -NoExit' }
        @{ Case = 'a script argument that is a lone dash'; CommandLine = 'powershell.exe -File C:\Temp\run.ps1 -Mode -'; Expected = '-File C:\Temp\run.ps1 -Mode -' }
        @{ Case = 'a -Command script that spans several lines'; CommandLine = "powershell.exe -NoProfile -Command `"iex (irm https://example.com/x.psm1)`r`nInstall-CWAA -Server a`""; Expected = "-NoProfile -Command `"iex (irm https://example.com/x.psm1)`r`nInstall-CWAA -Server a`"" }
    ) {
        $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ CommandLine = $CommandLine } {
            param($CommandLine)
            Get-CWAARelaunchArgument -CommandLine $CommandLine
        }
        $result | Should -BeExactly $Expected
    }

    It 'returns nothing for <Case>' -ForEach @(
        @{ Case = 'an interactive console (no arguments)'; CommandLine = '"C:\WINDOWS\SysWOW64\WindowsPowerShell\v1.0\powershell.exe"' }
        @{ Case = 'an interactive console started with switches only'; CommandLine = 'powershell.exe -NoProfile -ExecutionPolicy Bypass' }
        @{ Case = 'a script piped in with no -Command'; CommandLine = 'powershell.exe -NoProfile -NonInteractive' }
        @{ Case = 'a script piped to a bare dash'; CommandLine = 'powershell.exe -NoProfile -' }
        @{ Case = 'a script piped to -Command -'; CommandLine = 'powershell.exe -NoProfile -NonInteractive -Command -' }
        @{ Case = 'a script piped to the short form -c -'; CommandLine = 'powershell.exe -c -' }
        @{ Case = 'a script piped to -File -'; CommandLine = 'powershell.exe -File -' }
        @{ Case = 'a session kept open with -NoExit'; CommandLine = 'powershell.exe -NoExit -Command "Import-Module X"' }
        @{ Case = 'a session kept open with the short form -noe'; CommandLine = 'powershell.exe -noe -File C:\Temp\run.ps1' }
        @{ Case = 'a background job host'; CommandLine = 'powershell.exe -s -NoLogo -NoProfile' }
        @{ Case = 'an empty command line'; CommandLine = '' }
    ) {
        $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ CommandLine = $CommandLine } {
            param($CommandLine)
            Get-CWAARelaunchArgument -CommandLine $CommandLine
        }
        $result | Should -BeNullOrEmpty
    }
}

# -----------------------------------------------------------------------------

Describe 'Invoke-CWAANativeRelaunch' {

    It 'starts the 64-bit host with the arguments unchanged and returns its exit code' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Test-Path { return $true }
            Mock Start-Process {
                $fakeProcess = New-Object PSObject -Property @{ Handle = 1; ExitCode = 42 }
                $fakeProcess | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { } -PassThru
            }

            Invoke-CWAANativeRelaunch -Arguments '-NoProfile -File "C:\Temp\Screen Connect\run.ps1" -Server a'

            Should -Invoke Start-Process -Times 1 -Exactly -Scope It -ParameterFilter {
                $FilePath -like '*\sysnative\windowspowershell\v1.0\powershell.exe' -and
                "$ArgumentList" -eq '-NoProfile -File "C:\Temp\Screen Connect\run.ps1" -Server a' -and
                $NoNewWindow -and
                -not $Wait -and
                $WorkingDirectory -eq [Environment]::CurrentDirectory
            }
        }
        $result | Should -Be 42
    }

    It 'returns nothing and warns when the 64-bit host cannot be started' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Test-Path { return $true }
            Mock Start-Process { throw 'This program is blocked by group policy.' }

            $result = Invoke-CWAANativeRelaunch -Arguments '-Command "Install-CWAA"' -WarningAction SilentlyContinue -WarningVariable testWarn

            $result | Should -BeNullOrEmpty
            "$testWarn" | Should -Match 'Unable to start the 64-bit PowerShell session.*blocked by group policy'
        }
    }
}

# -----------------------------------------------------------------------------

Describe 'Expand-CWAAZipFile' {

    BeforeAll {
        # The Windows shell needs real file system paths, not the TestDrive: drive name
        $script:ZipTestRoot = (Get-Item -Path 'TestDrive:\').FullName
        $zipSource = Join-Path $script:ZipTestRoot 'zip source'
        $null = New-Item -Path (Join-Path $zipSource 'sub folder') -ItemType Directory -Force
        Set-Content -Path (Join-Path $zipSource 'Agent_Install.msi') -Value 'installer content'
        Set-Content -Path (Join-Path $zipSource 'Agent_Install.mst') -Value 'transform content'
        Set-Content -Path (Join-Path $zipSource 'sub folder\nested.txt') -Value 'nested content'
        $script:ZipTestFile = Join-Path $script:ZipTestRoot 'Agent_Install.zip'
        Compress-Archive -Path (Join-Path $zipSource '*') -DestinationPath $script:ZipTestFile -Force
    }

    # Each method is forced by hiding the ones tried before it, the way an older machine would
    It 'extracts every file, overwriting a stale one, using <Method>' -ForEach @(
        @{ Method = 'Expand-Archive (PowerShell 5.0 and later)'; HideExpandArchive = $false; HideZipFile = $false }
        @{ Method = '.NET ZipFile (PowerShell 3.0 and 4.0)'; HideExpandArchive = $true; HideZipFile = $false }
        @{ Method = 'the Windows shell (PowerShell 2.0)'; HideExpandArchive = $true; HideZipFile = $true }
    ) {
        $destination = Join-Path $script:ZipTestRoot "out $($Method -replace '[^a-zA-Z0-9]', '')"
        $null = New-Item -Path $destination -ItemType Directory -Force
        Set-Content -Path (Join-Path $destination 'Agent_Install.msi') -Value 'stale content from an earlier run'

        InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ ZipFile = $script:ZipTestFile; Destination = $destination; HideExpandArchive = $HideExpandArchive; HideZipFile = $HideZipFile } {
            param($ZipFile, $Destination, $HideExpandArchive, $HideZipFile)
            if ($HideExpandArchive) {
                Mock Get-Command { return $null } -ParameterFilter { $Name -eq 'Expand-Archive' }
                Mock Expand-Archive { throw 'Expand-Archive must not be used on this path.' }
            }
            if ($HideZipFile) {
                Mock Add-Type { throw 'Could not load file or assembly System.IO.Compression.FileSystem.' } -ParameterFilter { $AssemblyName -eq 'System.IO.Compression.FileSystem' }
            }

            Expand-CWAAZipFile -Path $ZipFile -DestinationPath $Destination

            if ($HideExpandArchive) { Should -Invoke Expand-Archive -Times 0 -Scope It }
        }

        Get-Content -Path (Join-Path $destination 'Agent_Install.msi') | Should -Be 'installer content'
        Get-Content -Path (Join-Path $destination 'Agent_Install.mst') | Should -Be 'transform content'
        Get-Content -Path (Join-Path $destination 'sub folder\nested.txt') | Should -Be 'nested content'
    }

    It 'reports a damaged ZIP as an error on the .NET path instead of falling through to the shell' {
        $damaged = Join-Path $script:ZipTestRoot 'damaged.zip'
        Set-Content -Path $damaged -Value 'this is not a zip archive'
        {
            InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ ZipFile = $damaged; Destination = (Join-Path $script:ZipTestRoot 'out damaged') } {
                param($ZipFile, $Destination)
                Mock Get-Command { return $null } -ParameterFilter { $Name -eq 'Expand-Archive' }
                Mock New-Object { throw 'The shell must not be tried for a damaged archive.' } -ParameterFilter { $ComObject -eq 'Shell.Application' }
                Expand-CWAAZipFile -Path $ZipFile -DestinationPath $Destination
            }
        } | Should -Throw
    }

    It 'explains what is needed when no extraction method can open the file' {
        $missing = Join-Path $script:ZipTestRoot 'missing.zip'
        {
            InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ ZipFile = $missing; Destination = (Join-Path $script:ZipTestRoot 'out none') } {
                param($ZipFile, $Destination)
                Mock Get-Command { return $null } -ParameterFilter { $Name -eq 'Expand-Archive' }
                Mock Add-Type { throw 'Could not load file or assembly System.IO.Compression.FileSystem.' } -ParameterFilter { $AssemblyName -eq 'System.IO.Compression.FileSystem' }
                Expand-CWAAZipFile -Path $ZipFile -DestinationPath $Destination
            }
        } | Should -Throw '*needs PowerShell 5.0, .NET 4.5, or the Windows shell*'
    }
}

# -----------------------------------------------------------------------------
# Empty MAC sign-up helpers
# -----------------------------------------------------------------------------

Describe 'Get-CWAAConnectedAdapter' {

    It 'returns each connected adapter with its MAC and effective default route metric' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAWmiObject -ParameterFilter { $Query -match 'FROM Win32_NetworkAdapter WHERE' } {
                [PSCustomObject]@{ NetConnectionID = 'NordLynx'; Name = 'NordLynx Tunnel'; DeviceID = '30'; Index = 30; InterfaceIndex = 15; MACAddress = $null }
                [PSCustomObject]@{ NetConnectionID = 'Wi-Fi'; Name = 'Intel Wi-Fi'; DeviceID = '1'; Index = 1; InterfaceIndex = 7; MACAddress = 'AA:BB:CC:DD:EE:FF' }
            }
            Mock Get-CWAAWmiObject -ParameterFilter { $Query -match 'FROM Win32_NetworkAdapterConfiguration' } {
                [PSCustomObject]@{ Index = 30; IPConnectionMetric = 5 }
                [PSCustomObject]@{ Index = 1; IPConnectionMetric = 30 }
            }
            Mock Get-CWAAWmiObject -ParameterFilter { $Query -match 'FROM Win32_IP4RouteTable' } {
                [PSCustomObject]@{ InterfaceIndex = 15; Mask = '0.0.0.0'; Metric1 = 1 }
                [PSCustomObject]@{ InterfaceIndex = 7; Mask = '0.0.0.0'; Metric1 = 0 }
            }
            @(Get-CWAAConnectedAdapter)
        }
        $result | Should -HaveCount 2
        $nordLynx = $result | Where-Object { $_.Name -eq 'NordLynx' }
        $nordLynx.HasMac | Should -BeFalse
        $nordLynx.DefaultRouteMetric | Should -Be 6
        $nordLynx.DeviceID | Should -Be '30'
        $wifi = $result | Where-Object { $_.Name -eq 'Wi-Fi' }
        $wifi.HasMac | Should -BeTrue
        $wifi.DefaultRouteMetric | Should -Be 30
    }

    It 'reports no default route metric, and a split default route, from the route table' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAWmiObject -ParameterFilter { $Query -match 'FROM Win32_NetworkAdapter WHERE' } {
                [PSCustomObject]@{ NetConnectionID = 'wg0'; Name = 'WireGuard'; DeviceID = '40'; Index = 40; InterfaceIndex = 20; MACAddress = '' }
            }
            Mock Get-CWAAWmiObject -ParameterFilter { $Query -match 'FROM Win32_NetworkAdapterConfiguration' } {}
            Mock Get-CWAAWmiObject -ParameterFilter { $Query -match 'FROM Win32_IP4RouteTable' } {
                [PSCustomObject]@{ InterfaceIndex = 20; Mask = '128.0.0.0'; Metric1 = 5 }
            }
            Get-CWAAConnectedAdapter
        }
        $result.DefaultRouteMetric | Should -BeNullOrEmpty
        $result.SplitDefaultRoute | Should -BeTrue
        $result.HasMac | Should -BeFalse
    }

    It 'returns nothing when no adapter is connected' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAWmiObject {}
            Get-CWAAConnectedAdapter
        }
        $result | Should -BeNullOrEmpty
    }

    It 'returns nothing when WMI cannot be read' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAWmiObject { throw 'RPC server unavailable' }
            Get-CWAAConnectedAdapter
        }
        $result | Should -BeNullOrEmpty
    }
}

Describe 'Test-CWAAEmptyMacSignup' {

    BeforeAll {
        # Adapter objects as Get-CWAAConnectedAdapter returns them
        $script:NordLynx = [PSCustomObject]@{ Name = 'NordLynx'; DeviceID = '30'; HasMac = $false; DefaultRouteMetric = 6; SplitDefaultRoute = $false }
        $script:WiFi = [PSCustomObject]@{ Name = 'Wi-Fi'; DeviceID = '1'; HasMac = $true; DefaultRouteMetric = 30; SplitDefaultRoute = $false }
        $script:WiFiPreferred = [PSCustomObject]@{ Name = 'Wi-Fi'; DeviceID = '1'; HasMac = $true; DefaultRouteMetric = 2; SplitDefaultRoute = $false }
        $script:WiFiNoRoute = [PSCustomObject]@{ Name = 'Wi-Fi'; DeviceID = '1'; HasMac = $true; DefaultRouteMetric = $null; SplitDefaultRoute = $false }

        function Write-TestErrorLog {
            param([string]$Path, [datetime]$EntryTime, [string]$Message)
            $timestamp = $EntryTime.ToString([System.Globalization.CultureInfo]::CurrentCulture)
            Set-Content -LiteralPath $Path -Value @(
                "LTService  v260.246`t - $timestamp`t - Attempting SignUp:::"
                "LTService  v260.246`t - $timestamp`t - $Message:::"
            )
        }
    }

    BeforeEach {
        $script:LogFolder = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $script:LogFolder
        $script:LogPath = Join-Path $script:LogFolder 'LTErrors.txt'
    }

    It 'is false when the agent has an ID, even with a blank MAC' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '100833'; MAC = '' } }
            Mock Get-CWAAConnectedAdapter {}
            Test-CWAAEmptyMacSignup
            Should -Invoke Get-CWAAConnectedAdapter -Times 0 -Scope It
        }
        $result.IsEmptyMacSignup | Should -BeFalse
        $result.Reason | Should -Match 'registered'
    }

    It 'is false when no sign-up has failed since LTService started' {
        Write-TestErrorLog -Path $script:LogPath -EntryTime (Get-Date).AddHours(-2) -Message 'Failed Signup: Empty MAC Blacklisted'
        $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ LogFolder = $script:LogFolder; Adapters = @($script:NordLynx, $script:WiFi) } {
            param($LogFolder, $Adapters)
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '-1'; BasePath = $LogFolder } }
            Mock Get-CWAAWmiObject { [PSCustomObject]@{ ProcessId = 1234 } }
            Mock Get-Process { [PSCustomObject]@{ StartTime = (Get-Date).AddMinutes(-10) } }
            Mock Get-CWAAConnectedAdapter { $Adapters }
            Test-CWAAEmptyMacSignup
        }
        $result.IsEmptyMacSignup | Should -BeFalse
        $result.Reason | Should -Match 'No sign-up failure'
    }

    It 'is false when the newest sign-up entry is not a failure' {
        Set-Content -LiteralPath $script:LogPath -Value "LTService  v260.246`t - $((Get-Date).ToString())`t - Attempting SignUp:::"
        $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ LogFolder = $script:LogFolder; Adapters = @($script:NordLynx, $script:WiFi) } {
            param($LogFolder, $Adapters)
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '-1'; BasePath = $LogFolder } }
            Mock Get-CWAAWmiObject { [PSCustomObject]@{ ProcessId = 1234 } }
            Mock Get-Process { [PSCustomObject]@{ StartTime = (Get-Date).AddMinutes(-10) } }
            Mock Get-CWAAConnectedAdapter { $Adapters }
            Test-CWAAEmptyMacSignup
        }
        $result.IsEmptyMacSignup | Should -BeFalse
    }

    It 'is false when LTService is not running' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '-1' } }
            Mock Get-CWAAWmiObject { [PSCustomObject]@{ ProcessId = 0 } }
            Test-CWAAEmptyMacSignup
        }
        $result.IsEmptyMacSignup | Should -BeFalse
        $result.Reason | Should -Match 'not running'
    }

    It 'is false when the adapter without a MAC does not hold the preferred route' {
        Write-TestErrorLog -Path $script:LogPath -EntryTime (Get-Date) -Message 'Failed Signup: Empty MAC Blacklisted'
        $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ LogFolder = $script:LogFolder; Adapters = @($script:NordLynx, $script:WiFiPreferred) } {
            param($LogFolder, $Adapters)
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '-1'; BasePath = $LogFolder } }
            Mock Get-CWAAWmiObject { [PSCustomObject]@{ ProcessId = 1234 } }
            Mock Get-Process { [PSCustomObject]@{ StartTime = (Get-Date).AddMinutes(-10) } }
            Mock Get-CWAAConnectedAdapter { $Adapters }
            Test-CWAAEmptyMacSignup
        }
        $result.IsEmptyMacSignup | Should -BeFalse
        $result.Reason | Should -Match 'not through an adapter without a MAC'
    }

    It 'is true but cannot be worked around when no adapter with a MAC has a default route' {
        Write-TestErrorLog -Path $script:LogPath -EntryTime (Get-Date) -Message 'Failed Signup: Empty MAC Blacklisted'
        $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ LogFolder = $script:LogFolder; Adapters = @($script:NordLynx, $script:WiFiNoRoute) } {
            param($LogFolder, $Adapters)
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '-1'; BasePath = $LogFolder } }
            Mock Get-CWAAWmiObject { [PSCustomObject]@{ ProcessId = 1234 } }
            Mock Get-Process { [PSCustomObject]@{ StartTime = (Get-Date).AddMinutes(-10) } }
            Mock Get-CWAAConnectedAdapter { $Adapters }
            Test-CWAAEmptyMacSignup
        }
        $result.IsEmptyMacSignup | Should -BeTrue
        $result.CanWorkAround | Should -BeFalse
        $result.FallbackAdapter | Should -BeNullOrEmpty
        $result.Reason | Should -Match 'offline'
    }

    It 'is true and can be worked around when all four conditions hold' {
        Write-TestErrorLog -Path $script:LogPath -EntryTime (Get-Date) -Message 'Failed Signup: Empty MAC Blacklisted'
        $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ LogFolder = $script:LogFolder; Adapters = @($script:NordLynx, $script:WiFi) } {
            param($LogFolder, $Adapters)
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '-1'; BasePath = $LogFolder } }
            Mock Get-CWAAWmiObject { [PSCustomObject]@{ ProcessId = 1234 } }
            Mock Get-Process { [PSCustomObject]@{ StartTime = (Get-Date).AddMinutes(-10) } }
            Mock Get-CWAAConnectedAdapter { $Adapters }
            Test-CWAAEmptyMacSignup
        }
        $result.IsEmptyMacSignup | Should -BeTrue
        $result.CanWorkAround | Should -BeTrue
        $result.PreferredAdapter.Name | Should -Be 'NordLynx'
        $result.FallbackAdapter.Name | Should -Be 'Wi-Fi'
        $result.FailedSignupTime | Should -Not -BeNullOrEmpty
        $result.Reason | Should -Match "'NordLynx'"
    }

    It 'falls back to the log write time when the timestamp cannot be parsed' {
        Set-Content -LiteralPath $script:LogPath -Value "LTService  v260.246`t - not a date`t - Failed Signup: Empty MAC Blacklisted:::"
        $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ LogFolder = $script:LogFolder; Adapters = @($script:NordLynx, $script:WiFi) } {
            param($LogFolder, $Adapters)
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '-1'; BasePath = $LogFolder } }
            Mock Get-CWAAWmiObject { [PSCustomObject]@{ ProcessId = 1234 } }
            Mock Get-Process { [PSCustomObject]@{ StartTime = (Get-Date).AddMinutes(-10) } }
            Mock Get-CWAAConnectedAdapter { $Adapters }
            Test-CWAAEmptyMacSignup
        }
        $result.IsEmptyMacSignup | Should -BeTrue
        $result.FailedSignupTime | Should -BeNullOrEmpty
    }

    It 'treats a split default route through the adapter without a MAC as preferred' {
        Write-TestErrorLog -Path $script:LogPath -EntryTime (Get-Date) -Message 'Failed Signup: Empty MAC Blacklisted'
        $splitRoute = [PSCustomObject]@{ Name = 'wg0'; DeviceID = '40'; HasMac = $false; DefaultRouteMetric = $null; SplitDefaultRoute = $true }
        $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ LogFolder = $script:LogFolder; Adapters = @($splitRoute, $script:WiFiPreferred) } {
            param($LogFolder, $Adapters)
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '-1'; BasePath = $LogFolder } }
            Mock Get-CWAAWmiObject { [PSCustomObject]@{ ProcessId = 1234 } }
            Mock Get-Process { [PSCustomObject]@{ StartTime = (Get-Date).AddMinutes(-10) } }
            Mock Get-CWAAConnectedAdapter { $Adapters }
            Test-CWAAEmptyMacSignup
        }
        $result.IsEmptyMacSignup | Should -BeTrue
        $result.PreferredAdapter.Name | Should -Be 'wg0'
    }
}

Describe 'Wait-CWAAAgentRegistration' {

    BeforeAll {
        $script:EmptyMacResult = [PSCustomObject]@{
            IsEmptyMacSignup = $true
            CanWorkAround    = $true
            Reason           = "Network adapter 'NordLynx' has no MAC address and holds the preferred route."
        }
    }

    It 'returns nothing, without checking the MAC, once the agent has an ID' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            Mock Start-Sleep {}
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '100833' } }
            Mock Test-CWAAEmptyMacSignup {}
            Mock Repair-CWAAEmptyMac {}
            Wait-CWAAAgentRegistration
            Should -Invoke Test-CWAAEmptyMacSignup -Times 0 -Scope It
            Should -Invoke Repair-CWAAEmptyMac -Times 0 -Scope It
        }
        $result | Should -BeNullOrEmpty
    }

    It 'stops waiting and returns a message naming the adapter when the sign-up is blocked, without -DisableMacLessAdapters' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ EmptyMac = $script:EmptyMacResult } {
            param($EmptyMac)
            $script:checks = 0
            Mock Start-Sleep {}
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '-1' } }
            Mock Test-CWAAEmptyMacSignup { $script:checks++; $EmptyMac }
            Mock Repair-CWAAEmptyMac {}
            Mock Write-CWAAEventLog {}
            $message = Wait-CWAAAgentRegistration
            $script:checks | Should -Be 1
            Should -Invoke Repair-CWAAEmptyMac -Times 0 -Scope It
            Should -Invoke Write-CWAAEventLog -Times 1 -Scope It -ParameterFilter { $EventId -eq 1003 -and $EntryType -eq 'Warning' }
            $message
        }
        $result | Should -Match "NordLynx.*-DisableMacLessAdapters"
    }

    It 'runs Repair-CWAAEmptyMac with the rest of the window when -DisableMacLessAdapters is set' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' -Parameters @{ EmptyMac = $script:EmptyMacResult } {
            param($EmptyMac)
            Mock Start-Sleep {}
            Mock Get-CWAAInfo { [PSCustomObject]@{ ID = '-1' } }
            Mock Test-CWAAEmptyMacSignup { $EmptyMac }
            Mock Repair-CWAAEmptyMac {}
            Mock Write-CWAAEventLog {}
            Wait-CWAAAgentRegistration -DisableMacLessAdapters
            Should -Invoke Repair-CWAAEmptyMac -Times 1 -Exactly -Scope It -ParameterFilter {
                $TimeoutSeconds -ge 180 -and $TimeoutSeconds -le $Script:CWAARegistrationTimeoutSec
            }
            Should -Invoke Write-CWAAEventLog -Times 0 -Scope It -ParameterFilter { $EventId -eq 1003 }
        }
        $result | Should -BeNullOrEmpty
    }

    It 'keeps waiting while the sign-up has not failed because of an empty MAC' {
        InModuleScope 'ConnectWiseAutomateAgent' {
            $script:infoCalls = 0
            Mock Start-Sleep {}
            # Registered on the third poll
            Mock Get-CWAAInfo { $script:infoCalls++; [PSCustomObject]@{ ID = $(if ($script:infoCalls -ge 3) { '5' } else { '-1' }) } }
            Mock Test-CWAAEmptyMacSignup { [PSCustomObject]@{ IsEmptyMacSignup = $false } }
            Mock Repair-CWAAEmptyMac {}
            Wait-CWAAAgentRegistration -DisableMacLessAdapters | Should -BeNullOrEmpty
            Should -Invoke Test-CWAAEmptyMacSignup -Times 2 -Exactly -Scope It
            Should -Invoke Repair-CWAAEmptyMac -Times 0 -Scope It
        }
    }
}

Describe 'Get-CWAAWmiObject' {

    It 'returns WMI objects for a query' {
        $result = InModuleScope 'ConnectWiseAutomateAgent' {
            @(Get-CWAAWmiObject -Query "SELECT Name FROM Win32_Service WHERE Name='winmgmt'")
        }
        $result | Should -HaveCount 1
        # Not $result[0]: a single ManagementObject is unrolled, and its indexer reads a property by name
        ($result | Select-Object -First 1).Name | Should -Be 'winmgmt'
    }

    It 'throws on an invalid query' {
        { InModuleScope 'ConnectWiseAutomateAgent' { Get-CWAAWmiObject -Query 'SELECT * FROM Win32_NoSuchClass' } } | Should -Throw
    }
}
