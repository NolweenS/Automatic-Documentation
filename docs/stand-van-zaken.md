# Stand van zaken – InfraDoc (automatische documentatie van het netwerk)

**Student:** Nolween Sine

**Vak:** System Automation & Scripting

**Datum:** 16 december 2026

**GitHub-repo:** https://github.com/NolweenS/Automatic-Documentation

## Update 24 december 2026

Sinds het coachingmoment is het MVP bijna af. Enkel parallel scannen en `-Credential` moeten nog ingebouwd worden.

| Onderdeel | Status |
| --- | --- |
| `Get-IDocPrinterInfo`, `Get-IDocADUserInfo`, `Get-IDocADGroupInfo` | Klaar, getest op het lab |
| Configbestand (`.psd1`) met drempelwaarden, standaardwaarden en controle op typfouten | Klaar |
| Hoofdcommando `Invoke-IDocDocumentation`, met `Write-Progress` en logging | Klaar, getest op het lab |
| Waarschuwingen (schijfruimte, Everyone, uitgeschakelde accounts in groepen, onbereikbare servers) | Klaar, getest op het lab |
| HTML-rapport `Export-IDocReport` (`ConvertTo-Html` en CSS) | Klaar, getest op het lab |
| Change tracking met JSON-snapshots en `Compare-IDocSnapshot` | Klaar, getest op het lab |
| Design-tests: HTML-rapport en parallel scannen | Uitgevoerd en gedocumenteerd in de README |
| Parallel scannen en `-Credential` | Keuze gemaakt (CIM met alle servers tegelijk), inbouwen volgt |

**Kwaliteit:** ruim 160 Pester-tests, allemaal groen in PowerShell 7 en 5.1. PSScriptAnalyzer vindt niets in de module en de tests.

**Change tracking** vergelijkt niet enkel lijsten (wat is er nieuw, wat is verwijderd), maar ook eigenschappen, bv. een gebruiker die uitgeschakeld werd of een share met andere rechten. Waarden die bij elke run veranderen (vrije ruimte, laatste herstart) vergelijkt de tool niet, om valse meldingen te vermijden. In plaats van `Compare-Object` gebruik ik een eigen vergelijking: `Compare-Object` zegt niet welke eigenschap veranderd is, en ook niet de oude en de nieuwe waarde.

**Nieuwe planning**

| Periode | Wat |
| --- | --- |
| 28 dec – 3 jan | Parallel scannen en `-Credential` inbouwen, testen op het lab |
| 4 – 8 jan | README afwerken, documentatie, demo voorbereiden |

De rest van dit document is de stand van zaken zoals voorgesteld op 16 december.

## Kort

InfraDoc is een PowerShell-module die een Windows-omgeving automatisch inventariseert. Op dit moment vindt de module zelf alle servers via Active Directory en beschrijft ze met verschillende collectors. Alles is getest met Pester en op een echte labomgeving in Azure. Het MVP is voor ongeveer de helft af.

## Wat klaar is

**Labomgeving (Azure for Students, Poland Central)**

* DC01 (domeincontroller en DNS van `lab.local`), FS01 (fileserver met een dataschijf van 32 GB) en SRV01 (IIS en Print Server), alle drie Windows Server 2025.

* Enkel DC01 heeft een publiek IP, en RDP staat enkel open voor mijn eigen IP. FS01 en SRV01 bereik ik via DC01.

* Testdata via een script (`Lab/New-LabTestData.ps1`): OU's, groepen, gebruikers en shares. Er zitten twee bewuste fouten in om de waarschuwingen te testen: een uitgeschakeld account dat nog in een groep zit, en een share met Everyone: Full.

**Module**

* Modulestructuur met manifest, mappen `Public` en `Private`, en een `.psm1` die alle functies automatisch inlaadt.

* Prefix `IDoc` in alle functienamen.

