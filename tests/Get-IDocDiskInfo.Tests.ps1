# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en 'FS01' en 'OFFLINE01' zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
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
}
