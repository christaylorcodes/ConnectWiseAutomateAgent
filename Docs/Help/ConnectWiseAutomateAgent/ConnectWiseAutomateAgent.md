---
document type: module
Help Version: 0.0.1
HelpInfoUri: 
Locale: en-US
Module Guid: 37424fc5-48d4-4d15-8b19-e1c2bf4bab67
Module Name: ConnectWiseAutomateAgent
ms.date: 12/02/2026
PlatyPS schema version: 2024-05-01
title: ConnectWiseAutomateAgent Module
---

# ConnectWiseAutomateAgent Module

## Description

PowerShell module for working with the ConnectWise Automate Agent.

## ConnectWiseAutomateAgent

### [ConvertFrom-CWAASecurity](ConvertFrom-CWAASecurity.md)

Decodes a Base64-encoded string using TripleDES decryption.

### [ConvertTo-CWAAScriptOutput](ConvertTo-CWAAScriptOutput.md)

Converts a script output object or hashtable to the pipe-delimited format expected by ConnectWise Automate.

### [ConvertTo-CWAASecurity](ConvertTo-CWAASecurity.md)

Encodes a string using TripleDES encryption compatible with Automate operations.

### [Get-CWAAError](Get-CWAAError.md)

Reads the ConnectWise Automate Agent error log into structured objects.

### [Get-CWAAInfo](Get-CWAAInfo.md)

Retrieves ConnectWise Automate agent configuration from the registry.

### [Get-CWAAInfoBackup](Get-CWAAInfoBackup.md)

Retrieves backed-up ConnectWise Automate agent configuration from the registry.

### [Get-CWAALogLevel](Get-CWAALogLevel.md)

Retrieves the current logging level for the ConnectWise Automate Agent.

### [Get-CWAAProbeError](Get-CWAAProbeError.md)

Reads the ConnectWise Automate Agent probe error log into structured objects.

### [Get-CWAAProxy](Get-CWAAProxy.md)

Retrieves the current agent proxy settings for module operations.

### [Get-CWAASettings](Get-CWAASettings.md)

Retrieves ConnectWise Automate agent settings from the registry.

### [Hide-CWAAAddRemove](Hide-CWAAAddRemove.md)

Hides the Automate agent from the Add/Remove Programs list.

### [Initialize-CWAAScriptLog](Initialize-CWAAScriptLog.md)

Initializes a log file for ConnectWise Automate script execution.

### [Install-CWAA](Install-CWAA.md)

Installs the ConnectWise Automate Agent on the local computer.

### [Invoke-CWAACommand](Invoke-CWAACommand.md)

Sends a service command to the ConnectWise Automate agent.

### [Invoke-CWAAPwsh](Invoke-CWAAPwsh.md)

Executes a scriptblock or script file under PowerShell 7 (pwsh.exe).

### [Invoke-CWAAScript](Invoke-CWAAScript.md)

Executes a scriptblock with standardized Automate script output and error handling.

### [New-CWAABackup](New-CWAABackup.md)

Creates a complete backup of the ConnectWise Automate agent installation.

### [New-CWAARemoteMonitor](New-CWAARemoteMonitor.md)

Encodes a PowerShell scriptblock for use in a ConnectWise Automate remote monitor.

### [New-CWAAScriptOutput](New-CWAAScriptOutput.md)

Creates a structured output object for ConnectWise Automate script results.

### [Redo-CWAA](Redo-CWAA.md)

Reinstalls the ConnectWise Automate Agent on the local computer.

### [Register-CWAAHealthCheckTask](Register-CWAAHealthCheckTask.md)

Creates or updates a scheduled task for periodic ConnectWise Automate agent health checks.

### [Rename-CWAAAddRemove](Rename-CWAAAddRemove.md)

Renames the Automate agent entry in the Add/Remove Programs list.

### [Repair-CWAA](Repair-CWAA.md)

Performs escalating remediation of the ConnectWise Automate agent.

### [Repair-CWAAEmptyMac](Repair-CWAAEmptyMac.md)

Gets an agent signed up when a network adapter with no MAC address blocks it, by disabling that adapter until the agent has an ID.

### [Reset-CWAA](Reset-CWAA.md)

Removes local agent identity settings to force re-registration.

### [Restart-CWAA](Restart-CWAA.md)

Restarts the ConnectWise Automate agent services.

### [Set-CWAALogLevel](Set-CWAALogLevel.md)

Sets the logging level for the ConnectWise Automate Agent.

### [Set-CWAAProxy](Set-CWAAProxy.md)

Configures module proxy settings for all operations during the current session.

### [Show-CWAAAddRemove](Show-CWAAAddRemove.md)

Shows the Automate agent in the Add/Remove Programs list.

### [Start-CWAA](Start-CWAA.md)

Starts the ConnectWise Automate agent services.

### [Stop-CWAA](Stop-CWAA.md)

Stops the ConnectWise Automate agent services.

### [Test-CWAAHealth](Test-CWAAHealth.md)

Performs a read-only health assessment of the ConnectWise Automate agent.

### [Test-CWAAPort](Test-CWAAPort.md)

Tests connectivity to TCP ports required by the ConnectWise Automate agent.

### [Test-CWAAServerConnectivity](Test-CWAAServerConnectivity.md)

Tests connectivity to a ConnectWise Automate server's agent endpoint.

### [Uninstall-CWAA](Uninstall-CWAA.md)

Completely uninstalls the ConnectWise Automate Agent from the local computer.

### [Unregister-CWAAHealthCheckTask](Unregister-CWAAHealthCheckTask.md)

Removes the ConnectWise Automate agent health check scheduled task.

### [Update-CWAA](Update-CWAA.md)

Manually updates the ConnectWise Automate Agent to a specified version.

### [Write-CWAAScriptLog](Write-CWAAScriptLog.md)

Writes a timestamped log entry to a ConnectWise Automate script log file.

