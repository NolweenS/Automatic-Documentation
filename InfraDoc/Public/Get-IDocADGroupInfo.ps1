function Get-IDocADGroupInfo {
    <#
    .SYNOPSIS
        Haalt alle groepen uit Active Directory op, met hun leden.

    .DESCRIPTION
        Geeft per groep een object terug met de naam, de OU, het bereik
        (bv. Global), het aantal leden, de namen van de leden en de leden
        waarvan het account uitgeschakeld is.
        Uitgeschakelde accounts die nog in een groep zitten, zijn een
        beveiligingsrisico: als iemand zo'n account weer inschakelt, krijgt
        het meteen alle rechten van de groep terug.
        Vereist de ActiveDirectory-module (RSAT) en een verbinding met een
        domeincontroller.

    .PARAMETER SearchBase
        Optioneel: zoek enkel groepen in deze OU, bv. 'OU=HR,DC=lab,DC=local'.

    .PARAMETER Credential
        Optioneel: een ander account voor Active Directory. Standaard het
        account waarmee je aangemeld bent.

    .EXAMPLE
        Get-IDocADGroupInfo | Where-Object MemberCount -gt 0

        Toont alle groepen die minstens een lid hebben.

    .EXAMPLE
        Get-IDocADGroupInfo | Where-Object DisabledMembers

        Toont de groepen waarin nog uitgeschakelde accounts zitten.

    .OUTPUTS
        PSCustomObject met Name, OU, GroupScope, MemberCount, Members en
        DisabledMembers.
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

    $groupParams = @{
        Filter      = '*'
        Properties  = 'Members', 'CanonicalName'
        ErrorAction = 'Stop'
    }
    if ($SearchBase) {
        $groupParams.SearchBase = $SearchBase
    }

    # -Credential enkel meegeven als het ingevuld is, voor beide vragen aan AD.
    $userParams = @{ Filter = '*'; Properties = 'Enabled'; ErrorAction = 'Stop' }
    if ($Credential) {
        $groupParams.Credential = $Credential
        $userParams.Credential = $Credential
    }

    Write-Verbose 'Groepen en gebruikers ophalen uit Active Directory'

    try {
        $groups = Get-ADGroup @groupParams
        # Alle gebruikers in een keer ophalen, in plaats van per groep
        # opnieuw te vragen wie er lid is: een vraag aan AD in plaats van
        # een vraag per groep (performance).
        $users = Get-ADUser @userParams
    }
    catch {
        throw "Kon Active Directory niet bevragen: $($_.Exception.Message)"
    }

    # Een opzoektabel: van de volledige naam (DistinguishedName) naar de gebruiker.
    # Zo vind ik voor elk lid van een groep meteen de gebruiker terug,
    # zonder telkens de hele lijst te doorzoeken.
    $userByDn = @{}
    foreach ($user in $users) {
        $userByDn[$user.DistinguishedName] = $user
    }

    foreach ($group in $groups) {

        $memberNames = @()
        $disabledNames = @()

        foreach ($memberDn in $group.Members) {

            $user = $userByDn[$memberDn]

            if ($user) {
                $memberNames += $user.SamAccountName
                if (-not $user.Enabled) {
                    $disabledNames += $user.SamAccountName
                }
            }
            else {
                # Geen gebruiker, bv. een andere groep of een computer:
                # enkel de naam na 'CN=' tonen.
                $memberNames += ($memberDn -replace '^CN=([^,]+),.*$', '$1')
            }
        }

        $canonical = $group.CanonicalName
        if ($canonical -and $canonical.Contains('/')) {
            $ou = $canonical.Substring(0, $canonical.LastIndexOf('/'))
        }
        else {
            $ou = $null
        }

        [PSCustomObject]@{
            Name            = $group.Name
            OU              = $ou
            GroupScope      = "$($group.GroupScope)"
            MemberCount     = $memberNames.Count
            Members         = $memberNames -join ', '
            DisabledMembers = $disabledNames -join ', '
        }
    }
}
