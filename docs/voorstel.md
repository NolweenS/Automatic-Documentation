# Voorstel eindproduct – Automatische documentatie van het netwerk

**Student:** Nolween Sine  
**Vak:** System Automation & Scripting  
**Datum:** 23 november 2026 (versie 2)

## Probleemstelling

Een externe IT-partner die bij een KMO of school begint, treft vaak een omgeving aan die nergens gedocumenteerd is. Niemand weet nog precies welke servers er zijn, welke rollen ze draaien, welke shares er bestaan of welk personeel in welke groep zit. Een handleiding opstellen kost uren, en ze is verouderd zodra iemand iets wijzigt. In een omgeving met tientallen servers en honderden gebruikers is dat met de hand niet meer haalbaar.

De oplossing is een PowerShell-module die een Windows-omgeving automatisch inventariseert en er een leesbare HTML-handleiding van maakt. Een inventaris alleen is niet genoeg, want daarvan bestaan er al veel. De meerwaarde van mijn tool zit in twee vragen die een IT-partner zich altijd stelt:
- **Wat is er mis?** De tool geeft automatisch waarschuwingen bij risico's en problemen.
- **Wat is er veranderd?** De tool vergelijkt elke run met de vorige en toont de verschillen.

## MVP

- Servers automatisch ontdekken via Active Directory, of zelf kiezen met `-ComputerName` of een configbestand in `.psd1`-formaat
- De servers **parallel** inventariseren: OS, hardware, schijven, IP-configuratie, rollen, shares, printers
- AD-overzicht: OU-structuur, gebruikers per OU, groepen met leden
- **Waarschuwingen:** schijf met minder dan 10 % vrije ruimte, shares met "Everyone"-rechten, uitgeschakelde accounts die nog in groepen zitten. De drempelwaarden staan in het configbestand.
- **Change tracking:** elke run wordt opgeslagen als JSON-snapshot. De tool vergelijkt die met de vorige run en toont welke servers, rollen, shares en groepsleden erbij gekomen of verdwenen zijn.
- HTML-rapport met inhoudstafel, een overzicht van waarschuwingen en wijzigingen bovenaan, en één sectie per server
- Foutafhandeling: een offline server blokkeert het rapport niet
- Comment-based help, logging en Pester-tests voor de kernfuncties

## Extra's

- Extra waarschuwingen, zoals accounts die al meer dan 90 dagen niet ingelogd zijn
- Interactieve tabellen (zoeken/sorteren) via de module PSWriteHTML
- Wekelijkse geplande taak die de documentatie bijwerkt
- CI-pipeline met GitHub Actions die de tests en PSScriptAnalyzer draait bij elke push
- De outputmap automatisch afschermen zodat enkel admins het rapport kunnen lezen
- Netwerkscan voor toestellen buiten het domein

## Argumentatie per criterium

**Analyse.** Ik bouw een labomgeving in Hyper-V met een domeincontroller (DC01), een fileserver (FS01) en een applicatieserver (SRV01). Ik vul die met realistische OU's, gebruikers, groepen, shares en printers, en bouw er bewust fouten in, zoals een volle schijf, een share met "Everyone"-rechten en een uitgeschakeld account in een groep. Zo kan ik nagaan of mijn tool die fouten vindt.

SWOT-analyse van de huidige situatie en van een geautomatiseerde aanpak:

- **Sterktes**
  - Windows stelt bijna alle info beschikbaar via CIM en de ActiveDirectory-module, zonder extra software op de servers.
  - PowerShell Remoting (WinRM) staat standaard aan op Windows Server, dus ik kan meerdere servers tegelijk bevragen.
  - De basis van Windows Server en AD ken ik al uit vorige vakken.
- **Zwaktes**
  - Er is geen centrale documentatie, en kennis zit in de hoofden van mensen.
  - Handmatige documentatie veroudert snel en wordt zelden bijgewerkt.
  - Fouten zoals te ruime share-rechten of vergeten accounts blijven onopgemerkt, omdat niemand er gericht naar zoekt.
- **Kansen**
  - Een snellere overdracht naar een nieuwe IT-partner of beheerder.
  - Audits en GDPR: aantonen wie toegang heeft tot welke gegevens.
  - Door de rapporten te vergelijken, worden onverwachte wijzigingen zichtbaar, zoals een nieuwe admin of een nieuwe share.
