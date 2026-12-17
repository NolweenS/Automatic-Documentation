# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
}

Describe 'Write-IDocLog' {

    # Write-IDocLog is een interne functie (Private): daarom InModuleScope,
    # zoals bij Get-IDocConfig. De logbestanden komen in $TestDrive, een
    # tijdelijke map van Pester die na de test verdwijnt.

    Context 'Schrijven naar een map die nog niet bestaat' {

        BeforeAll {
            # Een submap die nog niet bestaat: de functie moet ze zelf aanmaken.
            $logPath = Join-Path $TestDrive 'Logs'

            InModuleScope InfraDoc -Parameters @{ LogPath = $logPath } {
                param($LogPath)
                Write-IDocLog -Message 'Documentatie gestart' -LogPath $LogPath
                Write-IDocLog -Message 'Server onbereikbaar' -Level WARNING -LogPath $LogPath
            }

            # Het logbestand van vandaag, met de datum in de naam.
            $logFile = Join-Path $logPath ('InfraDoc_{0:yyyyMMdd}.log' -f (Get-Date))
            $lines = @(Get-Content -Path $logFile)
        }

        It 'maakt de map aan' {
            Test-Path -Path $logPath -PathType Container | Should -BeTrue
        }

        It 'maakt een logbestand met de datum van vandaag in de naam' {
            Test-Path -Path $logFile -PathType Leaf | Should -BeTrue
        }

        It 'voegt regels toe in plaats van het bestand te overschrijven' {
            $lines.Count | Should -Be 2
        }

        It 'schrijft de tijd, het niveau en de melding' {
            # Een reguliere expressie: \d{4} = vier cijfers, \[ en \] = de haakjes zelf.
            # Zo controleer ik de vorm, zonder de exacte tijd te moeten kennen.
            $lines[0] | Should -Match '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} \[INFO\] Documentatie gestart$'
        }

        It 'neemt het opgegeven niveau over' {
            $lines[1] | Should -Match '\[WARNING\] Server onbereikbaar$'
        }
    }

    Context 'Foute invoer' {

        It 'weigert een onbekend niveau' {
            {
                InModuleScope InfraDoc -Parameters @{ LogPath = $TestDrive } {
                    param($LogPath)
                    Write-IDocLog -Message 'Test' -Level 'DEBUG' -LogPath $LogPath
                }
            } | Should -Throw
        }
    }

    Context 'Het logbestand kan niet geschreven worden' {

        BeforeAll {
            # Add-Content laten mislukken, zoals bij een map zonder schrijfrechten.
            Mock -ModuleName InfraDoc Add-Content -MockWith { throw 'Access to the path is denied' }
            Mock -ModuleName InfraDoc Write-Warning -MockWith { }
        }

        It 'stopt niet' {
            {
                InModuleScope InfraDoc -Parameters @{ LogPath = $TestDrive } {
                    param($LogPath)
                    Write-IDocLog -Message 'Test' -LogPath $LogPath
                }
            } | Should -Not -Throw
        }

        It 'geeft een waarschuwing' {
            Should -Invoke -ModuleName InfraDoc Write-Warning -Scope Context -ParameterFilter { $Message -match 'logbestand' }
        }
    }
}
