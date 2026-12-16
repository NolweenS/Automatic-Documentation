function Assert-IDocADModule {
    <#
    .SYNOPSIS
        Controleert of de ActiveDirectory-module beschikbaar is, en stopt anders met een duidelijke melding.

    .DESCRIPTION
        Interne hulpfunctie (Private): wordt gebruikt door alle functies van
        InfraDoc die Active Directory bevragen.
        'Assert' betekent: controleer of iets klopt, en stop als het niet klopt.
        Liever meteen een duidelijke melding dan een onbegrijpelijke fout later.

    .PARAMETER Hint
        Optioneel: een extra tip die aan de melding wordt toegevoegd,
        bv. hoe de gebruiker het zonder Active Directory kan doen.

    .EXAMPLE
        Assert-IDocADModule -Hint 'Geef servers zelf op, bv.: Get-IDocSystemInfo -ComputerName FS01'
    #>
    [CmdletBinding()]
    param(
        [string]$Hint
    )

    if (-not (Get-Command -Name Get-ADComputer -ErrorAction SilentlyContinue)) {
        $message = 'De ActiveDirectory-module is niet beschikbaar. Installeer RSAT (Remote Server Administration Tools) of voer de functie uit op een domeincontroller.'
        if ($Hint) {
            $message += " $Hint"
        }
        throw $message
    }
}
