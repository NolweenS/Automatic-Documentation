# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
}

Describe 'Get-IDocNetworkInfo' {

    Context 'De computer is bereikbaar' {

        BeforeAll {
            # Een netwerkkaart met een IPv4- en een IPv6-adres en twee DNS-servers.
            Mock -ModuleName InfraDoc Get-CimInstance -MockWith {
                [PSCustomObject]@{
                    Description          = 'Microsoft Hyper-V Network Adapter'
                    IPAddress            = @('172.16.1.4', 'fe80::1234:5678')
                    IPSubnet             = @('255.255.255.0', '64')
                    DefaultIPGateway     = @('172.16.1.1')
                    DNSServerSearchOrder = @('172.16.0.4', '168.63.129.16')
                    DHCPEnabled          = $true
                    MACAddress           = '00-0D-3A-12-34-56'
                }
            }

            $result = Get-IDocNetworkInfo -ComputerName 'FS01'
        }

        It 'geeft de status OK' {
            $result.Status | Should -Be 'OK'
        }

        It 'houdt enkel het IPv4-adres over' {
            $result.IPv4 | Should -Be '172.16.1.4'
        }

        It 'zet de DNS-servers om naar één tekst' {
            $result.DNSServers | Should -Be '172.16.0.4, 168.63.129.16'
        }

        It 'vraagt enkel netwerkkaarten met een IP-adres op' {
            # -Scope Context: de functie werd in BeforeAll aangeroepen,
            # niet in dit It-blok.
            Should -Invoke -ModuleName InfraDoc Get-CimInstance -Scope Context -ParameterFilter { $Filter -eq 'IPEnabled=True' }
        }
    }

    Context 'De computer is niet bereikbaar' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-CimInstance -MockWith { throw 'WinRM cannot complete the operation' }

            $result = Get-IDocNetworkInfo -ComputerName 'OFFLINE01' -WarningAction SilentlyContinue
        }

        It 'crasht niet en geeft de status Onbereikbaar' {
            $result.Status | Should -Be 'Onbereikbaar'
        }

        It 'bewaart de foutmelding' {
            $result.Error | Should -Match 'WinRM'
        }
    }
}
