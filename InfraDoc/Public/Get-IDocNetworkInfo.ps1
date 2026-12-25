function Get-IDocNetworkInfo {
    <#
    .SYNOPSIS
        Haalt de netwerkinstellingen van een of meer computers op.

    .DESCRIPTION
        Geeft per actieve netwerkkaart een object terug met het IPv4-adres,
        het subnetmasker, de gateway, de DNS-servers, of DHCP aan staat,
        en het MAC-adres.
        Enkel netwerkkaarten met een IP-adres worden getoond (IPEnabled).
        Is een computer niet bereikbaar, dan geeft de functie voor die computer
        een object terug met de status 'Onbereikbaar' en gaat ze verder.

    .PARAMETER ComputerName
        De naam van een of meer computers. Standaard de lokale computer.
        De computers worden een na een bevraagd.

    .PARAMETER CimSession
        Een of meer open CIM-sessies (uit New-CimSession). Alle servers worden
        in een keer bevraagd: zo werkt Invoke-IDocDocumentation.

    .EXAMPLE
        Get-IDocNetworkInfo

        Toont de netwerkinstellingen van de lokale computer.

    .EXAMPLE
        Get-IDocNetworkInfo -ComputerName FS01, SRV01 | Select-Object ComputerName, IPv4, DNSServers

        Toont van FS01 en SRV01 enkel het IP-adres en de DNS-servers.

    .OUTPUTS
        PSCustomObject met ComputerName, Status, Adapter, IPv4, SubnetMask,
        Gateway, DNSServers, DHCP, MAC en Error.
    #>
    # Twee manieren van aanroepen: met namen of met sessies (zie Get-IDocSystemInfo).
    [CmdletBinding(DefaultParameterSetName = 'ComputerName')]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(ParameterSetName = 'ComputerName', ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('Name')]
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName = $env:COMPUTERNAME,

        [Parameter(Mandatory, ParameterSetName = 'CimSession')]
        [ValidateNotNullOrEmpty()]
        [Microsoft.Management.Infrastructure.CimSession[]]$CimSession
    )

    process {
        if ($PSCmdlet.ParameterSetName -eq 'CimSession') {
            $target = @{ CimSession = $CimSession }
        }
        else {
            $target = @{ ComputerName = $ComputerName }
        }

        # Enkel netwerkkaarten die een IP-adres hebben.
        # Zonder deze filter krijg je ook tientallen virtuele en
        # uitgeschakelde adapters zonder adres.
        $results = Invoke-IDocCimQuery -ClassName Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True' @target

        foreach ($result in $results) {

            $computer = $result.ComputerName

            if (-not $result.Error) {
                foreach ($adapter in $result.Instances) {

                    # IPAddress is een lijst met IPv4- en IPv6-adressen.
                    # IPv6-adressen bevatten een dubbele punt, IPv4-adressen niet.
                    $ipv4 = $adapter.IPAddress | Where-Object { $_ -notmatch ':' }

                    [PSCustomObject]@{
                        ComputerName = $computer
                        Status       = 'OK'
                        Adapter      = $adapter.Description
                        # -join zet een lijst om naar één tekst, bv. '172.16.0.4, 8.8.8.8'.
                        # Zo is het leesbaar in een tabel of HTML-rapport;
                        # een lijst zou daar als 'System.Object[]' verschijnen.
                        IPv4         = $ipv4 -join ', '
                        SubnetMask   = ($adapter.IPSubnet | Select-Object -First 1)
                        Gateway      = $adapter.DefaultIPGateway -join ', '
                        DNSServers   = $adapter.DNSServerSearchOrder -join ', '
                        DHCP         = $adapter.DHCPEnabled
                        MAC          = $adapter.MACAddress
                        Error        = $null
                    }
                }
            }
            else {
                Write-Warning "Kon netwerkinstellingen van $computer niet ophalen: $($result.Error)"

                [PSCustomObject]@{
                    ComputerName = $computer
                    Status       = 'Onbereikbaar'
                    Adapter      = $null
                    IPv4         = $null
                    SubnetMask   = $null
                    Gateway      = $null
                    DNSServers   = $null
                    DHCP         = $null
                    MAC          = $null
                    Error        = $result.Error
                }
            }
        }
    }
}
