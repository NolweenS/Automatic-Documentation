# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
    . "$PSScriptRoot\TestHelper.ps1"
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

    Context 'Met -CimSession: twee servers, waarvan een een fout geeft' {

        BeforeAll {
            # Sessie-objecten zonder verbinding; zie Get-IDocSystemInfo.Tests.ps1.
            $sessions = @(New-CimSession -ComputerName 'SRV01', 'FS01' -SkipTestConnection)

            Mock -ModuleName InfraDoc Get-CimInstance -MockWith {
                [PSCustomObject]@{ PSComputerName = 'SRV01'; Name = 'HP-Boekhouding'; DriverName = 'Generic / Text Only'; PortName = 'IP_172.16.1.50'; Shared = $true; ShareName = 'HP-Boekhouding'; PrinterStatus = 3 }
                Get-TestCimError -ComputerName 'FS01' -Message 'WinRM cannot complete the operation'
            }

            $result = Get-IDocPrinterInfo -CimSession $sessions -WarningAction SilentlyContinue
        }

        AfterAll {
            $sessions | Remove-CimSession
        }

        It 'documenteert de printers van de server die antwoordt' {
            $printer = $result | Where-Object ComputerName -eq 'SRV01'
            $printer.Printer | Should -Be 'HP-Boekhouding'
            $printer.PrinterStatus | Should -Be 'Inactief'
        }

        It 'geeft de andere server de status Onbereikbaar, met de melding' {
            $fs01 = $result | Where-Object ComputerName -eq 'FS01'
            $fs01.Status | Should -Be 'Onbereikbaar'
            $fs01.Error | Should -Match 'WinRM'
        }

        It 'vraagt de printers een keer op, voor beide servers samen' {
            Should -Invoke -ModuleName InfraDoc Get-CimInstance -Scope Context -Times 1 -Exactly -ParameterFilter { $CimSession.Count -eq 2 }
        }
    }
}
