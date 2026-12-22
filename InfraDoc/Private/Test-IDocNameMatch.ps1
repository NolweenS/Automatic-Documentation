function Test-IDocNameMatch {
    <#
    .SYNOPSIS
        Controleert of een naam overeenkomt met minstens een patroon uit een lijst.

    .DESCRIPTION
        Interne hulpfunctie (Private), gebruikt door Export-IDocReport voor
        HideFeatures en HidePrinters uit het configbestand.
        Vergelijkt met -like, zodat een patroon jokertekens mag bevatten:
        * = eender welke tekst. 'Microsoft Print to PDF*' verbergt dan ook
        'Microsoft Print to PDF (redirected 2)'. Een patroon zonder * moet
        exact overeenkomen, zoals vroeger. -like maakt geen verschil tussen
        hoofdletters en kleine letters.

    .PARAMETER Name
        De naam die gecontroleerd wordt, bv. de naam van een rol of printer.

    .PARAMETER Pattern
        De patronen, bv. de lijst HidePrinters uit het configbestand.

    .EXAMPLE
        Test-IDocNameMatch -Name 'BitLocker Drive Encryption' -Pattern 'BitLocker*'

        Geeft True.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Name,

        [AllowNull()]
        [AllowEmptyCollection()]
        [string[]]$Pattern
    )

    foreach ($p in @($Pattern)) {
        if ($p -and $Name -like $p) {
            return $true
        }
    }
    $false
}