| Functie | Wat ze doet | Status |
| --- | --- | --- |
| `Find-IDocServer` | Zoekt alle servers in AD | Klaar, getest op het lab |
| `Get-IDocSystemInfo` | OS, versie, CPU, geheugen, domein | Klaar, getest op het lab |
| `Get-IDocDiskInfo` | Schijven, grootte en vrije ruimte | Klaar, getest op het lab |
| `Get-IDocNetworkInfo` | IP, gateway, DNS, DHCP | Klaar, getest op het lab |
| `Get-IDocRoleInfo` | Geïnstalleerde rollen en onderdelen | Klaar, getest op het lab |
| `Get-IDocShareInfo` | Shares en hun rechten, met het recht van Everyone | Klaar, getest op het lab |
| `Get-IDocPrinterInfo` | Printers | Geschreven, wordt nu getest |
| `Get-IDocADUserInfo` | Gebruikers, hun OU en groepen | Geschreven, wordt nu getest |
| `Get-IDocADGroupInfo` | Groepen, leden en uitgeschakelde leden | Geschreven, wordt nu getest |

Twee interne hulpfuncties in `Private` (`New-IDocCimParameter` en `Assert-IDocADModule`) zorgen ervoor dat dezelfde code niet in elke functie herhaald wordt.

**Kwaliteit**

* Elke functie heeft comment-based help, `[CmdletBinding()]`, parametervalidatie en `try/catch`. Een offline server geeft een object met de status "Onbereikbaar" in plaats van een crash.

* 44 Pester-tests, allemaal groen, met mocks (en stubs voor de AD-commando's), zodat de tests ook zonder lab draaien.

* PSScriptAnalyzer vindt niets.

* Getest in PowerShell 7 en 5.1.

## Wat ik onderweg geleerd heb

* **Het lab vond fouten die de mocks niet vonden.** `Get-SmbShare -Special $false` geeft een fout op een server zonder gewone shares, en NETLOGON en SYSVOL hebben standaard Everyone: Read. Voor beide kwam er een oplossing en een nieuwe test.

* **Azure for Students** staat maar vijf regio's toe, en B2s was niet overal beschikbaar. Auto-shutdown werkt niet in Poland Central, dus ik stop de VM's zelf.

* **PowerShell 5.1** leest UTF-8 zonder BOM verkeerd. Bestanden met letters als é moeten opgeslagen worden als UTF-8 met BOM.

* **Mijn tool vond een echt risico op mijn eigen pc**: een share `Users` met Everyone: Full, die ik daarna verwijderd heb.

## Wat nog moet

**MVP**

* Configbestand (`.psd1`) met drempelwaarden en instellingen

* Hoofdcommando `Invoke-IDocDocumentation` dat alles samenbrengt, met parallel scannen, `-Credential`, `Write-Progress` en logging

* HTML-rapport met `ConvertTo-Html` en CSS

* Waarschuwingen (schijf < 10 % vrij, Everyone met Change of Full, uitgeschakelde accounts in groepen)

* Change tracking met JSON-snapshots en `Compare-Object`

**Documentatie**

* Design-tests per onderdeel uitvoeren en documenteren in de README

* SWOT volledig uitwerken, README met installatie en snelstartgids, bronnenlijst

**Planning**

| Periode | Wat |
| --- | --- |
| 16 – 20 dec | Printers en AD testen, configbestand, design-tests |
| 21 – 27 dec | Hoofdcommando, parallel scannen, HTML-rapport, logging |
| 28 dec – 3 jan | Waarschuwingen en change tracking → MVP klaar |
| 4 – 8 jan | README, documentatie, demo voorbereiden |

## Vragen voor het coachingmoment

1. Is de manier waarop ik de design-tests wil documenteren voldoende (per onderdeel een vergelijking op vaste criteria: werkt op 5.1, installatie nodig, snelheid, foutafhandeling)?
2. Is het goed dat change tracking in het MVP enkel lijsten vergelijkt (servers, rollen, shares, groepsleden)?