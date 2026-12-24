function Export-IDocReport {
    <#
    .SYNOPSIS
        Maakt een leesbaar HTML-rapport van de documentatie.

    .DESCRIPTION
        Zet het resultaat van Invoke-IDocDocumentation om naar een HTML-pagina:
        - bovenaan de waarschuwingen, gekleurd volgens hun ernst;
        - de wijzigingen sinds de vorige snapshot (nieuw, verwijderd, gewijzigd);
        - een overzicht van alle servers en hun status;
        - een sectie per server: systeem, schijven, netwerk, rollen, shares, printers;
        - een sectie Active Directory: gebruikers per OU en groepen met leden;
        - een inhoudstafel om snel naar een server te springen.
        Onderdelen uit HideFeatures en printers uit HidePrinters (configbestand)
        worden niet getoond. Het rapport heeft geen internet nodig: de opmaak
        (CSS) zit in het bestand zelf.
        Ondersteunt -WhatIf: dan toont de functie enkel waar het rapport zou komen.

    .PARAMETER Documentation
        Het resultaat van Invoke-IDocDocumentation.

    .PARAMETER Path
        Optioneel: de map voor het rapport. Standaard OutputPath uit het configbestand.

    .EXAMPLE
        Invoke-IDocDocumentation | Export-IDocReport

        Documenteert alles en maakt het rapport in de map uit het configbestand.

    .EXAMPLE
        $doc | Export-IDocReport -Path C:\Rapporten -WhatIf

        Toont waar het rapport zou komen, zonder het te maken.

    .OUTPUTS
        System.IO.FileInfo: het rapportbestand.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        $Documentation,

        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    process {
        $config = $Documentation.Config

        # Een aparte variabele $folder, niet $Path zelf: $Path heeft
        # [ValidateNotNullOrEmpty()], en die controle geldt ook bij een latere
        # toewijzing. Een lege OutputPath zou dan een onduidelijke fout geven
        # in plaats van de melding hieronder.
        $folder = $Path
        if (-not $folder) {
            $folder = $config.OutputPath
        }
        if (-not $folder) {
            throw 'Geen map voor het rapport. Geef -Path mee of vul OutputPath in het configbestand in.'
        }

        # Tekst die ik zelf in de HTML zet (bv. een servernaam in een titel)
        # codeer ik ook, zodat < en > geen HTML-code worden.
        $encode = { param($text) [System.Net.WebUtility]::HtmlEncode("$text") }

        $generated = $Documentation.GeneratedAt
        if (-not $generated) {
            $generated = Get-Date
        }

        # --- Waarschuwingen --------------------------------------------------

        $warningTable = ConvertTo-IDocHtmlTable -Data $Documentation.Warnings `
            -Property Severity, Category, ComputerName, Subject, Message, Advice `
            -EmptyText 'Geen waarschuwingen gevonden.'

        # Elke rij een kleur volgens de ernst: ConvertTo-Html kent geen klassen
        # per rij, dus ik voeg die achteraf toe. Severity is de eerste kolom.
        $warningTable = $warningTable `
            -replace '<tr><td>Hoog</td>', '<tr class="hoog"><td>Hoog</td>' `
            -replace '<tr><td>Middel</td>', '<tr class="middel"><td>Middel</td>' `
            -replace '<tr><td>Laag</td>', '<tr class="laag"><td>Laag</td>'

        # --- Wijzigingen sinds de vorige snapshot ----------------------------

        $changes = @($Documentation.Changes | Where-Object { $null -ne $_ })
        $changeCount = $changes.Count

        if (-not $Documentation.PreviousSnapshot) {
            $changeSection = '<p class="leeg">Eerste documentatie: er is nog geen vorige snapshot om mee te vergelijken.</p>'
        }
        else {
            # [datetime]: uit JSON is de datum tekst in PowerShell 5.1, en al
            # een datum in PowerShell 7. Zo werkt het in beide.
            $since = ([datetime]$Documentation.PreviousSnapshot).ToString('dd/MM/yyyy HH:mm')

            if ($changeCount -eq 0) {
                $changeSection = "<p class=""leeg"">Geen wijzigingen sinds $since.</p>"
            }
            else {
                # Gesorteerd, zodat de wijzigingen van een server bij elkaar staan.
                $sorted = $changes | Sort-Object Category, ComputerName, Subject, Property
                $changeTable = ConvertTo-IDocHtmlTable -Data $sorted `
                    -Property Change, Category, ComputerName, Subject, Property, OldValue, NewValue

                # Een kleur per soort wijziging, zoals bij de waarschuwingen.
                # Change is de eerste kolom.
                $changeTable = $changeTable `
                    -replace '<tr><td>Nieuw</td>', '<tr class="nieuw"><td>Nieuw</td>' `
                    -replace '<tr><td>Verwijderd</td>', '<tr class="verwijderd"><td>Verwijderd</td>' `
                    -replace '<tr><td>Gewijzigd</td>', '<tr class="gewijzigd"><td>Gewijzigd</td>'

                $changeSection = "<p>Wijzigingen sinds ${since}:</p>`n$changeTable"
            }
        }

        # --- Overzicht van de servers ----------------------------------------

        $overview = foreach ($server in @($Documentation.Servers)) {
            $system = @($Documentation.SystemInfo) | Where-Object ComputerName -eq $server.Name | Select-Object -First 1
            [PSCustomObject]@{
                Server   = $server.Name
                Status   = $server.Status
                OS       = $system.OS
                CPU      = $system.CPU
                MemoryGB = $system.MemoryGB
                # Zelfde datumformaat als bovenaan het rapport; zonder datum blijft het vakje leeg.
                LastBoot = if ($system.LastBoot) { $system.LastBoot.ToString('dd/MM/yyyy HH:mm') }
            }
        }
        $overviewTable = ConvertTo-IDocHtmlTable -Data $overview -Property Server, Status, OS, CPU, MemoryGB, LastBoot

        # --- Een sectie per server -------------------------------------------

        $hideFeatures = @($config.HideFeatures)
        $hidePrinters = @($config.HidePrinters)

        $toc = [System.Collections.Generic.List[string]]::new()
        $sections = [System.Collections.Generic.List[string]]::new()

        foreach ($server in @($Documentation.Servers)) {
            $name = $server.Name

            # Een id voor de link in de inhoudstafel: enkel letters, cijfers en -.
            $anchor = 'server-' + ($name -replace '[^A-Za-z0-9-]', '-')
            $toc.Add("<li><a href=""#$anchor"">$(& $encode $name)</a> &ndash; $(& $encode $server.Status)</li>")

            if ($server.Status -ne 'OK') {
                $sections.Add(@"
<section id="$anchor">
<h2>$(& $encode $name)</h2>
<p class="fout">Niet gedocumenteerd: $(& $encode $server.Status). $(& $encode $server.Error)</p>
</section>
"@)
                continue
            }

            # Per onderdeel enkel de rijen van deze server.
            $disks    = @($Documentation.Disks)    | Where-Object ComputerName -eq $name
            $network  = @($Documentation.Network)  | Where-Object ComputerName -eq $name
            # HideFeatures en HidePrinters mogen jokertekens bevatten (bv. 'BitLocker*'):
            # Test-IDocNameMatch vergelijkt met -like.
            $roles    = @($Documentation.Roles)    | Where-Object {
                $_.ComputerName -eq $name -and $_.IsTopLevel -and -not (Test-IDocNameMatch -Name $_.Name -Pattern $hideFeatures)
            }
            $shares   = @($Documentation.Shares)   | Where-Object ComputerName -eq $name
            # Printers met een poort die begint met TS (bv. TS002) zijn geen printers
            # van de server: RDP geeft ze door vanaf de pc van wie aangemeld is.
            # Hun naam hangt af van de taal ('redirected', 'omgeleid'), de poort niet.
            $printers = @($Documentation.Printers) | Where-Object {
                $_.ComputerName -eq $name -and
                "$($_.Port)" -notlike 'TS*' -and
                -not (Test-IDocNameMatch -Name $_.Printer -Pattern $hidePrinters)
            }

            $sections.Add(@"
<section id="$anchor">
<h2>$(& $encode $name)</h2>
<h3>Schijven</h3>
$(ConvertTo-IDocHtmlTable -Data $disks -Property Drive, Label, SizeGB, FreeGB, FreePercent)
<h3>Netwerk</h3>
$(ConvertTo-IDocHtmlTable -Data $network -Property Adapter, IPv4, SubnetMask, Gateway, DNSServers, DHCP)
<h3>Rollen</h3>
$(ConvertTo-IDocHtmlTable -Data $roles -Property Name -EmptyText 'Geen rollen (buiten de standaardonderdelen).')
<h3>Shares</h3>
$(ConvertTo-IDocHtmlTable -Data $shares -Property Share, ShareType, Path, Access -EmptyText 'Geen gedeelde mappen.')
<h3>Printers</h3>
$(ConvertTo-IDocHtmlTable -Data $printers -Property Printer, Driver, Port, Shared, PrinterStatus -EmptyText 'Geen printers.')
</section>
"@)
        }

        # --- Active Directory ------------------------------------------------

        # LastLogonDate in hetzelfde datumformaat als de rest van het rapport.
        # Select-Object met een berekende eigenschap (@{ Name; Expression })
        # vervangt de datum door tekst; zonder datum blijft het vakje leeg.
        $users = @($Documentation.ADUsers) | Sort-Object OU, Name |
            Select-Object Name, OU, Enabled, Groups, @{
                Name       = 'LastLogonDate'
                Expression = { if ($_.LastLogonDate) { $_.LastLogonDate.ToString('dd/MM/yyyy HH:mm') } }
            }
        $groups = @($Documentation.ADGroups) | Where-Object { $_.MemberCount -gt 0 } | Sort-Object Name

        $adSection = @"
<section id="ad">
<h2>Active Directory</h2>
<h3>Gebruikers</h3>
$(ConvertTo-IDocHtmlTable -Data $users -Property Name, OU, Enabled, LastLogonDate, Groups -EmptyText 'Geen gegevens uit Active Directory.')
<h3>Groepen met leden</h3>
$(ConvertTo-IDocHtmlTable -Data $groups -Property Name, OU, GroupScope, MemberCount, Members, DisabledMembers -EmptyText 'Geen gegevens uit Active Directory.')
</section>
"@

        # --- De volledige pagina ---------------------------------------------

        $warningCount = @($Documentation.Warnings).Count
        $serverCount = @($Documentation.Servers).Count

        # Enkelvoud bij 1 (1 server, 1 waarschuwing), anders meervoud (0 of 2 servers).
        $countText = {
            param($Count, $Singular, $Plural)
            if ($Count -eq 1) { "1 $Singular" } else { "$Count $Plural" }
        }
        $summary = @(
            & $countText $serverCount 'server' 'servers'
            & $countText $warningCount 'waarschuwing' 'waarschuwingen'
            & $countText $changeCount 'wijziging' 'wijzigingen'
        ) -join ' &middot; '

        $html = @"
<!DOCTYPE html>
<html lang="nl">
<head>
<meta charset="utf-8">
<title>InfraDoc &ndash; documentatie van $($generated.ToString('dd/MM/yyyy HH:mm'))</title>
<style>
  /* Kleuren: warme bruintinten. Een kleur aanpassen = een regel hier. */
  :root {
    --bruin: #5a3825;        /* donkerbruin: titels, tabelkoppen */
    --goud: #a8895f;         /* goudbruin: accenten, lijnen, links */
    --creme: #f5ede0;        /* creme: achtergrond van kaders */
    --zand: #e8dccb;         /* zand: randen */
    --papier: #faf7f2;       /* achtergrond van de pagina */
    --tekst: #3b2a20;
  }
  body { font-family: Segoe UI, Arial, sans-serif; margin: 0; padding: 2em; background: var(--papier); color: var(--tekst); line-height: 1.45; }
  header { background: var(--bruin); color: var(--creme); padding: 1.5em 2em; border-radius: 14px; margin-bottom: 1.5em; }
  header h1 { margin: 0; font-weight: 400; }
  header h1 span { color: var(--goud); }
  .sub { color: var(--zand); margin: 0.3em 0 0; }
  section, nav { background: #fff; border: 1px solid var(--zand); border-radius: 14px; padding: 0.5em 1.5em 1em; margin-bottom: 1.5em; }
  h2 { color: var(--bruin); font-weight: 500; border-bottom: 2px solid var(--goud); padding-bottom: 0.2em; }
  h3 { color: var(--goud); margin-bottom: 0.3em; }
  a { color: var(--bruin); }
  a:hover { color: var(--goud); }
  table { border-collapse: collapse; margin-bottom: 1em; font-size: 0.9em; }
  th, td { border: 1px solid var(--zand); padding: 0.4em 0.7em; text-align: left; vertical-align: top; }
  th { background: var(--bruin); color: var(--creme); font-weight: 500; }
  tr:nth-child(even) td { background: var(--papier); }
  /* De ernst blijft rood, geel en zand: zo zie je meteen wat dringend is. */
  tr.hoog td { background: #f6d5cf; }
  tr.middel td { background: #f8e8c4; }
  tr.laag td { background: var(--creme); }
  /* Wijzigingen: groen = nieuw, rood = verwijderd, geel = gewijzigd. */
  tr.nieuw td { background: #dcebd2; }
  tr.verwijderd td { background: #f6d5cf; }
  tr.gewijzigd td { background: #f8e8c4; }
  .leeg { color: var(--goud); font-style: italic; }
  .fout { color: #9b2c1f; font-weight: bold; }
  nav ul { columns: 2; }
  @media print { body { background: #fff; } nav { display: none; } section { page-break-inside: avoid; } }
</style>
</head>
<body>
<header>
<h1>InfraDoc &ndash; documentatie van het <span>netwerk</span></h1>
<p class="sub">Gemaakt op $($generated.ToString('dd/MM/yyyy HH:mm')) &middot; $summary</p>
</header>

<nav>
<h2>Inhoud</h2>
<ul>
<li><a href="#waarschuwingen">Waarschuwingen</a></li>
<li><a href="#wijzigingen">Wijzigingen</a></li>
<li><a href="#overzicht">Overzicht van de servers</a></li>
$($toc -join "`n")
<li><a href="#ad">Active Directory</a></li>
</ul>
</nav>

<section id="waarschuwingen">
<h2>Waarschuwingen</h2>
$warningTable
</section>

<section id="wijzigingen">
<h2>Wijzigingen</h2>
$changeSection
</section>

<section id="overzicht">
<h2>Overzicht van de servers</h2>
$overviewTable
</section>

$($sections -join "`n")

$adSection
</body>
</html>
"@

        # --- Wegschrijven ----------------------------------------------------

        $file = Join-Path -Path $folder -ChildPath ('InfraDoc_{0:yyyyMMdd_HHmm}.html' -f $generated)

        # ShouldProcess: met -WhatIf toont PowerShell enkel wat er zou gebeuren.
        if ($PSCmdlet.ShouldProcess($file, 'HTML-rapport maken')) {
            if (-not (Test-Path -Path $folder -PathType Container)) {
                New-Item -ItemType Directory -Path $folder -Force -ErrorAction Stop | Out-Null
            }
            # UTF8: zodat letters als e met accent goed verschijnen in elke browser.
            Set-Content -Path $file -Value $html -Encoding UTF8 -ErrorAction Stop
            Get-Item -Path $file
        }
    }
}
