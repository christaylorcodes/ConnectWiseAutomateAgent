function Get-CWAAWmiObject {
    <#
    .SYNOPSIS
        Runs a WMI query and returns the matching objects, on every PowerShell version.
    .DESCRIPTION
        Get-WmiObject does not exist in PowerShell 7 and Get-CimInstance does not exist in
        PowerShell 2.0. System.Management.ManagementObjectSearcher is in .NET 2.0 and later and
        in PowerShell 7 on Windows, so this works on all of them. The objects returned expose
        WMI methods, such as Disable() and Enable() on Win32_NetworkAdapter.

        Throws when the query fails (for example when the WMI service is stopped).
    .PARAMETER Query
        A WQL query, such as "SELECT * FROM Win32_Service WHERE Name='LTService'".
    .NOTES
        Author: Chris Taylor
        Private function - not exported.
    .LINK
        https://github.com/christaylorcodes/ConnectWiseAutomateAgent
    #>
    [CmdletBinding()]
    Param(
        [Parameter(Mandatory = $True)]
        [string]$Query
    )

    Write-Debug "Get-CWAAWmiObject: $Query"
    $searcher = New-Object System.Management.ManagementObjectSearcher($Query)
    Try {
        $searcher.Get() | ForEach-Object { $_ }
    }
    Finally {
        $searcher.Dispose()
    }
}
