function Find-IDocServer {
    <#
    .SYNOPSIS
        Zoekt alle Windows Servers in Active Directory.

    .DESCRIPTION
        Vraagt aan Active Directory welke computeraccounts een Windows Server
        zijn. Zo hoeft de gebruiker niet te weten welke servers er bestaan:
        ook servers die niemand meer kent, worden gevonden.
        Standaard enkel ingeschakelde accounts; met -IncludeDisabled ook
        uitgeschakelde.
        De uitvoer heeft een eigenschap Name, zodat ze rechtstreeks in de
        collectors past: Find-IDocServer | Get-IDocSystemInfo
        Vereist de ActiveDirectory-module (RSAT) en een verbinding met een
        domeincontroller.

    .PARAMETER SearchBase
        Optioneel: zoek enkel in deze OU, bv. 'OU=Servers,DC=lab,DC=local'.

    .PARAMETER IncludeDisabled
        Toon ook uitgeschakelde computeraccounts.

    .PARAMETER Credential
        Optioneel: een ander account voor Active Directory. Standaard het
        account waarmee je aangemeld bent.

    .EXAMPLE
        Find-IDocServer

        Toont alle ingeschakelde servers in het domein.

    .EXAMPLE
        Find-IDocServer | Get-IDocSystemInfo

        Zoekt alle servers en haalt van elke server de systeeminfo op.

    .EXAMPLE
        Find-IDocServer | Where-Object DaysSinceLogon -gt 30

        Toont servers die al meer dan 30 dagen niet aangemeld zijn bij het domein:
        mogelijk verouderde accounts.

    .OUTPUTS
        PSCustomObject met Name, DNSHostName, OperatingSystem, IPv4Address,
        Enabled, LastLogonDate en DaysSinceLogon.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$SearchBase,

        [switch]$IncludeDisabled,

        # [Credential()]: je mag ook enkel een gebruikersnaam geven, dan vraagt
        # PowerShell zelf het wachtwoord.
        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential
    )

    # Controle vooraf: zonder de ActiveDirectory-module kan deze functie niets.
    # De hulpfunctie uit Private stopt met een duidelijke melding.
    Assert-IDocADModule -Hint 'Geef servers zelf op, bv.: Get-IDocSystemInfo -ComputerName FS01, SRV01'

    # De AD-filter: enkel computers met 'Server' in het besturingssysteem.
    $filter = "OperatingSystem -like '*Server*'"
    if (-not $IncludeDisabled) {
        $filter += " -and Enabled -eq 'True'"
    }

    # Splatting, zodat -SearchBase en -Credential enkel meegaan als ze ingevuld zijn.
    $adParams = @{
        Filter      = $filter
        Properties  = 'OperatingSystem', 'IPv4Address', 'LastLogonDate', 'DNSHostName'
        ErrorAction = 'Stop'
    }
    if ($SearchBase) {
        $adParams.SearchBase = $SearchBase
    }
    if ($Credential) {
        $adParams.Credential = $Credential
    }

    Write-Verbose "Servers zoeken in Active Directory met filter: $filter"

    try {
        $computers = Get-ADComputer @adParams
    }
    catch {
        # Zonder lijst van servers kan niets verder: deze fout stopt de functie.
        throw "Kon Active Directory niet bevragen: $($_.Exception.Message). Geef servers zelf op, bv.: Get-IDocSystemInfo -ComputerName FS01, SRV01"
    }

    foreach ($computer in $computers) {

        # Hoeveel dagen geleden meldde deze server zich nog aan bij het domein?
        # Een server die al lang niets meer van zich laat horen, bestaat
        # misschien niet meer: een mogelijk verouderd account.
        if ($computer.LastLogonDate) {
            $daysSinceLogon = [int]((Get-Date) - $computer.LastLogonDate).TotalDays
        }
        else {
            $daysSinceLogon = $null
        }

        [PSCustomObject]@{
            Name            = $computer.Name
            DNSHostName     = $computer.DNSHostName
            OperatingSystem = $computer.OperatingSystem
            IPv4Address     = $computer.IPv4Address
            Enabled         = $computer.Enabled
            LastLogonDate   = $computer.LastLogonDate
            DaysSinceLogon  = $daysSinceLogon
        }
    }
}
