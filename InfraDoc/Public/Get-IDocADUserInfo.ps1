function Get-IDocADUserInfo {
    <#
    .SYNOPSIS
        Haalt alle gebruikers uit Active Directory op, met hun OU en groepen.

    .DESCRIPTION
        Geeft per gebruiker een object terug met de naam, de OU waarin de
        gebruiker staat, of het account ingeschakeld is, de laatste aanmelding
        en de groepen waarvan de gebruiker lid is.
        Groepeer je de uitvoer op de eigenschap OU, dan zie je de OU-structuur.
        Vereist de ActiveDirectory-module (RSAT) en een verbinding met een
        domeincontroller.

    .PARAMETER SearchBase
        Optioneel: zoek enkel in deze OU, bv. 'OU=HR,DC=lab,DC=local'.

    .PARAMETER Credential
        Optioneel: een ander account voor Active Directory. Standaard het
        account waarmee je aangemeld bent.

    .EXAMPLE
        Get-IDocADUserInfo

        Toont alle gebruikers in het domein.

    .EXAMPLE
        Get-IDocADUserInfo | Group-Object OU

        Toont hoeveel gebruikers er in elke OU staan.

    .EXAMPLE
        Get-IDocADUserInfo | Where-Object { -not $_.Enabled }

        Toont alle uitgeschakelde gebruikers.

    .OUTPUTS
        PSCustomObject met Name, SamAccountName, OU, Enabled, LastLogonDate,
        DaysSinceLogon en Groups.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$SearchBase,

        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential
    )

    Assert-IDocADModule

    $adParams = @{
        Filter      = '*'
        # CanonicalName is het pad in leesbare vorm, bv. 'lab.local/HR/lisa.maes'.
        Properties  = 'Enabled', 'LastLogonDate', 'CanonicalName', 'MemberOf'
        ErrorAction = 'Stop'
    }
    if ($SearchBase) {
        $adParams.SearchBase = $SearchBase
    }
    # -Credential enkel meegeven als het ingevuld is.
    if ($Credential) {
        $adParams.Credential = $Credential
    }

    Write-Verbose 'Gebruikers ophalen uit Active Directory'

    try {
        $users = Get-ADUser @adParams
    }
    catch {
        throw "Kon Active Directory niet bevragen: $($_.Exception.Message)"
    }

    foreach ($user in $users) {

        # De OU is het pad zonder het laatste stuk (de naam van de gebruiker).
        # 'lab.local/HR/lisa.maes' wordt 'lab.local/HR'.
        # LastIndexOf zoekt de laatste '/', Substring neemt alles daarvoor.
        $canonical = $user.CanonicalName
        if ($canonical -and $canonical.Contains('/')) {
            $ou = $canonical.Substring(0, $canonical.LastIndexOf('/'))
        }
        else {
            $ou = $null
        }

        if ($user.LastLogonDate) {
            $daysSinceLogon = [int]((Get-Date) - $user.LastLogonDate).TotalDays
        }
        else {
            $daysSinceLogon = $null
        }

        # MemberOf bevat de volledige namen van de groepen, bv.
        # 'CN=GRP_HR,OU=HR,DC=lab,DC=local'. Met een reguliere expressie
        # houd ik enkel de naam over: alles na 'CN=' tot de eerste komma.
        $groups = $user.MemberOf | ForEach-Object { $_ -replace '^CN=([^,]+),.*$', '$1' }

        [PSCustomObject]@{
            Name           = $user.Name
            SamAccountName = $user.SamAccountName
            OU             = $ou
            Enabled        = $user.Enabled
            LastLogonDate  = $user.LastLogonDate
            DaysSinceLogon = $daysSinceLogon
            Groups         = $groups -join ', '
        }
    }
}
