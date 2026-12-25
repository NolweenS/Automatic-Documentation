# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken. Daarom denkt het dat $result nooit gebruikt wordt.
# Deze regel schakelt die ene (foute) waarschuwing uit voor dit bestand.
# Het attribuut moet boven een param()-blok staan, ook al is het leeg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
# Ook de waarschuwing over vaste computernamen schakel ik hier uit:
# 'FS01' en 'OFFLINE01' zijn bewust gekozen testdata, geen echte gegevens.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    # De module inladen vanuit de map naast tests\.
    # -Force laadt ze opnieuw, zodat ik altijd de nieuwste code test.
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
    . "$PSScriptRoot\TestHelper.ps1"
}

Describe 'Get-IDocSystemInfo' {

    Context 'De computer is bereikbaar' {

        BeforeAll {
            # Mocks: in plaats van echte CIM-gegevens krijgt de functie nepdata.
            # -ModuleName InfraDoc: de mock moet gelden binnen de module,
            # want daar roept de functie Get-CimInstance aan.
            # -ParameterFilter: deze mock geldt enkel voor die ene klasse.
            Mock -ModuleName InfraDoc Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_OperatingSystem' } -MockWith {
                [PSCustomObject]@{
                    Caption        = 'Microsoft Windows Server 2025 Datacenter'
                    Version        = '10.0.26100'
                    LastBootUpTime = [datetime]'2026-12-15 08:00'
                }
            }
            Mock -ModuleName InfraDoc Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_ComputerSystem' } -MockWith {
                [PSCustomObject]@{
                    Domain              = 'lab.local'
                    TotalPhysicalMemory = 4GB
                }
            }
            Mock -ModuleName InfraDoc Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Processor' } -MockWith {
                [PSCustomObject]@{
                    Name          = 'Intel Xeon'
                    NumberOfCores = 2
                }
            }

            $result = Get-IDocSystemInfo -ComputerName 'FS01'
        }

        It 'geeft de status OK' {
            $result.Status | Should -Be 'OK'
        }

        It 'neemt de computernaam over' {
            $result.ComputerName | Should -Be 'FS01'
        }

        It 'rekent het geheugen om van bytes naar GB' {
            $result.MemoryGB | Should -Be 4
        }

        It 'neemt het besturingssysteem over' {
            $result.OS | Should -Be 'Microsoft Windows Server 2025 Datacenter'
        }
    }

    Context 'De computer is niet bereikbaar' {

        BeforeAll {
            # Deze mock gooit een fout, zoals een server die offline is.
            Mock -ModuleName InfraDoc Get-CimInstance -MockWith {
                throw 'WinRM cannot complete the operation'
            }

            # -WarningAction SilentlyContinue: de waarschuwing niet tonen tijdens de test.
            $result = Get-IDocSystemInfo -ComputerName 'OFFLINE01' -WarningAction SilentlyContinue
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
            # Echte sessie-objecten, maar zonder verbinding (-SkipTestConnection):
            # Get-CimInstance is een mock, dus er gaat niets over het netwerk.
            $sessions = @(New-CimSession -ComputerName 'FS01', 'SRV01' -SkipTestConnection)

            # Een aanroep voor beide sessies: FS01 antwoordt, SRV01 geeft een fout.
            # PSComputerName zegt van welke server een resultaat komt.
            Mock -ModuleName InfraDoc Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_OperatingSystem' } -MockWith {
                [PSCustomObject]@{ PSComputerName = 'FS01'; Caption = 'Microsoft Windows Server 2025 Datacenter'; Version = '10.0.26100'; LastBootUpTime = [datetime]'2026-12-15 08:00' }
                Get-TestCimError -ComputerName 'SRV01' -Message 'Access is denied'
            }
            Mock -ModuleName InfraDoc Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_ComputerSystem' } -MockWith {
                [PSCustomObject]@{ PSComputerName = 'FS01'; Domain = 'lab.local'; TotalPhysicalMemory = 4GB }
                Get-TestCimError -ComputerName 'SRV01' -Message 'Access is denied'
            }
            Mock -ModuleName InfraDoc Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Processor' } -MockWith {
                [PSCustomObject]@{ PSComputerName = 'FS01'; Name = 'Intel Xeon'; NumberOfCores = 2 }
                Get-TestCimError -ComputerName 'SRV01' -Message 'Access is denied'
            }

            $result = Get-IDocSystemInfo -CimSession $sessions -WarningAction SilentlyContinue
        }

        AfterAll {
            $sessions | Remove-CimSession
        }

        It 'documenteert de server die antwoordt' {
            $fs01 = $result | Where-Object ComputerName -eq 'FS01'
            $fs01.Status | Should -Be 'OK'
            $fs01.MemoryGB | Should -Be 4
        }

        It 'geeft de andere server de status Onbereikbaar, met de melding' {
            $srv01 = $result | Where-Object ComputerName -eq 'SRV01'
            $srv01.Status | Should -Be 'Onbereikbaar'
            $srv01.Error | Should -Be 'Access is denied'
        }

        It 'vraagt elke klasse een keer op, voor beide servers samen' {
            Should -Invoke -ModuleName InfraDoc Get-CimInstance -Scope Context -Times 3 -Exactly
            Should -Invoke -ModuleName InfraDoc Get-CimInstance -Scope Context -Times 3 -Exactly -ParameterFilter { $CimSession.Count -eq 2 }
        }
    }

    Context 'Foute invoer' {

        It 'weigert een lege computernaam' {
            { Get-IDocSystemInfo -ComputerName '' } | Should -Throw
        }
    }
}
