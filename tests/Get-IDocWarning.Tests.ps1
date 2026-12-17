# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
# New-TestDocumentation maakt enkel testgegevens in het geheugen: geen -WhatIf nodig.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force

    # Een nep-documentatie, met dezelfde eigenschappen als het resultaat van
    # Invoke-IDocDocumentation, en met bekende problemen erin.
    # Geen mocks nodig: de regels werken enkel met deze gegevens.
    function New-TestDocumentation {
        param($DiskLimit = 10)

        [PSCustomObject]@{
            Config   = [PSCustomObject]@{
                DiskFreePercentWarning = $DiskLimit
                IgnoreAccounts         = @('Guest', 'krbtgt')
            }
            Servers  = @(
                [PSCustomObject]@{ Name = 'FS01';      Status = 'OK';                         Error = $null }
                [PSCustomObject]@{ Name = 'OFFLINE01'; Status = 'Onbereikbaar';               Error = 'WinRM cannot complete the operation' }
                [PSCustomObject]@{ Name = 'OUD-SRV';   Status = 'Mogelijk verouderd account'; Error = 'WinRM cannot complete the operation' }
            )
            Disks    = @(
                [PSCustomObject]@{ ComputerName = 'FS01'; Drive = 'C:'; SizeGB = 126.9; FreeGB = 110;  FreePercent = 86.7 }
                [PSCustomObject]@{ ComputerName = 'FS01'; Drive = 'F:'; SizeGB = 32;    FreeGB = 1.6;  FreePercent = 5 }
                [PSCustomObject]@{ ComputerName = 'OFFLINE01'; Drive = $null; SizeGB = $null; FreeGB = $null; FreePercent = $null }
            )
            Shares   = @(
                [PSCustomObject]@{ ComputerName = 'FS01'; Share = 'HR';      Path = 'F:\Shares\HR';      EveryoneRight = '' }
                [PSCustomObject]@{ ComputerName = 'FS01'; Share = 'Publiek'; Path = 'F:\Shares\Publiek'; EveryoneRight = 'Full' }
                [PSCustomObject]@{ ComputerName = 'DC01'; Share = 'SYSVOL';  Path = 'C:\Windows\SYSVOL'; EveryoneRight = 'Read' }
                # Een gedeelde printer: Everyone: Full is daar normaal (vastgesteld op SRV01).
                [PSCustomObject]@{ ComputerName = 'SRV01'; Share = 'HP-Boekhouding'; Path = 'HP-Boekhouding,LocalsplOnly'; EveryoneRight = 'Full'; ShareType = 'PrintQueue' }
            )
            ADGroups = @(
                [PSCustomObject]@{ Name = 'GRP_HR'; DisabledMembers = 'jan.willems' }
                [PSCustomObject]@{ Name = 'Guests'; DisabledMembers = 'Guest' }
                [PSCustomObject]@{ Name = 'Denied RODC Password Replication Group'; DisabledMembers = 'krbtgt' }
                [PSCustomObject]@{ Name = 'GRP_IT'; DisabledMembers = '' }
            )
        }
    }
}

Describe 'Get-IDocWarning' {

    Context 'Een documentatie met bekende problemen' {

        BeforeAll {
            $warnings = Get-IDocWarning -Documentation (New-TestDocumentation)
        }

        It 'vindt precies de vijf verwachte problemen' {
            $warnings.Count | Should -Be 5
        }

        It 'waarschuwt voor een schijf met te weinig vrije ruimte' {
            ($warnings | Where-Object Subject -eq 'F:').Severity | Should -Be 'Hoog'
        }

        It 'waarschuwt niet voor een schijf met genoeg ruimte' {
            $warnings.Subject | Should -Not -Contain 'C:'
        }

        It 'waarschuwt voor een share waar Everyone alles mag' {
            $warnings.Subject | Should -Contain 'Publiek'
        }

        It 'waarschuwt niet voor Everyone: Read op SYSVOL' {
            $warnings.Subject | Should -Not -Contain 'SYSVOL'
        }

        It 'waarschuwt niet voor een printershare' {
            $warnings.Subject | Should -Not -Contain 'HP-Boekhouding'
        }

        It 'waarschuwt voor een uitgeschakeld account in een groep' {
            ($warnings | Where-Object Subject -eq 'jan.willems').Message | Should -Match 'GRP_HR'
        }

        It 'slaat de ingebouwde accounts Guest en krbtgt over' {
            $warnings.Subject | Should -Not -Contain 'Guest'
            $warnings.Subject | Should -Not -Contain 'krbtgt'
        }

        It 'geeft een onbereikbare server ernst Middel' {
            ($warnings | Where-Object Subject -eq 'OFFLINE01').Severity | Should -Be 'Middel'
        }

        It 'geeft een mogelijk verouderd account ernst Laag' {
            ($warnings | Where-Object Subject -eq 'OUD-SRV').Severity | Should -Be 'Laag'
        }

        It 'sorteert de ernstigste waarschuwingen eerst' {
            $warnings[0].Severity | Should -Be 'Hoog'
            $warnings[-1].Severity | Should -Be 'Laag'
        }

        It 'geeft elke waarschuwing dezelfde eigenschappen' {
            foreach ($warning in $warnings) {
                # -join maakt van de lijst met namen een tekst, zodat ik ze in een keer kan vergelijken.
                ($warning.PSObject.Properties.Name -join ',') | Should -Be 'Severity,Category,ComputerName,Subject,Message,Advice'
            }
        }
    }

    Context 'Een andere drempelwaarde in het configbestand' {

        It 'gebruikt de drempel uit de instellingen' {
            # Met een drempel van 90 % geeft ook C: (86,7 % vrij) een waarschuwing.
            $warnings = Get-IDocWarning -Documentation (New-TestDocumentation -DiskLimit 90)
            $warnings.Subject | Should -Contain 'C:'
        }
    }

    Context 'Zonder instellingen' {

        It 'stopt met een duidelijke melding' {
            $doc = [PSCustomObject]@{ Disks = @() }
            { Get-IDocWarning -Documentation $doc } | Should -Throw -ExpectedMessage '*Geen instellingen*'
        }
    }
}