- **Bedreigingen**
  - Onbereikbare servers (offline, firewall, WinRM uitgeschakeld). *Aanpak:* vooraf testen, de server overslaan en hem in het rapport markeren.
  - Ontbrekende rechten. *Aanpak:* een duidelijke melding van wat ontbreekt, plus een optionele `-Credential`-parameter.
  - Verschillen tussen PowerShell 5.1 en 7. *Aanpak:* code schrijven die op 5.1 werkt en testen op beide versies.
  - Gevoelige informatie in het rapport (IP's, gebruikersnamen). *Aanpak:* nooit wachtwoorden verzamelen en het rapport als vertrouwelijk behandelen.
  - Veel servers maken een sequentiële scan traag. *Aanpak:* de servers parallel scannen.

De volledige SWOT, met wat ik in het lab vaststel, komt in de README.

**Design.** De basis van Windows Server ken ik uit vorige vakken, maar het automatiseren ervan met PowerShell is nieuw voor mij. Daarom test ik per onderdeel meerdere opties in mijn lab, en vergelijk ik ze op vier criteria: werkt het op PowerShell 5.1, is er extra installatie nodig, hoe snel is het, en hoe goed kan ik fouten opvangen. In de README documenteer ik per onderdeel wat ik getest heb, het resultaat en mijn keuze.

De onderdelen en de opties die ik test:
- **Servers ontdekken:** `Get-ADComputer` tegenover een handmatige lijst. *Verwachting:* AD als standaard, omdat het ook onbekende servers vindt.
- **Info ophalen:** `Get-CimInstance` tegenover `Get-WmiObject`. *Verwachting:* CIM, omdat `Get-WmiObject` niet meer bestaat in PowerShell 7.
- **Parallel uitvoeren:** `Invoke-Command` met meerdere servers tegelijk, `Start-Job` en `ForEach-Object -Parallel`. *Verwachting:* `Invoke-Command`, omdat het ook in 5.1 parallel werkt. `ForEach-Object -Parallel` bestaat enkel in PowerShell 7.
- **Configbestand:** `.psd1` tegenover JSON. *Verwachting:* `.psd1`, omdat PowerShell het rechtstreeks en veilig inleest met `Import-PowerShellDataFile` (er wordt geen code uitgevoerd) en er commentaar in mag staan.
- **Snapshots en vergelijken:** JSON tegenover CSV, en vergelijken met `Compare-Object`. *Verwachting:* JSON, omdat het geneste gegevens bewaart, zoals een server met meerdere schijven.
- **Rapport:** `ConvertTo-Html` met eigen CSS tegenover PSWriteHTML. *Verwachting:* `ConvertTo-Html` voor het MVP, omdat het ingebouwd is. PSWriteHTML wordt een extra.

Via PowerShell spreek ik deze externe tools en modules aan: de **ActiveDirectory-module** (RSAT), **Pester**, **PSScriptAnalyzer** en, als extra, **PSWriteHTML**.

**Kennisverwerving.** In vorige vakken heb ik de basis van Windows en Linux gezien: een domein opzetten, Active Directory, shares en NTFS-rechten, en rollen installeren. Dat deed ik toen vooral via de grafische interface. Nieuw voor mij zijn:
- CIM en PowerShell Remoting, en servers parallel bevragen
- de AD-module en de cmdlets voor shares en rechten
- gegevens opslaan als JSON en twee versies vergelijken
- een eigen module met manifest bouwen
- testen met Pester

Ik leer dit zelfstandig via de officiële documentatie (zie bronnenlijst) en de voorbeelden uit de les. Ik werk stap voor stap: eerst één onderdeel op één server laten werken, daarna uitbreiden naar meerdere servers.

**Usability.** De doelgroep is een systeembeheerder of IT-partner.
- Eén commando zonder voorkennis: `Invoke-Documentation -OutputPath C:\Docs` zoekt zelf alle servers.
- Bovenaan het rapport staan eerst de waarschuwingen en wijzigingen, zodat de gebruiker meteen ziet waar hij moet beginnen.
- Een voortgangsbalk tijdens het scannen en duidelijke foutmeldingen in gewone taal.
- Comment-based help (`.SYNOPSIS`, `.DESCRIPTION`, `.EXAMPLE`) bij elke publieke functie, en een README met installatie-instructies en een snelstartgids.

**Robust.**
- Controles vooraf: is de AD-module aanwezig, zijn er voldoende rechten, is de server bereikbaar?
- `try/catch` per server: bij een fout gaat het script verder en wordt de fout gelogd.
- Bij de eerste run is er nog geen vorige snapshot. De tool meldt dat en gaat gewoon verder.
- Parametervalidatie met `[ValidateNotNullOrEmpty()]`, `[ValidateScript()]` en `[ValidateSet()]`, en een controle of het configbestand geldig is.
- `[CmdletBinding(SupportsShouldProcess)]` voor functies die bestanden schrijven, zodat `-WhatIf` en `-Confirm` werken.
- Een optionele `-Credential`-parameter, zonder wachtwoorden in de code.

**Uitbreidbaarheid.**
- Elk onderdeel van de inventaris (schijven, shares, rollen, ...) wordt een aparte functie die zijn resultaat altijd in dezelfde vorm teruggeeft.
- Elke waarschuwing is een aparte regel. Een nieuwe controle toevoegen is dus één nieuwe functie, zonder de rest aan te passen.
- Drempelwaarden en instellingen staan in het `.psd1`-configbestand en niet in de code.

**Best practices.**
- Een echte module met manifest, met publieke en interne functies in aparte mappen.
- Goedgekeurde werkwoorden, een vaste prefix in functienamen, `[CmdletBinding()]` en parameters met een vast type.
- Functies geven objecten terug en geen tekst.
- Performance: de servers worden parallel gescand, met één verbinding per server.
- Code controleren met PSScriptAnalyzer en regelmatig committen met Git.

**Testing.** Ik schrijf Pester-tests voor de belangrijkste functies. Concreet test ik:
- de parametervalidatie en het inlezen van het configbestand
- de waarschuwingen: geef ik 5 % vrije ruimte, dan moet er een waarschuwing komen, en bij 50 % niet
- de change tracking: twee test-snapshots met een bekend verschil moeten precies dat verschil opleveren
- de opbouw van het HTML-rapport
- wat er gebeurt bij problemen: een offline server, geen toegang, een ongeldig pad of geen vorige snapshot

Commando's die een echte server nodig hebben, zoals `Get-CimInstance` en `Get-ADComputer`, vervang ik in de tests door een nepversie (mock), zodat de tests ook zonder lab draaien.

## Planning (inlevering 8 januari 2027)

- 27 nov – 4 dec: lab opzetten, SWOT aanvullen, de opties uit Design testen en documenteren
- 5 – 11 dec: modulestructuur, configbestand, parallel inventariseren, eerste tests
- 12 – 18 dec: AD-overzicht, HTML-rapport, foutafhandeling, logging, help
- 19 – 23 dec: waarschuwingen en change tracking, tests aanvullen, **MVP klaar**
- 24 dec – 3 jan: extra's (rekening houdend met examens en feestdagen)
- 4 – 8 jan: buffer, README afwerken, demo voorbereiden

## Gebruik van AI

Ik heb AI (Claude) gebruikt om ideeën te brainstormen, uitleg te krijgen over nieuwe technieken en de structuur van dit voorstel op te zetten. De inhoud heb ik zelf nagekeken en aangepast. Tijdens het project gebruik ik AI om de basisconcepten en code beter te begrijpen.

## Bronnen

- Microsoft. (z.d.). *Get-CimInstance*. Microsoft Learn. https://learn.microsoft.com/powershell/module/cimcmdlets/get-ciminstance
- Microsoft. (z.d.). *Invoke-Command*. Microsoft Learn. https://learn.microsoft.com/powershell/module/microsoft.powershell.core/invoke-command
- Microsoft. (z.d.). *Get-ADComputer*. Microsoft Learn. https://learn.microsoft.com/powershell/module/activedirectory/get-adcomputer
- Microsoft. (z.d.). *Get-SmbShareAccess*. Microsoft Learn. https://learn.microsoft.com/powershell/module/smbshare/get-smbshareaccess
- Microsoft. (z.d.). *Import-PowerShellDataFile*. Microsoft Learn. https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/import-powershelldatafile
- Microsoft. (z.d.). *Compare-Object*. Microsoft Learn. https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/compare-object
- Microsoft. (z.d.). *ConvertTo-Html*. Microsoft Learn. https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/convertto-html
- Microsoft. (z.d.). *about_Comment_Based_Help*. Microsoft Learn. https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
- Microsoft. (z.d.). *Approved Verbs for PowerShell Commands*. Microsoft Learn. https://learn.microsoft.com/powershell/scripting/developer/cmdlet/approved-verbs-for-windows-powershell-commands
- Pester. (z.d.). *Quick Start* en *Mocking*. https://pester.dev/docs/quick-start, https://pester.dev/docs/usage/mocking
- PowerShell. (z.d.). *PSScriptAnalyzer*. GitHub. https://github.com/PowerShell/PSScriptAnalyzer
- EvotecIT. (z.d.). *PSWriteHTML*. GitHub. https://github.com/EvotecIT/PSWriteHTML
