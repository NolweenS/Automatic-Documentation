# Stand van zaken – InfraDoc (automatische documentatie van het netwerk)

**Student:** Nolween Sine

**Vak:** System Automation & Scripting

**Datum:** 16 december 2026

**GitHub-repo:** https://github.com/NolweenS/Automatic-Documentation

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