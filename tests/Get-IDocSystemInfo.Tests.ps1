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

    Context 'Foute invoer' {

        It 'weigert een lege computernaam' {
            { Get-IDocSystemInfo -ComputerName '' } | Should -Throw
        }
    }
}
