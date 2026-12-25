# InfraDoc

**Automatische documentatie van een Windows-netwerk, met PowerShell.**

InfraDoc is een PowerShell-module die een Windows-omgeving automatisch inventariseert. Met één commando zoekt de tool alle servers in Active Directory, verzamelt per server de belangrijkste gegevens, en meldt wat er mis is.

Werkstuk voor het vak *System Automation & Scripting* (Erasmushogeschool Brussel) – Nolween Sine, 2026–2027.

> **Status (25 december 2026):** het MVP is klaar. Het verzamelen van gegevens, het hoofdcommando, parallel scannen, `-Credential`, de waarschuwingen, het HTML-rapport en change tracking werken en zijn getest op een labomgeving. Zie [Stand van zaken](#stand-van-zaken).

---

## Inhoud

- [Het probleem](#het-probleem)
- [Wat InfraDoc doet](#wat-infradoc-doet)
- [Vereisten](#vereisten)
- [Installatie](#installatie)
- [Snelstart](#snelstart)
- [Functies](#functies)
- [Configbestand](#configbestand)
- [Waarschuwingen](#waarschuwingen)
- [Structuur van het project](#structuur-van-het-project)
- [Tests](#tests)
- [Labomgeving](#labomgeving)
- [Analyse (SWOT)](#analyse-swot)
- [Ontwerpkeuzes](#ontwerpkeuzes)
- [Geleerd onderweg](#geleerd-onderweg)
- [Beperkingen](#beperkingen)
- [Stand van zaken](#stand-van-zaken)
- [Gebruik van AI](#gebruik-van-ai)
- [Bronnen](#bronnen)

---

## Het probleem

Een externe IT-partner die bij een KMO of school begint, treft vaak een omgeving aan die nergens gedocumenteerd is. Niemand weet nog precies welke servers er zijn, welke rollen ze draaien, welke shares er bestaan of welk personeel in welke groep zit. Een handleiding opstellen kost uren, en ze is verouderd zodra iemand iets wijzigt. In een omgeving met tientallen servers en honderden gebruikers is dat met de hand niet meer haalbaar.

## Wat InfraDoc doet

InfraDoc beantwoordt drie vragen:

1. **Wat is er?** Alle servers in het domein, met hun systeem, schijven, netwerk, rollen, shares en printers, en alle gebruikers en groepen in Active Directory.
2. **Wat is er mis?** Waarschuwingen voor risico's en problemen, zoals een bijna volle schijf of een share waar iedereen alles mag.
3. **Wat is er veranderd?** Een vergelijking met de vorige run: nieuwe, verwijderde en gewijzigde servers, schijven, rollen, shares, printers, gebruikers en groepen.

De gebruiker hoeft niet te weten welke servers er zijn: InfraDoc vraagt het zelf aan Active Directory.

## Vereisten

- **PowerShell 5.1** (standaard op Windows Server) of **PowerShell 7**
- **ActiveDirectory-module** (RSAT) voor het zoeken van servers en het AD-overzicht. Op een domeincontroller is die er al.
- **PowerShell Remoting (WinRM)** naar de servers. Op Windows Server staat dat standaard aan. Voor de eigen computer is het niet nodig: daar gebruikt InfraDoc DCOM.
- Een account met **beheerdersrechten** op de servers en leesrechten in Active Directory
- Voor de tests: **Pester 5** of hoger, en **PSScriptAnalyzer**

## Installatie

1. Download of kloon de repo:
   ```powershell
   git clone https://github.com/NolweenS/Automatic-Documentation.git
   ```
2. Kopieer de map `InfraDoc` naar de computer van waaruit je wilt documenteren, bv. een domeincontroller of beheerserver.
3. Gekopieerd van een andere computer? Haal dan de markering "van het internet" weg:
   ```powershell
   Get-ChildItem .\InfraDoc -Recurse | Unblock-File
   ```
4. Laad de module:
   ```powershell
   Import-Module .\InfraDoc -Force
   ```

## Snelstart

**Alles documenteren in één commando:**

```powershell
$doc = Invoke-IDocDocumentation -Verbose
```

InfraDoc zoekt alle servers in AD, controleert of ze bereikbaar zijn, verzamelt alle gegevens, berekent de waarschuwingen en vergelijkt met de vorige run. Daarna bewaart het een nieuwe snapshot. Een voortgangsbalk toont waar de tool mee bezig is, en elke stap komt in een logbestand.

**Het resultaat bekijken:**

```powershell
$doc.Servers  | Format-Table                                  # welke servers, en hun status
$doc.Warnings | Format-Table Severity, ComputerName, Message -Wrap   # wat er mis is
$doc.Disks    | Format-Table ComputerName, Drive, SizeGB, FreePercent
$doc.Shares   | Format-Table ComputerName, Share, EveryoneRight
$doc.Changes  | Format-Table Change, Category, ComputerName, Subject, Property, OldValue, NewValue   # wat er veranderd is
```

**Een HTML-rapport maken en openen:**

```powershell
$report = $doc | Export-IDocReport          # in de map OutputPath uit het configbestand
Invoke-Item $report                         # opent het rapport in de browser
```

Of alles in één regel: `Invoke-IDocDocumentation | Export-IDocReport`. Met `-WhatIf` toont `Export-IDocReport` enkel waar het rapport zou komen, zonder het te maken.

**Enkel bepaalde servers:**

```powershell
Invoke-IDocDocumentation -ComputerName FS01, SRV01
```

**Met een ander account** (PowerShell vraagt de gebruikersnaam en het wachtwoord):

```powershell
Invoke-IDocDocumentation -Credential (Get-Credential)
```

**Vergelijken zonder een nieuwe snapshot te bewaren** (bv. voor een test):

```powershell
Invoke-IDocDocumentation -NoSnapshot
```

**Help:** elke functie heeft uitleg en voorbeelden.

```powershell
Get-Help Invoke-IDocDocumentation -Full
Get-Help Get-IDocShareInfo -Examples
```

## Functies

### Hoofdcommando

| Functie | Wat ze doet |
|---|---|
| `Invoke-IDocDocumentation` | Leest het configbestand, bepaalt de servers, controleert de bereikbaarheid, opent een CIM-sessie per server, roept alle collectors aan, haalt het AD-overzicht op, berekent de waarschuwingen en vergelijkt met de vorige snapshot. Geeft alles terug in één object. Met `-NoSnapshot` wordt er wel vergeleken, maar geen nieuwe snapshot bewaard. Met `-Credential` draait alles met een ander account. |

**Parallel scannen.** `Invoke-IDocDocumentation` opent een keer een CIM-sessie per bereikbare server (WinRM; DCOM voor de eigen computer), geeft die in groepjes van `ThrottleLimit` aan alle collectors, en sluit ze in een `finally`, ook bij een fout. Elke collector bevraagt zo alle servers in één aanroep. Een fout bij een server stopt de andere niet: die server krijgt de status `Onbereikbaar`, met de foutmelding. Zie [het resultaat na het inbouwen](#resultaat-na-het-inbouwen).

**Een ander account.** Met `-Credential` gaat het account naar `Find-IDocServer`, `Test-WSMan`, `New-CimSession` en de AD-collectors, enkel als het ingevuld is. Het account komt nergens in het log, het resultaat of een snapshot.

Het resultaat bevat: `GeneratedAt`, `Config`, `Servers`, `SystemInfo`, `Disks`, `Network`, `Roles`, `Shares`, `Printers`, `ADUsers`, `ADGroups`, `Warnings`, `Changes` en `PreviousSnapshot` (de datum van de vorige snapshot).

### Servers vinden

| Functie | Wat ze doet |
|---|---|
| `Find-IDocServer` | Zoekt alle Windows Servers in Active Directory, met hun IP-adres en het aantal dagen sinds hun laatste aanmelding bij het domein |

### Collectors (gegevens per server)

Elke collector kan op twee manieren aangeroepen worden:

- met `-ComputerName` (ook via de pipeline): de servers een na een, handig om een collector apart te gebruiken;
- met `-CimSession`: alle servers in één aanroep, via open sessies. Zo werkt `Invoke-IDocDocumentation`.

Voor een onbereikbare server geeft een collector een object met de status `Onbereikbaar` in plaats van te crashen. De uitvoer is in beide gevallen dezelfde.

| Functie | Wat ze verzamelt |
|---|---|
| `Get-IDocSystemInfo` | Besturingssysteem, versie, laatste herstart, domein, processor, geheugen |
| `Get-IDocDiskInfo` | Lokale schijven, grootte, vrije ruimte in GB en % |
| `Get-IDocNetworkInfo` | IPv4-adres, subnetmasker, gateway, DNS-servers, DHCP, MAC-adres |
| `Get-IDocRoleInfo` | Geïnstalleerde rollen en onderdelen, met het onderscheid tussen hoofdrol en onderdeel |
| `Get-IDocShareInfo` | Shares (zonder verborgen beheershares), hun rechten, het type (map of printer) en het recht van Everyone |
| `Get-IDocPrinterInfo` | Printers, stuurprogramma, poort, of ze gedeeld zijn, en hun status |

Voorbeelden:

```powershell
Find-IDocServer | Get-IDocDiskInfo | Where-Object FreePercent -lt 10

$sessions = New-CimSession -ComputerName FS01, SRV01
Get-IDocRoleInfo -CimSession $sessions      # beide servers tegelijk
$sessions | Remove-CimSession
```

### Active Directory

| Functie | Wat ze verzamelt |
|---|---|
| `Get-IDocADUserInfo` | Gebruikers, hun OU, of ze ingeschakeld zijn, laatste aanmelding, groepen |
| `Get-IDocADGroupInfo` | Groepen, hun leden en de leden die uitgeschakeld zijn |

Voorbeeld: `Get-IDocADUserInfo | Group-Object OU` toont de OU-structuur.

### Waarschuwingen

| Functie | Wat ze doet |
|---|---|
| `Get-IDocWarning` | Voert alle waarschuwingsregels uit op het resultaat van `Invoke-IDocDocumentation`, de ernstigste eerst |

### Change tracking

| Functie | Wat ze doet |
|---|---|
| `Compare-IDocSnapshot` | Vergelijkt een vorige documentatie (een snapshot) met de huidige, en geeft een object per wijziging terug |

Na elke run bewaart InfraDoc een **snapshot**: de gegevens als JSON-bestand in `SnapshotPath`, met de datum en het uur in de naam (`InfraDoc_20261224_165230.json`). De instellingen en de waarschuwingen zitten er niet in. De volgende run vergelijkt met de nieuwste snapshot. Bij de eerste run is er nog niets om mee te vergelijken. Lukt het bewaren niet (bv. geen schrijfrechten), dan volgt een waarschuwing, maar de documentatie stopt niet.

Elke wijziging heeft: `Change` (`Nieuw`, `Verwijderd` of `Gewijzigd`), `Category`, `ComputerName`, `Subject`, `Property`, `OldValue` en `NewValue`.

| Onderdeel | Herkend aan | Vergeleken eigenschappen |
|---|---|---|
| Servers | naam | status (bv. OK → Onbereikbaar) |
| Systeem | server | OS, CPU, geheugen |
| Schijven | server + schijf | label, grootte |
| Netwerk | server + adapter | IP, subnetmasker, gateway, DNS, DHCP |
| Rollen | server + naam | nieuw of verwijderd |
| Shares | server + share | pad, rechten |
| Printers | server + printer | stuurprogramma, poort, gedeeld |
| Gebruikers | naam | OU, ingeschakeld, groepen |
| Groepen | naam | leden |

Wat **niet** vergeleken wordt, om valse meldingen te vermijden:

- waarden die bij elke run anders zijn: vrije ruimte, laatste herstart, laatste aanmelding, status van een printer;
- de gegevens van een server die in een van de twee runs niet bereikbaar was. Anders zouden al zijn schijven en rollen als "Verwijderd" verschijnen. De wijziging van de status zelf wordt wel gemeld;
- Active Directory, als de gebruikers in een van de twee runs ontbreken (bv. geen ActiveDirectory-module);
- printers die RDP doorgeeft (poort `TS...`): die krijgen bij elke RDP-sessie een ander nummer.

### Rapport

| Functie | Wat ze doet |
|---|---|
| `Export-IDocReport` | Zet het resultaat van `Invoke-IDocDocumentation` om naar een HTML-pagina en geeft het bestand terug. Ondersteunt `-WhatIf`. |

Wat er in het rapport staat:

- een inhoudstafel met een link naar elke server;
- bovenaan een teller: het aantal servers, waarschuwingen en wijzigingen;
- de waarschuwingen, met een kleur per ernst (rood = Hoog, geel = Middel, zand = Laag);
- de wijzigingen sinds de vorige snapshot, met een kleur per soort (groen = Nieuw, rood = Verwijderd, geel = Gewijzigd). Bij de eerste run meldt het rapport dat er nog niets te vergelijken is;
- een overzicht van alle servers: status, OS, CPU, geheugen, laatste herstart;
- een sectie per server: schijven, netwerk, rollen, shares en printers. Een onbereikbare server krijgt een rode melding;
- Active Directory: de gebruikers per OU, en de groepen die leden hebben.

Het rapport heeft geen internet nodig: de opmaak (CSS) zit in het bestand zelf. Tekst uit de servers wordt gecodeerd, zodat bv. `<script>` in de naam van een share als gewone tekst verschijnt en niet uitgevoerd wordt. Standaardonderdelen en standaardprinters uit `HideFeatures` en `HidePrinters` worden niet getoond.

**Voorbeeld uit het lab (22 december 2026).** De twee bewuste fouten uit de testdata (de share Publiek en jan.willems) verschijnen als waarschuwing; SRV01 antwoordde niet en wordt als onbereikbaar gemeld, terwijl DC01 en FS01 gewoon gedocumenteerd zijn.

![Titel, inhoudstafel en waarschuwingen](docs/screenshots/rapport-01-titel-waarschuwingen.png)

![Overzicht van de servers, met SRV01 onbereikbaar](docs/screenshots/rapport-02-overzicht-servers.png)

Meer screenshots in [docs/screenshots](docs/screenshots): [DC01](docs/screenshots/rapport-03-dc01.png), [FS01 met de share Publiek](docs/screenshots/rapport-04-fs01.png), [SRV01 en de AD-gebruikers](docs/screenshots/rapport-05-srv01-onbereikbaar-ad-gebruikers.png), [de AD-groepen](docs/screenshots/rapport-06-ad-groepen.png).

## Configbestand

Alle instellingen staan in `InfraDoc\InfraDoc.config.psd1`, niet in de code. Ontbreekt een instelling, dan geldt de standaardwaarde. Een onbekende instelling (bv. een typfout) geeft een waarschuwing; een ongeldige waarde stopt de tool met een duidelijke melding.

| Instelling | Standaard | Betekenis |
|---|---|---|
| `OutputPath` | `C:\InfraDoc\Output` | Map voor het rapport |
| `SnapshotPath` | `C:\InfraDoc\Snapshots` | Map voor de snapshots (change tracking) |
| `LogPath` | `C:\InfraDoc\Logs` | Map voor het logbestand (een bestand per dag) |
| `ComputerName` | leeg | Leeg = alle servers uit AD; ingevuld = enkel deze servers |
| `SearchBase` | leeg | Enkel servers zoeken in deze OU |
| `ThrottleLimit` | `10` | Hoeveel servers een collector tegelijk bevraagt (de sessies gaan in groepjes van deze grootte naar de collectors) |
| `DiskFreePercentWarning` | `10` | Waarschuwing onder dit percentage vrije ruimte |
| `StaleLogonDays` | `90` | Na zoveel dagen zonder aanmelding: mogelijk verouderd account |
| `HideFeatures` | standaardonderdelen | Rollen die het rapport verbergt (Windows PowerShell, Defender, BitLocker, ...). Jokertekens toegelaten, bv. `'BitLocker*'` |
| `HidePrinters` | standaardprinters | Printers die het rapport verbergt (Microsoft Print to PDF, ...). Jokertekens toegelaten, bv. `'Microsoft Print to PDF*'`. Printers die RDP doorgeeft (poort `TS...`) verbergt het rapport altijd. |
| `IgnoreAccounts` | `Guest`, `krbtgt` | Ingebouwde accounts die de waarschuwingen overslaan |

Een ander configbestand gebruiken: `Invoke-IDocDocumentation -ConfigPath C:\pad\naar\config.psd1`

## Waarschuwingen

Elke waarschuwing is een aparte regel. Een nieuwe controle toevoegen = een nieuwe functie in `Private` en een regel in de lijst van `Get-IDocWarning`.

| Regel | Ernst | Wanneer |
|---|---|---|
| Schijfruimte | Hoog | Vrije ruimte lager dan `DiskFreePercentWarning` |
| Shares | Hoog | Everyone heeft Change of Full op een map. Everyone: Read (zoals op SYSVOL) en printershares zijn normaal en geven geen waarschuwing. |
| Active Directory | Middel | Een uitgeschakeld account zit nog in een groep (behalve `IgnoreAccounts`) |
| Servers | Middel / Laag | Een server is onbereikbaar (Middel), of meldde zich al lang niet meer aan (Laag: mogelijk verouderd account) |

Elke waarschuwing heeft dezelfde eigenschappen: `Severity`, `Category`, `ComputerName`, `Subject`, `Message` en `Advice` (wat je eraan kunt doen).

## Structuur van het project

```
Automatic-Documentation\
├─ InfraDoc\                       de module
│  ├─ InfraDoc.psd1                manifest
│  ├─ InfraDoc.psm1                laadt alle functies uit Public en Private
│  ├─ InfraDoc.config.psd1         configbestand
│  ├─ Public\                      functies voor de gebruiker
│  └─ Private\                     interne hulpfuncties en waarschuwingsregels
├─ tests\                          Pester-tests, een bestand per functie
├─ Lab\
│  └─ New-LabTestData.ps1          maakt testdata aan in het lab
└─ docs\
   ├─ voorstel.md                  goedgekeurd projectvoorstel
   ├─ screenshots\                 screenshots van het rapport op het lab
   └─ stand-van-zaken.md           stand van zaken voor het coachingmoment (16 december)
```

- **Public / Private:** enkel de functies in `Public` staan in `FunctionsToExport` en zijn zichtbaar voor de gebruiker. `Private` bevat de hulpfuncties (`New-IDocCimParameter`, `Invoke-IDocCimQuery`, `Assert-IDocADModule`, `Get-IDocConfig`, `Write-IDocLog`, `ConvertTo-IDocHtmlTable`, `Test-IDocNameMatch`, `Save-IDocSnapshot`, `Get-IDocLatestSnapshot`) en de waarschuwingsregels.
- **Elke functie in een eigen bestand.** De `.psm1` laadt ze automatisch: een nieuwe functie toevoegen vraagt geen aanpassing aan de `.psm1`.
- **Prefix `IDoc`** in alle functienamen, om naamconflicten met andere modules te vermijden. `AD` viel af, omdat de ActiveDirectory-module die al gebruikt.

## Tests

```powershell
Invoke-Pester .\tests -Output Detailed
Invoke-ScriptAnalyzer -Path .\InfraDoc -Recurse
```

- **Ruim 200 Pester-tests**, allemaal groen. PSScriptAnalyzer vindt niets (met een paar gedocumenteerde uitzonderingen, telkens met de reden in de code).
- **Mocks** vervangen `Get-CimInstance`, de SMB- en AD-commando's door nepdata, zodat de tests ook zonder lab draaien. Voor de AD-commando's maken de tests een **stub** aan, omdat Pester geen commando kan mocken dat niet bestaat.
- De tests controleren niet enkel het normale geval, maar ook **wat er misgaat**: een offline server, foute invoer, een kapot configbestand of een kapotte snapshot, AD dat niet bereikbaar is, een snapshot die niet bewaard kan worden.
- Voor parallel scannen maken de tests echte sessie-objecten zonder verbinding (`New-CimSession -SkipTestConnection`). Elke collector wordt getest met twee servers waarvan er een een fout geeft: de andere moet toch gedocumenteerd worden. Het hoofdcommando wordt getest op het sluiten van de sessies (ook bij een fout), een server zonder sessie, `ThrottleLimit` en het doorgeven van `-Credential`.
- Voor de snapshots gebruiken de tests `$TestDrive`, een tijdelijke map van Pester, zodat er niets op de echte schijf terechtkomt.
- Elke functie is ook getest in **PowerShell 5.1** en op de **labomgeving**.

## Labomgeving

Het lab draait in **Azure for Students**, in de regio Poland Central.

| Server | Rol | Privé-IP |
|---|---|---|
| DC01 | Domeincontroller en DNS voor `lab.local` | 172.16.0.4 |
| FS01 | Fileserver, met een dataschijf van 32 GB (F:) | 172.16.1.4 |
| SRV01 | Webserver (IIS) en printserver | 172.16.1.5 |

Alle servers: Windows Server 2025 Datacenter, 2 vCPU en 4 GB RAM.

- **Beveiliging:** enkel DC01 heeft een publiek IP, en RDP staat enkel open voor mijn eigen IP-adres. FS01 en SRV01 bereik ik via DC01 (jump host).
- **Testdata:** het script `Lab/New-LabTestData.ps1` maakt OU's, groepen, vijf testgebruikers en shares aan, met **twee bewuste fouten** om de waarschuwingen te testen: een uitgeschakeld account dat nog in een groep zit (jan.willems in GRP_HR), en een share waar Everyone alles mag (Publiek).
- **Kosten:** Azure for Students geeft $100 tegoed. Auto-shutdown werkt niet in Poland Central, dus de VM's worden na elke werksessie gestopt via de portal. Een budgetalarm waarschuwt bij $25.

## Analyse (SWOT)

| | |
|---|---|
| **Sterktes** | Windows stelt bijna alle info beschikbaar via CIM en de ActiveDirectory-module, zonder extra software op de servers. PowerShell Remoting staat standaard aan op Windows Server. De basis van Windows Server en AD ken ik uit vorige vakken. |
| **Zwaktes** | Geen centrale documentatie; kennis zit in de hoofden van mensen. Handmatige documentatie veroudert snel. Fouten zoals te ruime rechten of vergeten accounts blijven onopgemerkt. |
| **Kansen** | Snellere overdracht naar een nieuwe IT-partner. Audits en GDPR: aantonen wie toegang heeft tot welke gegevens. Wijzigingen opsporen door runs te vergelijken. |
| **Bedreigingen** | Zie de tabel hieronder. |

| Bedreiging | Hoe InfraDoc ermee omgaat |
|---|---|
| Onbereikbare servers | Vooraf testen met `Test-WSMan`; de server wordt overgeslagen en gemarkeerd als `Onbereikbaar` of `Mogelijk verouderd account` |
| Ontbrekende rechten of modules | Duidelijke melding van wat ontbreekt (bv. RSAT); de rest van de documentatie loopt verder |
| PowerShell 5.1 versus 7 | Code geschreven voor 5.1, getest in beide versies; bestanden met accenten als UTF-8 met BOM |
| Gevoelige info in het rapport | Nooit wachtwoorden verzamelen; rapporten, snapshots en logs staan in `.gitignore` |
| Veel servers maken de scan traag | CIM-sessies voor alle servers tegelijk, in groepjes van `ThrottleLimit`. Gemeten op het lab: de volledige documentatie van drie servers van 7,0 s naar 2,4 s (warm). Zie [de design-test](#design-test-parallel-scannen) en [het resultaat na het inbouwen](#resultaat-na-het-inbouwen). |
| Valse alarmen | Standaardinstellingen (SYSVOL, printershares, Guest, krbtgt) worden herkend en overgeslagen |

## Ontwerpkeuzes

Een overzicht van de keuzes. Waar een design-test uitgevoerd is, staat die eronder; de andere design-tests volgen.

| Onderdeel | Gekozen | Alternatief | Waarom |
|---|---|---|---|
| Servers vinden | `Get-ADComputer` | handmatige lijst | Vindt ook servers die niemand kent; een lijst opgeven blijft mogelijk |
| Info ophalen | `Get-CimInstance` | `Get-WmiObject` | `Get-WmiObject` bestaat niet meer in PowerShell 7 |
| Configbestand | `.psd1` | JSON | Commentaar toegelaten; `Import-PowerShellDataFile` voert geen code uit |
| Rollen | `Win32_ServerFeature` (CIM) | `Get-WindowsFeature` | Werkt op afstand via CIM, zoals de andere collectors |
| Shares | `Get-SmbShare` + zelf filteren | `Get-SmbShare -Special $false` | De tweede geeft een fout op een server zonder gewone shares |
| Rapport | `ConvertTo-Html` + CSS | PSWriteHTML | Ingebouwd, sneller, klein bestand; zie [de design-test](#design-test-html-rapport) |
| Snapshots | JSON (`ConvertTo-Json`) | `Export-Clixml` | Leesbaar voor een mens en voor andere tools; de datums komen in PowerShell 5.1 als tekst terug, dus die zet ik zelf om met `[datetime]` |
| Snapshots vergelijken | eigen vergelijking met een opzoektabel per sleutel | `Compare-Object` | `Compare-Object` zegt enkel dat een object anders is, niet welke eigenschap, en ook niet de oude en de nieuwe waarde |
| Parallel scannen | `Get-CimInstance -CimSession $sessions` (CIM met alle servers tegelijk) | een voor een, `Invoke-Command`, `Start-Job`, `ForEach-Object -Parallel` | Snelst in elke meting, werkt in 5.1, past bij de collectors; zie [de design-test](#design-test-parallel-scannen) |

### Design-test: HTML-rapport

Ik vergeleek twee manieren om het rapport te maken, op mijn eigen pc,
met dezelfde gegevens (`$doc` van Invoke-IDocDocumentation).

| Criterium | ConvertTo-Html + eigen CSS | PSWriteHTML |
|---|---|---|
| Installatie nodig | Neen, ingebouwd in PowerShell | Ja, `Install-Module`, per PowerShell-versie (5.1 en 7 gebruiken een andere map) en met internet |
| Tijd in PowerShell 7 | 31 ms (volledig rapport) | 4 429 ms (één tabel) |
| Tijd in PowerShell 5.1 | 9 ms (eerste keer 60 ms) | 2 776 ms (één tabel, module al geladen) |
| Bestandsgrootte | ± 4,7 KB | ± 2,7 MB |
| Werkt zonder internet | Ja | Ja (alle JavaScript zit in het bestand) |
| Zoeken, sorteren, exporteren | Neen | Ja (zoekvak, sorteren, Excel, CSV, PDF) |
| Opbouw van het rapport | volledig zelf bepaald | elke sectie zelf toevoegen |

**Keuze:** ConvertTo-Html met eigen CSS.

**Waarom:** het is ingebouwd, dus een beheerder moet niets installeren op de
servers. Het werkt meteen in PowerShell 5.1 en 7, is veel sneller en maakt een
klein bestand. PSWriteHTML heeft handige extra's (zoeken, sorteren,
exporteren), maar is een extra module van buitenaf, moet per PowerShell-versie
geïnstalleerd worden en maakt een bestand van 2,7 MB.

**Mogelijke uitbreiding:** een optie `-Interactive` die PSWriteHTML gebruikt
als het geïnstalleerd is, voor grote netwerken met veel gebruikers.

### Design-test: parallel scannen

Ik mat hoe lang het duurt om de rollen (Win32_ServerFeature) van drie servers
(DC01, FS01, SRV01) op te vragen, het traagste deel van de tool, op vier manieren.

| Optie | Net na opstarten | Warm | Na herstart WMI |
|---|---|---|---|
| A. Een voor een (`foreach`) | 93,9 s | 1,7 s | 1,6 s |
| B. `Get-CimInstance -ComputerName $servers` | 0,6 s\* | 0,4 s | 0,6 s |
| C. `Invoke-Command -ComputerName $servers` | 6,7 s\* | 1,1 s | 1,4 s |
| D. `Start-Job` per server | 3,4 s\* | 5,3 s | – |

\* Gemeten na A, dus op servers die al "opgewarmd" waren. Deze drie waarden
zijn daarom niet echt vergelijkbaar met de 93,9 s van A.

Met twee onbereikbare servers: A 42,7 s (de wachttijden tellen op),
B 21,1 s, C 21,2 s, D 24,6 s (een keer wachten).

`ForEach-Object -Parallel` kon ik niet testen: dat bestaat enkel in
PowerShell 7, en Windows Server heeft standaard enkel 5.1.

**Vaststellingen:**
- Een voor een is het traagst, en de wachttijd op onbereikbare servers telt op.
- Start-Job start per server een nieuwe PowerShell: dat kost telkens tijd.
- De eerste meting (93,9 s) was net na het opstarten van de servers. Met een
  herstart van de WMI-dienst kon ik dat niet nabootsen. De oorzaak is dus
  waarschijnlijk dat Windows na het opstarten nog bezig is.

**Keuze:** optie B, CIM met meerdere computers tegelijk.

**Waarom:** het snelst in elke meting, werkt in PowerShell 5.1, en past bij de
tool, want alle collectors gebruiken al CIM. Met `New-CimSession` maak ik een
verbinding per server die alle collectors kunnen hergebruiken. Daar kan ook
`-Credential` bij, voor een ander account.

#### Resultaat na het inbouwen

Op het lab met DC01, FS01 en SRV01, de volledige documentatie (`Invoke-IDocDocumentation`):

| Meting | Oud: een server per keer | Nieuw: CIM-sessies tegelijk |
|---|---|---|
| Servers net herstart | 164,8 s | 2,7 s (\*) |
| Warm | 7,0 s | 2,4 s |

\* De oude versie liep eerst en betaalde de opstarttijd van de servers.
De eerlijke vergelijking is de warme meting: ongeveer 3 keer sneller.
Beide versies vonden exact hetzelfde (6 schijven, 85 rollen, 8 shares).

## Geleerd onderweg

- **Het lab vindt fouten die mocks niet vinden.** Mocks testen de code tegen mijn veronderstellingen; een echte omgeving test de veronderstellingen zelf. Voorbeelden: `Get-SmbShare -Special $false` gaf een fout op SRV01 (geen gewone shares), Everyone: Read op SYSVOL, de printershare, en de ruwe XML in de foutmelding van `Test-WSMan`. Voor elke fout kwam er een test bij.
- **`@($null)` is geen lege lijst.** Als AD geen servers vindt, geeft `@($found.Name)` een lijst met een leeg element. Oplossing: `@($found | ForEach-Object { $_.Name })`.
- **PowerShell 5.1 en tekenset:** bestanden met é of ï moeten als UTF-8 met BOM opgeslagen worden.
- **Een oude versie in het geheugen:** na een update werkt de nieuwe code pas zeker in een nieuw PowerShell-venster.
- **Azure for Students:** maar vijf regio's toegestaan (te vinden via Policy → Affectations), en niet elke VM-grootte is overal beschikbaar.
- **`return $null` geeft echt een `$null` terug.** Bij een kapotte snapshot gaf `Get-IDocLatestSnapshot` daardoor twee dingen terug: de waarschuwing én een `$null`. Een gewone `return` geeft niets terug; wie het resultaat opvangt, krijgt toch `$null`.
- **JSON en datums:** `ConvertFrom-Json` maakt van een datum een `DateTime` in PowerShell 7, maar laat het tekst in 5.1. Met `[datetime]` werkt het in beide.
- **Niet elke wijziging is een echte wijziging.** Vrije ruimte, laatste herstart en printers die RDP doorgeeft veranderen bij elke run. Die vergelijkt de tool daarom niet.
- **Elk resultaat en elke fout weet van welke server ze komt.** Bij één aanroep voor alle servers heeft elk resultaat een eigenschap `PSComputerName`, en elke fout `OriginInfo.PSComputerName`. Zo verdeel ik alles weer per server.
- **Fouten in een mock gedragen zich anders.** Met `-ErrorAction SilentlyContinue -ErrorVariable` kwamen de fouten uit een Pester-mock niet in de variabele terecht. Met `2>&1` komen de fouten tussen de gewone uitvoer, en scheid ik ze op type (`ErrorRecord`). Dat werkt met echte CIM-fouten en met mocks.
- **Een server net na het opstarten is traag.** De eerste run na een herstart duurde een voor een 164,8 s; daarna 7,0 s. Een eerlijke vergelijking meet daarom beide versies "warm".
- **De tool vond een echt risico op mijn eigen pc:** een share `Users` met Everyone: Full, die ik daarna verwijderd heb.

## Beperkingen

- De Everyone-controle zoekt naar de accountnaam `Everyone`. Op een Windows in een andere taal heet die groep anders (bv. `Iedereen`).
- InfraDoc vindt enkel servers die lid zijn van het domein. Toestellen buiten het domein (een NAS, een Linux-server) vallen erbuiten.
- De rechten van shares worden getoond, maar nog niet de NTFS-rechten op de mappen zelf.
- De groepjes van `ThrottleLimit` worden na elkaar bevraagd: een groepje wacht op de traagste server erin.
- `-Credential` geldt niet voor de eigen computer: Windows aanvaardt geen ander account voor een verbinding met zichzelf. Die gebruikt altijd het account waarmee je aangemeld bent.
- Change tracking vergelijkt enkel met de nieuwste snapshot, niet met een snapshot naar keuze. Oude snapshots worden niet automatisch verwijderd.
- De wijzigingen tonen ook rollen en printers die het rapport verbergt (`HideFeatures`, `HidePrinters`).

## Stand van zaken

| Onderdeel | Status |
|---|---|
| Modulestructuur, manifest, configbestand, logging | ✅ Klaar |
| Labomgeving met testdata | ✅ Klaar |
| Servers vinden via AD, `-ComputerName`, configbestand | ✅ Klaar |
| Collectors: systeem, schijven, netwerk, rollen, shares, printers | ✅ Klaar |
| AD-overzicht: gebruikers, OU's, groepen | ✅ Klaar |
| Hoofdcommando `Invoke-IDocDocumentation` | ✅ Klaar |
| Waarschuwingen | ✅ Klaar |
| HTML-rapport `Export-IDocReport` | ✅ Klaar |
| Change tracking (JSON-snapshots, `Compare-IDocSnapshot`) | ✅ Klaar |
| Parallel scannen (CIM-sessies) en `-Credential` | ✅ Klaar, getest op het lab (ongeveer 3 keer sneller) |
| Design-tests documenteren | ✅ Rapport en parallel scannen |

De stand van zaken zoals voorgesteld op het coachingmoment van 16 december staat in [docs/stand-van-zaken.md](docs/stand-van-zaken.md), met bovenaan updates van 24 en 25 december. De tabel hierboven is de huidige stand.

**Werkwijze in Git:** een branch per fase (`Phase1/setup`, `Phase2/module-structuur`, `Phase3/collectors`, `Phase4/Hoofdcommando`, `Phase5/rapport`, `phase6/change-tracking`, `Phase7/parallell`), die via een pull request naar `main` gaat als alle tests groen zijn.

**Extra's na het MVP.** Nu het MVP klaar is, werk ik verder aan de extra's uit het [projectvoorstel](docs/voorstel.md):

| Extra | Status |
|---|---|
| Extra waarschuwingen, zoals accounts die al meer dan 90 dagen niet aangemeld zijn | 🟨 Gepland |
| Interactieve tabellen (zoeken, sorteren) met PSWriteHTML | 🟨 Gepland |
| Wekelijkse geplande taak die de documentatie bijwerkt | 🟨 Gepland |
| CI-pipeline met GitHub Actions: tests en PSScriptAnalyzer bij elke push | 🟨 Gepland |
| De outputmap afschermen, zodat enkel beheerders het rapport kunnen lezen | ❔ Nog niet zeker, afhankelijk van de tijd |
| Netwerkscan voor toestellen buiten het domein | ❔ Nog niet zeker, afhankelijk van de tijd |

Andere ideeën voor later: NTFS-rechten op de mappen van de shares.

## Gebruik van AI

Ik heb AI (Claude) gebruikt om ideeën te brainstormen, uitleg te krijgen over nieuwe technieken, het voorstel te structureren en als ondersteuning bij het schrijven en debuggen van code. In VS Code gebruik ik Claude Code, dat onder meer fouten opspoorde (zoals de `@($null)`-bug en de XML-foutmelding van `Test-WSMan`). GitHub Copilot stelde een deel van de commitberichten voor.

Elke stap, elk stuk code en de reden achter elke keuze heb ik bijgehouden in een werklogboek, zodat ik alles kan uitleggen.

## Bronnen

- Microsoft. *Get-CimInstance*. https://learn.microsoft.com/powershell/module/cimcmdlets/get-ciminstance
- Microsoft. *Invoke-Command*. https://learn.microsoft.com/powershell/module/microsoft.powershell.core/invoke-command
- Microsoft. *Get-ADComputer*. https://learn.microsoft.com/powershell/module/activedirectory/get-adcomputer
- Microsoft. *Get-SmbShareAccess*. https://learn.microsoft.com/powershell/module/smbshare/get-smbshareaccess
- Microsoft. *Import-PowerShellDataFile*. https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/import-powershelldatafile
- Microsoft. *ConvertTo-Html*. https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/convertto-html
- Microsoft. *about_Comment_Based_Help*. https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
- Microsoft. *Approved Verbs for PowerShell Commands*. https://learn.microsoft.com/powershell/scripting/developer/cmdlet/approved-verbs-for-windows-powershell-commands
- Pester. *Quick Start* en *Mocking*. https://pester.dev/docs/quick-start, https://pester.dev/docs/usage/mocking
- PowerShell. *PSScriptAnalyzer*. https://github.com/PowerShell/PSScriptAnalyzer
