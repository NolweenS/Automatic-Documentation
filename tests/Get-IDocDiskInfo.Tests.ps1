# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en 'FS01' en 'OFFLINE01' zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
    . "$PSScriptRoot\TestHelper.ps1"
}

Describe 'Get-IDocDiskInfo' {

    Context 'De computer is bereikbaar en heeft twee schijven' {

        BeforeAll {
            # Twee nepschijven: C: met 100 GB waarvan 25 GB vrij,
            # en F: met 32 GB waarvan 1,6 GB vrij (5 %).
            Mock -ModuleName InfraDoc Get-CimInstance -MockWith {
                [PSCustomObject]@{ DeviceID = 'C:'; VolumeName = 'Windows'; Size = 100GB; FreeSpace = 25GB }
                [PSCustomObject]@{ DeviceID = 'F:'; VolumeName = 'Data';    Size = 32GB;  FreeSpace = 1.6GB }
            }

            $result = Get-IDocDiskInfo -ComputerName 'FS01'
        }

        It 'geeft een object per schijf' {
            $result.Count | Should -Be 2
        }

        It 'rekent de grootte om naar GB' {
            ($result | Where-Object Drive -eq 'C:').SizeGB | Should -Be 100
        }

        It 'berekent het percentage vrije ruimte' {
            ($result | Where-Object Drive -eq 'C:').FreePercent | Should -Be 25
            ($result | Where-Object Drive -eq 'F:').FreePercent | Should -Be 5
        }

        It 'vraagt enkel vaste lokale schijven op' {
            # Controleert dat de functie de juiste filter meegeeft aan Get-CimInstance.
            # -Scope Context: de functie werd aangeroepen in BeforeAll, niet in
            # dit It-blok. Zonder -Scope telt Pester enkel oproepen binnen dit It-blok.
            Should -Invoke -ModuleName InfraDoc Get-CimInstance -Scope Context -ParameterFilter { $Filter -eq 'DriveType=3' }
        }
    }

    Context 'Een schijf zonder grootte' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-CimInstance -MockWith {
                [PSCustomObject]@{ DeviceID = 'X:'; VolumeName = ''; Size = 0; FreeSpace = 0 }
            }

            $result = Get-IDocDiskInfo -ComputerName 'FS01'
        }

        It 'deelt niet door nul en geeft 0 %' {
            $result.FreePercent | Should -Be 0
        }
    }

    Context 'De computer is niet bereikbaar' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-CimInstance -MockWith { throw 'WinRM cannot complete the operation' }

            $result = Get-IDocDiskInfo -ComputerName 'OFFLINE01' -WarningAction SilentlyContinue
        }

        It 'crasht niet en geeft de status Onbereikbaar' {
            $result.Status | Should -Be 'Onbereikbaar'
        }

        It 'bewaart de foutmelding' {
            $result.Error | Should -Match 'WinRM'
        }
    }

    Context 'Met -CimSession: twee servers, waarvan een een fout geeft' {

        BeforeAll {
            # Sessie-objecten zonder verbinding; zie Get-IDocSystemInfo.Tests.ps1.
            $sessions = @(New-CimSession -ComputerName 'FS01', 'SRV01' -SkipTestConnection)

            Mock -ModuleName InfraDoc Get-CimInstance -MockWith {
                [PSCustomObject]@{ PSComputerName = 'FS01'; DeviceID = 'C:'; VolumeName = 'Windows'; Size = 100GB; FreeSpace = 25GB }
                [PSCustomObject]@{ PSComputerName = 'FS01'; DeviceID = 'F:'; VolumeName = 'Data';    Size = 32GB;  FreeSpace = 1.6GB }
                Get-TestCimError -ComputerName 'SRV01' -Message 'WinRM cannot complete the operation'
            }

            $result = Get-IDocDiskInfo -CimSession $sessions -WarningAction SilentlyContinue
        }

        AfterAll {
            $sessions | Remove-CimSession
        }

        It 'documenteert de schijven van de server die antwoordt' {
            @($result | Where-Object ComputerName -eq 'FS01').Count | Should -Be 2
            ($result | Where-Object Drive -eq 'F:').FreePercent | Should -Be 5
        }

        It 'geeft de andere server de status Onbereikbaar, met de melding' {
            $srv01 = $result | Where-Object ComputerName -eq 'SRV01'
            $srv01.Status | Should -Be 'Onbereikbaar'
            $srv01.Error | Should -Match 'WinRM'
        }

        It 'vraagt de schijven een keer op, voor beide servers samen' {
            Should -Invoke -ModuleName InfraDoc Get-CimInstance -Scope Context -Times 1 -Exactly -ParameterFilter { $CimSession.Count -eq 2 }
        }
    }
}
