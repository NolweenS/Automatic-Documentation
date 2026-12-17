# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
}

Describe 'Get-IDocConfig' {

    # Get-IDocConfig is een interne functie (Private): ze is niet zichtbaar
    # buiten de module. InModuleScope voert de test uit BINNEN de module,
    # zodat de test de functie toch kan aanroepen.
    # $TestDrive is een tijdelijke map van Pester die na de test verdwijnt:
    # daar maak ik testbestanden aan.

    Context 'Een configbestand met een paar instellingen' {

        BeforeAll {
            $path = Join-Path $TestDrive 'config.psd1'
            Set-Content -Path $path -Value "@{ DiskFreePercentWarning = 20; ComputerName = 'FS01' }"

            $config = InModuleScope InfraDoc -Parameters @{ Path = $path } {
                param($Path)
                Get-IDocConfig -Path $Path
            }
        }

        It 'neemt een waarde uit het bestand over' {
            $config.DiskFreePercentWarning | Should -Be 20
        }

        It 'gebruikt de standaardwaarde voor wat niet in het bestand staat' {
            $config.StaleLogonDays | Should -Be 90
        }

        It 'maakt van een enkele waarde een lijst' {
            @($config.ComputerName).Count | Should -Be 1
            $config.ComputerName[0] | Should -Be 'FS01'
        }
    }

    Context 'Een onbekende instelling' {

        BeforeAll {
            $path = Join-Path $TestDrive 'typfout.psd1'
            # 'DiskFreePercent' in plaats van 'DiskFreePercentWarning': een typfout.
            Set-Content -Path $path -Value "@{ DiskFreePercent = 20 }"

            # Write-Warning mocken: zo verschijnt de waarschuwing niet op het
            # scherm, en kan ik controleren dat ze gegeven werd.
            Mock -ModuleName InfraDoc Write-Warning -MockWith { }

            InModuleScope InfraDoc -Parameters @{ Path = $path } {
                param($Path)
                Get-IDocConfig -Path $Path
            } | Out-Null
        }

        It 'geeft een waarschuwing met de naam van de instelling' {
            Should -Invoke -ModuleName InfraDoc Write-Warning -Scope Context -ParameterFilter { $Message -match 'DiskFreePercent' }
        }
    }

    Context 'Foute configbestanden' {

        It 'stopt als het opgegeven bestand niet bestaat' {
            {
                InModuleScope InfraDoc { Get-IDocConfig -Path 'C:\BestaatNiet\config.psd1' }
            } | Should -Throw -ExpectedMessage '*niet gevonden*'
        }

        It 'stopt als het bestand geen geldige .psd1 is' {
            $path = Join-Path $TestDrive 'kapot.psd1'
            Set-Content -Path $path -Value '@{ DiskFreePercentWarning = '

            {
                InModuleScope InfraDoc -Parameters @{ Path = $path } {
                    param($Path)
                    Get-IDocConfig -Path $Path
                }
            } | Should -Throw -ExpectedMessage '*ongeldig*'
        }

        It 'stopt bij een drempelwaarde buiten het toegelaten bereik' {
            $path = Join-Path $TestDrive 'te-hoog.psd1'
            Set-Content -Path $path -Value '@{ DiskFreePercentWarning = 150 }'

            {
                InModuleScope InfraDoc -Parameters @{ Path = $path } {
                    param($Path)
                    Get-IDocConfig -Path $Path
                }
            } | Should -Throw -ExpectedMessage '*tussen 1 en 99*'
        }
    }
}
