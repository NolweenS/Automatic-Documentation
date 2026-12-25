# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
# De stub van Get-ADComputer heeft parameters die hij zelf niet gebruikt:
# hij bestaat enkel om door de mocks vervangen te worden.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '')]
param()

BeforeAll {
    # Op een pc zonder ActiveDirectory-module bestaat Get-ADComputer niet,
    # en Pester kan geen commando mocken dat niet bestaat.
    # Daarom maak ik in dat geval een lege "stub" aan: een nepfunctie met
    # dezelfde parameters, die de mocks hieronder dan vervangen.
    if (-not (Get-Command -Name Get-ADComputer -ErrorAction SilentlyContinue)) {
        function global:Get-ADComputer {
            [CmdletBinding()]
            param($Filter, $Properties, $SearchBase, [System.Management.Automation.PSCredential]$Credential)
        }
        $script:stubCreated = $true
    }

    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
}

AfterAll {
    # De stub weer opruimen, zodat hij geen andere tests beinvloedt.
    if ($script:stubCreated) {
        Remove-Item -Path Function:\Get-ADComputer
    }
}

Describe 'Find-IDocServer' {

    Context 'Active Directory geeft twee servers terug' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-ADComputer -MockWith {
                [PSCustomObject]@{
                    Name = 'FS01'; DNSHostName = 'FS01.lab.local'
                    OperatingSystem = 'Windows Server 2025 Datacenter'
                    IPv4Address = '172.16.1.4'; Enabled = $true
                    LastLogonDate = (Get-Date).AddDays(-2)
                }
                [PSCustomObject]@{
                    Name = 'OUD-SRV'; DNSHostName = 'OUD-SRV.lab.local'
                    OperatingSystem = 'Windows Server 2016 Standard'
                    IPv4Address = $null; Enabled = $true
                    LastLogonDate = (Get-Date).AddDays(-200)
                }
            }

            $result = Find-IDocServer
        }

        It 'geeft een object per server' {
            $result.Count | Should -Be 2
        }

        It 'heeft een eigenschap Name, zodat de uitvoer in de collectors past' {
            $result[0].Name | Should -Be 'FS01'
        }

        It 'berekent hoeveel dagen geleden de server zich aanmeldde' {
            ($result | Where-Object Name -eq 'OUD-SRV').DaysSinceLogon | Should -Be 200
        }

        It 'zoekt standaard enkel ingeschakelde servers' {
            Should -Invoke -ModuleName InfraDoc Get-ADComputer -Scope Context -ParameterFilter {
                $Filter -eq "OperatingSystem -like '*Server*' -and Enabled -eq 'True'"
            }
        }
    }

    Context 'Met -IncludeDisabled' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-ADComputer -MockWith { }
            Find-IDocServer -IncludeDisabled
        }

        It 'zoekt ook uitgeschakelde servers' {
            Should -Invoke -ModuleName InfraDoc Get-ADComputer -Scope Context -ParameterFilter {
                $Filter -eq "OperatingSystem -like '*Server*'"
            }
        }
    }

    Context 'Met en zonder -Credential' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-ADComputer -MockWith { }
            # Een account zonder echt wachtwoord: een lege SecureString volstaat.
            $testAccount = [System.Management.Automation.PSCredential]::new('LAB\testbeheerder', [System.Security.SecureString]::new())
        }

        It 'geeft het account door aan Get-ADComputer' {
            Find-IDocServer -Credential $testAccount
            Should -Invoke -ModuleName InfraDoc Get-ADComputer -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'LAB\testbeheerder' }
        }

        It 'geeft zonder -Credential niets door: dan geldt het eigen account' {
            Find-IDocServer
            Should -Invoke -ModuleName InfraDoc Get-ADComputer -Times 1 -Exactly -ParameterFilter { $null -eq $Credential }
        }
    }

    Context 'Een server die zich nooit aanmeldde' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-ADComputer -MockWith {
                [PSCustomObject]@{ Name = 'NIEUW01'; Enabled = $true; LastLogonDate = $null }
            }

            $result = Find-IDocServer
        }

        It 'geeft geen fout en laat DaysSinceLogon leeg' {
            $result.DaysSinceLogon | Should -BeNullOrEmpty
        }
    }

    Context 'Active Directory is niet bereikbaar' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-ADComputer -MockWith { throw 'Unable to contact the server' }
        }

        It 'stopt met een duidelijke melding en een voorbeeld' {
            { Find-IDocServer } | Should -Throw -ExpectedMessage '*Geef servers zelf op*'
        }
    }

    Context 'De ActiveDirectory-module ontbreekt' {

        BeforeAll {
            # Get-Command geeft niets terug: alsof de module er niet is.
            Mock -ModuleName InfraDoc Get-Command -MockWith { $null }
        }

        It 'stopt met een melding over RSAT' {
            { Find-IDocServer } | Should -Throw -ExpectedMessage '*RSAT*'
        }
    }
}
