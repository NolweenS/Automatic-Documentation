function Get-IDocDisabledMemberWarning {
    <#
    .SYNOPSIS
        Waarschuwingsregel: uitgeschakelde accounts die nog in een groep zitten.

    .DESCRIPTION
        Interne functie (Private), aangeroepen door Get-IDocWarning.
        Geeft een waarschuwing voor elk uitgeschakeld account dat nog lid is
        van een groep. Wordt zo'n account later (per ongeluk) weer ingeschakeld,
        dan krijgt het meteen alle rechten van die groep terug.
        Ingebouwde accounts uit IgnoreAccounts in het configbestand (Guest,
        krbtgt) worden overgeslagen: die zijn altijd uitgeschakeld en zitten
        standaard in een groep.

    .PARAMETER Documentation
        Het resultaat van Invoke-IDocDocumentation.

    .PARAMETER Config
        De instellingen (Get-IDocConfig).
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        $Documentation,

        [Parameter(Mandatory)]
        $Config
    )

    $ignore = @($Config.IgnoreAccounts)

    foreach ($group in @($Documentation.ADGroups)) {

        if (-not $group.DisabledMembers) {
            continue   # Geen uitgeschakelde leden: naar de volgende groep.
        }

        # DisabledMembers is een tekst als 'jan.willems, piet.peeters':
        # -split maakt er weer een lijst van.
        $members = $group.DisabledMembers -split ', '

        foreach ($member in $members) {
            if ($ignore -contains $member) {
                continue   # Ingebouwd account: geen waarschuwing.
            }

            [PSCustomObject]@{
                Severity     = 'Middel'
                Category     = 'Active Directory'
                ComputerName = '-'
                Subject      = $member
                Message      = "Het uitgeschakelde account $member is nog lid van de groep $($group.Name)."
                Advice       = 'Haal het account uit de groep, of verwijder het als de persoon vertrokken is.'
            }
        }
    }
}
