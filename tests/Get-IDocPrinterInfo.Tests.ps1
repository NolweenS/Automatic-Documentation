# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
}

Describe 'Get-IDocPrinterInfo' {

    Context 'De computer is bereikbaar en heeft printers' {

        BeforeAll {
            # Drie nepprinters: een gedeelde (status 3), een offline (status 7)
            # en een met een statuscode die niet in de tabel staat (99).
            Mock -ModuleName InfraDoc Get-CimInstance -MockWith {
                [PSCustomObject]@{ Name = 'HP-Boekhouding'; DriverName = 'Generic / Text Only'; PortName = 'IP_172.16.1.50'; Shared = $true;  ShareName = 'HP-Boekhouding'; PrinterStatus = 3 }
                [PSCustomObject]@{ Name = 'Oude-Printer';   DriverName = 'Generic / Text Only'; PortName = 'IP_172.16.1.51'; Shared = $false; ShareName = $null;            PrinterStatus = 7 }
                [PSCustomObject]@{ Name = 'Vreemde-Printer'; DriverName = 'Onbekend';           PortName = 'LPT1:';          Shared = $false; ShareName = $null;            PrinterStatus = 99 }
            }

            $result = Get-IDocPrinterInfo -ComputerName 'SRV01'
        }

        It 'geeft een object per printer' {
            $result.Count | Should -Be 3
        }

        It 'vertaalt statuscode 3 naar Inactief' {
            ($result | Where-Object Printer -eq 'HP-Boekhouding').PrinterStatus | Should -Be 'Inactief'
        }

        It 'vertaalt statuscode 7 naar Offline' {
            ($result | Where-Object Printer -eq 'Oude-Printer').PrinterStatus | Should -Be 'Offline'
        }

        It 'geeft Onbekend voor een code die niet in de tabel staat' {
            ($result | Where-Object Printer -eq 'Vreemde-Printer').PrinterStatus | Should -Be 'Onbekend'
        }

        It 'neemt over of de printer gedeeld is' {
            ($result | Where-Object Printer -eq 'HP-Boekhouding').Shared | Should -BeTrue
        }
    }

    Context 'De computer is niet bereikbaar' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-CimInstance -MockWith { throw 'WinRM cannot complete the operation' }

            $result = Get-IDocPrinterInfo -ComputerName 'OFFLINE01' -WarningAction SilentlyContinue
        }

        It 'crasht niet en geeft de status Onbereikbaar' {
            $result.Status | Should -Be 'Onbereikbaar'
        }
    }
}
