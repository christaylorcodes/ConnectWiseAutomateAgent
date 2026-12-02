function Get-CWAAConnectedAdapter {
    <#
    .SYNOPSIS
        Lists the connected network adapters with their MAC address and default route metric.
    .DESCRIPTION
        Reads Win32_NetworkAdapter, Win32_NetworkAdapterConfiguration and Win32_IP4RouteTable
        through Get-CWAAWmiObject, so it runs on PowerShell 2.0 (Get-NetAdapter and Get-NetRoute
        need 3.0) as well as 7.

        Returns one object per adapter whose NetConnectionStatus is 2 (connected):
          Name, Description, DeviceID, InterfaceIndex, MACAddress, HasMac,
          DefaultRouteMetric, SplitDefaultRoute

        DefaultRouteMetric is the lowest Metric1 of the adapter's 0.0.0.0/0 routes plus the
        interface's IPConnectionMetric, the same effective metric Windows uses to pick a route
        ($null when the adapter has no default route). SplitDefaultRoute is $true when the
        adapter holds a 0.0.0.0/1 route, which VPN clients use to take all traffic: Windows
        prefers the longer prefix whatever the metric.

        Adapters with no MAC address (WireGuard adapters such as NordLynx) report an empty
        MACAddress. PhysicalAdapter is $true for some of them, so it is not used.

        Returns nothing when WMI cannot be read.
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
        Try {
            $connectedAdapters = @(Get-CWAAWmiObject -Query 'SELECT * FROM Win32_NetworkAdapter WHERE NetConnectionStatus=2')
            if ($connectedAdapters.Count -eq 0) { return }
            $adapterConfigurations = @(Get-CWAAWmiObject -Query 'SELECT Index, IPConnectionMetric FROM Win32_NetworkAdapterConfiguration WHERE IPEnabled=True')
            $defaultRoutes = @(Get-CWAAWmiObject -Query "SELECT InterfaceIndex, Mask, Metric1 FROM Win32_IP4RouteTable WHERE Destination='0.0.0.0'")
        }
        Catch {
            Write-Debug "Unable to read network adapters from WMI: $($_.Exception.Message)"
            return
        }

        $connectedAdapters | ForEach-Object {
            $adapter = $_
            $adapterConfiguration = $adapterConfigurations | Where-Object { $_.Index -eq $adapter.Index } | Select-Object -First 1
            $adapterRoutes = @($defaultRoutes | Where-Object { $_.InterfaceIndex -eq $adapter.InterfaceIndex })

            $routeMetric = $adapterRoutes | Where-Object { $_.Mask -eq '0.0.0.0' } |
                ForEach-Object { [int]$_.Metric1 } | Sort-Object | Select-Object -First 1
            $defaultRouteMetric = $Null
            if ($Null -ne $routeMetric) {
                $interfaceMetric = 0
                if ($adapterConfiguration -and $Null -ne $adapterConfiguration.IPConnectionMetric) {
                    $interfaceMetric = [int]$adapterConfiguration.IPConnectionMetric
                }
                $defaultRouteMetric = $routeMetric + $interfaceMetric
            }

            $macAddress = "$($adapter.MACAddress)".Trim()
            New-Object PSObject -Property @{
                Name               = $adapter.NetConnectionID
                Description        = $adapter.Name
                DeviceID           = $adapter.DeviceID
                InterfaceIndex     = $adapter.InterfaceIndex
                MACAddress         = $macAddress
                HasMac             = [bool]$macAddress
                DefaultRouteMetric = $defaultRouteMetric
                SplitDefaultRoute  = [bool]($adapterRoutes | Where-Object { $_.Mask -eq '128.0.0.0' })
            }
        }
    }

    End {
        Write-Debug "Exiting $($MyInvocation.InvocationName)"
    }
}
