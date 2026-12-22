# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force

    # Een nep-documentatie, zoals bij de tests van de waarschuwingen.
    # Geen mocks nodig: het rapport werkt enkel met deze gegevens.
    $script:doc = [PSCustomObject]@{
        GeneratedAt = [datetime]'2026-12-22 15:30'
        Config      = [PSCustomObject]@{
            OutputPath   = 'TestDrive:\Rapporten'
            HideFeatures = @('Windows PowerShell', 'BitLocker*')
            HidePrinters = @('Microsoft Print to PDF')
        }
        Servers     = @(
            [PSCustomObject]@{ Name = 'FS01';      Status = 'OK';           Error = $null }
            [PSCustomObject]@{ Name = 'OFFLINE01'; Status = 'Onbereikbaar'; Error = 'WinRM cannot complete the operation' }
        )
        SystemInfo  = @([PSCustomObject]@{ ComputerName = 'FS01'; OS = 'Windows Server 2025 Datacenter'; CPU = 'Intel Xeon'; MemoryGB = 4; LastBoot = [datetime]'2026-12-22 08:00' })
        Disks       = @([PSCustomObject]@{ ComputerName = 'FS01'; Drive = 'F:'; Label = 'Data'; SizeGB = 32; FreeGB = 1.6; FreePercent = 5 })
        Network     = @()
        Roles       = @(
            [PSCustomObject]@{ ComputerName = 'FS01'; Name = 'File and Storage Services'; IsTopLevel = $true }
            [PSCustomObject]@{ ComputerName = 'FS01'; Name = 'Windows PowerShell';        IsTopLevel = $true }
            [PSCustomObject]@{ ComputerName = 'FS01'; Name = 'BitLocker Drive Encryption'; IsTopLevel = $true }
            [PSCustomObject]@{ ComputerName = 'FS01'; Name = 'File Server';               IsTopLevel = $false }
        )
        Shares      = @(
            [PSCustomObject]@{ ComputerName = 'FS01'; Share = 'Publiek'; ShareType = 'FileSystemDirectory'; Path = 'F:\Shares\Publiek'; Access = '<script>alert(1)</script>' }
        )
        Printers    = @(
            [PSCustomObject]@{ ComputerName = 'FS01'; Printer = 'Microsoft Print to PDF'; Driver = 'x'; Port = 'PORTPROMPT:'; Shared = $false; PrinterStatus = 'Inactief' }
            # Een printer die RDP doorgeeft vanaf de pc van de beheerder (poort TS...).
            [PSCustomObject]@{ ComputerName = 'FS01'; Printer = 'Canon (redirected 2)'; Driver = 'x'; Port = 'TS002'; Shared = $false; PrinterStatus = 'Inactief' }
            [PSCustomObject]@{ ComputerName = 'FS01'; Printer = 'HP-Boekhouding'; Driver = 'x'; Port = 'IP_172.16.1.50'; Shared = $true; PrinterStatus = 'Inactief' }
        )
        ADUsers     = @([PSCustomObject]@{ Name = 'jan.willems'; OU = 'lab.local/HR'; Enabled = $false; LastLogonDate = $null; Groups = 'GRP_HR' })
        ADGroups    = @(
            [PSCustomObject]@{ Name = 'GRP_HR'; OU = 'lab.local/HR'; GroupScope = 'Global'; MemberCount = 1; Members = 'jan.willems'; DisabledMembers = 'jan.willems' }
            [PSCustomObject]@{ Name = 'LegeGroep'; OU = 'lab.local/IT'; GroupScope = 'Global'; MemberCount = 0; Members = ''; DisabledMembers = '' }
        )
        Warnings    = @(
            [PSCustomObject]@{ Severity = 'Hoog'; Category = 'Shares'; ComputerName = 'FS01'; Subject = 'Publiek'; Message = 'Everyone heeft Full op Publiek.'; Advice = 'Verwijder Everyone.' }
            [PSCustomObject]@{ Severity = 'Middel'; Category = 'Active Directory'; ComputerName = '-'; Subject = 'jan.willems'; Message = 'jan.willems zit nog in GRP_HR.'; Advice = 'Haal het account uit de groep.' }
        )
    }
}

Describe 'Export-IDocReport' {

    Context 'Een rapport maken' {

        BeforeAll {
            $file = Export-IDocReport -Documentation $script:doc
            $html = Get-Content -Path $file.FullName -Raw
        }

        It 'maakt een HTML-bestand in de map uit het configbestand' {
            $file.FullName | Should -Exist
            $file.Name | Should -Be 'InfraDoc_20261222_1530.html'
        }

        It 'toont de waarschuwingen, gekleurd volgens hun ernst' {
            $html | Should -Match '<tr class="hoog"><td>Hoog</td>'
            $html | Should -Match '<tr class="middel"><td>Middel</td>'
        }

        It 'heeft een sectie per server, met een link in de inhoudstafel' {
            $html | Should -Match 'id="server-FS01"'
            $html | Should -Match 'href="#server-FS01"'
        }

        It 'toont de laatste herstart in hetzelfde datumformaat als bovenaan' {
            # LastBoot in de nep-documentatie: 22 december 2026, 08:00.
            $html | Should -Match '<td>22/12/2026 08:00</td>'
        }

        It 'toont een onbereikbare server met zijn status' {
            $html | Should -Match 'Niet gedocumenteerd: Onbereikbaar'
        }

        It 'verbergt de onderdelen uit HideFeatures' {
            $html | Should -Not -Match 'Windows PowerShell'
            $html | Should -Match 'File and Storage Services'
        }

        It 'toont enkel de hoofdrollen, niet de onderdelen eronder' {
            $html | Should -Not -Match '<td>File Server</td>'
        }

        It 'verbergt de printers uit HidePrinters' {
            $html | Should -Not -Match 'Microsoft Print to PDF'
        }

        It 'aanvaardt jokertekens in HideFeatures' {
            # 'BitLocker*' in de instellingen verbergt 'BitLocker Drive Encryption'.
            $html | Should -Not -Match 'BitLocker'
        }

        It 'verbergt printers die RDP doorgeeft (poort TS...)' {
            $html | Should -Not -Match 'redirected'
        }

        It 'toont gewone printers wel' {
            $html | Should -Match 'HP-Boekhouding'
        }

        It 'zet de echte kolomnaam boven een tabel met een kolom, geen *' {
            # De tabel Rollen heeft maar een kolom: Name.
            $html | Should -Not -Match '<th>\*</th>'
            $html | Should -Match '<th>Name</th>'
        }

        It 'toont enkel groepen met leden' {
            $html | Should -Match 'GRP_HR'
            $html | Should -Not -Match 'LegeGroep'
        }

        It 'codeert gevaarlijke tekst, zodat ze niet uitgevoerd wordt' {
            $html | Should -Not -Match '<script>alert'
            $html | Should -Match '&lt;script&gt;'
        }

        It 'toont een melding voor een leeg onderdeel' {
            $html | Should -Match 'Geen gegevens'
        }
    }

    Context 'Met -WhatIf' {

        It 'maakt geen bestand' {
            $path = Join-Path $TestDrive 'WhatIf'
            Export-IDocReport -Documentation $script:doc -Path $path -WhatIf
            $path | Should -Not -Exist
        }
    }

    Context 'Zonder map' {

        It 'stopt met een duidelijke melding' {
            $doc = [PSCustomObject]@{ Config = [PSCustomObject]@{ OutputPath = '' } }
            { Export-IDocReport -Documentation $doc } | Should -Throw -ExpectedMessage '*Geen map*'
        }
    }
}
