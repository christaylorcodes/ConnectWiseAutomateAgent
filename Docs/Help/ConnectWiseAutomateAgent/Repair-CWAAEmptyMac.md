---
document type: cmdlet
external help file: ConnectWiseAutomateAgent-Help.xml
HelpUri: https://github.com/christaylorcodes/ConnectWiseAutomateAgent
Locale: en-US
Module Name: ConnectWiseAutomateAgent
ms.date: 12/02/2026
PlatyPS schema version: 2024-05-01
title: Repair-CWAAEmptyMac
---

# Repair-CWAAEmptyMac

## SYNOPSIS

Gets an agent signed up when a network adapter with no MAC address blocks it, by disabling that adapter until the agent has an ID.

## SYNTAX

### __AllParameterSets

```
Repair-CWAAEmptyMac [[-TimeoutSeconds] <int>] [-WhatIf] [-Confirm]
```

## ALIASES

This cmdlet has the following aliases:

- Repair-LTEmptyMac

## DESCRIPTION

When the preferred route goes through a network adapter with no MAC address (WireGuard
VPN adapters such as NordVPN's NordLynx), LTService records an empty MAC and the Automate
server rejects every sign-up ("Empty MAC Blacklisted").
The agent never gets an ID.

This function disables each connected adapter that has no MAC address and holds a
default route, restarts the agent services, waits until the agent has an ID, and then
enables the adapters again.
Once the agent has an ID it keeps checking in with the
adapters back up.

Nothing is changed when:
  - The agent already has an ID.
  - No connected adapter without a MAC address has a default route (the empty MAC has
    another cause).
  - No other adapter with a MAC address has a default route (disabling would leave the
    computer offline).

Before disabling anything it registers a one-time scheduled task, running as SYSTEM
TimeoutSeconds plus 5 minutes later, that enables the adapters again in case this
session is interrupted.
The task runs late if the computer was asleep and removes
itself.
It is deleted as soon as the adapters are enabled again.

Events (Application log, source ConnectWiseAutomateAgent):
  2040  Adapters disabled
  2041  Agent signed up and the adapters were enabled again
  2042  The repair failed or the agent did not sign up in time
  2043  An adapter could not be enabled again (the scheduled task is kept)

Returns an object with AgentId, MAC, AdaptersDisabled (adapter names), Action ('None'
or 'DisabledAdapters') and Success.

## EXAMPLES

### EXAMPLE 1

Repair-CWAAEmptyMac
Disables the adapters without a MAC address until the agent has signed up.

### EXAMPLE 2

Repair-CWAAEmptyMac -WhatIf
Shows which adapters would be disabled without changing anything.

### EXAMPLE 3

Install-CWAA -Server https://automate.domain.com -InstallerToken 'token' -LocationID 42 -DisableMacLessAdapters
Installs the agent and runs Repair-CWAAEmptyMac if the sign-up fails because of an empty MAC address.

## PARAMETERS

### -Confirm

Prompts you for confirmation before running the cmdlet.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: ''
SupportsWildcards: false
Aliases:
- cf
ParameterSets:
- Name: (All)
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -TimeoutSeconds

How long to wait for the agent to get an ID after the services restart, from 60 to 3600
seconds.
Defaults to 600.

```yaml
Type: System.Int32
DefaultValue: 600
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 0
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -WhatIf

Runs the command in a mode that only reports what would happen without performing the actions.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: ''
SupportsWildcards: false
Aliases:
- wi
ParameterSets:
- Name: (All)
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### CommonParameters

This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable,
-InformationAction, -InformationVariable, -OutBuffer, -OutVariable, -PipelineVariable,
-ProgressAction, -Verbose, -WarningAction, and -WarningVariable. For more information, see
[about_CommonParameters](https://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

## OUTPUTS

## NOTES

Author: Chris Taylor
Alias: Repair-LTEmptyMac


## RELATED LINKS

- [Online Version](https://github.com/christaylorcodes/ConnectWiseAutomateAgent)
