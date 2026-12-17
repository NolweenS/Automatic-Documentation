function Get-IDocShareAccessWarning {
    <#
    .SYNOPSIS
        Waarschuwingsregel: shares waar Everyone mag schrijven of alles mag.

    .DESCRIPTION
        Interne functie (Private), aangeroepen door Get-IDocWarning.
        Geeft een waarschuwing voor elke share waar Everyone het recht Change
        of Full heeft. Iedereen die de server kan bereiken, kan dan bestanden
        wijzigen of verwijderen.
        Everyone: Read (zoals op SYSVOL en NETLOGON van een domeincontroller)
        is normaal en geeft geen waarschuwing.

    .PARAMETER Documentation
        Het resultaat van Invoke-IDocDocumentation.

    .PARAMETER Config
        De instellingen (Get-IDocConfig). Niet gebruikt door deze regel, maar
        elke regel krijgt dezelfde parameters.
    #>
    # Elke regel krijgt dezelfde parameters, omdat Get-IDocWarning ze allemaal
    # op dezelfde manier aanroept (& $rule -Documentation ... -Config ...).
    # Deze regel gebruikt -Config niet, maar moet hem wel aanvaarden.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Config',
        Justification = 'Elke regel heeft dezelfde parameters, ook als ze niet allemaal gebruikt worden.')]
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        $Documentation,

        [Parameter(Mandatory)]
        $Config
    )

    foreach ($share in @($Documentation.Shares)) {

        # Een printershare: Everyone mag standaard afdrukken, dat is geen risico.
        # Via zo'n share kan niemand bestanden lezen of verwijderen
        # (vastgesteld op SRV01 in het lab: HP-Boekhouding).
        if ($share.ShareType -eq 'PrintQueue') {
            continue
        }

        if ($share.EveryoneRight -match 'Full|Change') {
            [PSCustomObject]@{
                Severity     = 'Hoog'
                Category     = 'Shares'
                ComputerName = $share.ComputerName
                Subject      = $share.Share
                Message      = "Iedereen (Everyone) heeft het recht $($share.EveryoneRight) op de share $($share.Share) ($($share.Path))."
                Advice       = 'Geef enkel de groepen die de share nodig hebben toegang, en verwijder Everyone.'
            }
        }
    }
}
