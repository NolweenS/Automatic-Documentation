function Get-IDocWarning {
    <#
    .SYNOPSIS
        Controleert de documentatie op problemen en risico's.

    .DESCRIPTION
        Voert alle waarschuwingsregels uit op het resultaat van
        Invoke-IDocDocumentation, en geeft de waarschuwingen terug, de
        ernstigste eerst (Hoog, Middel, Laag).
        De regels werken op de gegevens die al verzameld zijn: ze vragen niets
        meer op aan de servers.
        De drempelwaarden en uitzonderingen komen uit het configbestand.

        Een nieuwe regel toevoegen: een nieuwe functie in Private die
        -Documentation en -Config aanvaardt en waarschuwingen teruggeeft,
        plus haar naam in de lijst $rules hieronder.

    .PARAMETER Documentation
        Het resultaat van Invoke-IDocDocumentation.

    .PARAMETER Config
        Optioneel: andere instellingen. Standaard de instellingen waarmee de
        documentatie gemaakt werd ($Documentation.Config).

    .EXAMPLE
        $doc = Invoke-IDocDocumentation
        Get-IDocWarning -Documentation $doc | Format-Table Severity, ComputerName, Message -Wrap

    .EXAMPLE
        Invoke-IDocDocumentation | Get-IDocWarning | Where-Object Severity -eq 'Hoog'

        Toont enkel de ernstige waarschuwingen.

    .OUTPUTS
        PSCustomObject met Severity, Category, ComputerName, Subject, Message en Advice.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        $Documentation,

        $Config
    )

    process {
        if (-not $Config) {
            $Config = $Documentation.Config
        }
        if (-not $Config) {
            throw 'Geen instellingen gevonden. Geef -Config mee, of gebruik het resultaat van Invoke-IDocDocumentation.'
        }

        # De regels. Een nieuwe regel = een nieuwe functie + een regel hier.
        $rules = @(
            'Get-IDocDiskSpaceWarning'
            'Get-IDocShareAccessWarning'
            'Get-IDocDisabledMemberWarning'
            'Get-IDocUnreachableServerWarning'
        )

        $warnings = foreach ($rule in $rules) {
            Write-Verbose "Regel uitvoeren: $rule"
            & $rule -Documentation $Documentation -Config $Config
        }

        # Sorteren op ernst: een opzoektabel geeft elke ernst een volgnummer.
        $order = @{ 'Hoog' = 1; 'Middel' = 2; 'Laag' = 3 }
        $warnings | Sort-Object -Property @{ Expression = { $order[$_.Severity] } }, ComputerName
    }
}
