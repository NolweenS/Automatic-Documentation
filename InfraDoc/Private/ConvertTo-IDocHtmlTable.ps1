function ConvertTo-IDocHtmlTable {
    <#
    .SYNOPSIS
        Zet een lijst objecten om naar een HTML-tabel voor het rapport.

    .DESCRIPTION
        Interne hulpfunctie (Private), gebruikt door Export-IDocReport.
        Houdt enkel de gevraagde kolommen over en maakt er een HTML-tabel van
        met ConvertTo-Html -Fragment (alleen de tabel, geen volledige pagina).
        ConvertTo-Html codeert de waarden voor HTML: een tekst als <script>
        verschijnt als tekst en wordt niet uitgevoerd.
        Is de lijst leeg, dan geeft de functie een korte melding in plaats van
        een lege tabel.

    .PARAMETER Data
        De objecten.

    .PARAMETER Property
        De kolommen, in de gewenste volgorde.

    .PARAMETER EmptyText
        De melding als er geen gegevens zijn.

    .EXAMPLE
        ConvertTo-IDocHtmlTable -Data $doc.Disks -Property ComputerName, Drive, FreePercent
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        $Data,

        [Parameter(Mandatory)]
        [string[]]$Property,

        [string]$EmptyText = 'Geen gegevens.'
    )

    $rows = @($Data | Where-Object { $null -ne $_ })

    if ($rows.Count -eq 0) {
        return "<p class=""leeg"">$([System.Net.WebUtility]::HtmlEncode($EmptyText))</p>"
    }

    # -Fragment: enkel de <table>, zonder <html>, <head> en <body>.
    # -join: ConvertTo-Html geeft een lijst regels terug; ik maak er een tekst van.
    $html = ($rows | Select-Object -Property $Property | ConvertTo-Html -Fragment) -join "`n"

    # ConvertTo-Html zet * als kop als er maar een kolom is; ik zet de echte naam terug.
    $html -replace '<th>\*</th>', "<th>$([System.Net.WebUtility]::HtmlEncode($Property[0]))</th>"
}
