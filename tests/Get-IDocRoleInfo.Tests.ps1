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

Describe 'Get-IDocRoleInfo' {

    Context 'Een server met rollen' {

        BeforeAll {
            # Een hoofdrol (ParentID 0) en een onderdeel daarvan.
            Mock -ModuleName InfraDoc Get-CimInstance -MockWith {
                [PSCustomObject]@{ ID = 6;   Name = 'File and Storage Services'; ParentID = 0 }
                [PSCustomObject]@{ ID = 482; Name = 'File Server';               ParentID = 6 }
            }

            $result = Get-IDocRoleInfo -ComputerName 'FS01'
        }

        It 'geeft een object per rol of onderdeel' {
            $result.Count | Should -Be 2
        }

        It 'herkent een hoofdrol' {
            ($result | Where-Object Name -eq 'File and Storage Services').IsTopLevel | Should -BeTrue
        }

        It 'herkent een onderdeel' {
            ($result | Where-Object Name -eq 'File Server').IsTopLevel | Should -BeFalse
        }
    }

    Context 'Een computer die geen Windows Server is' {

        BeforeAll {
            # Op een gewone pc bestaat de klasse Win32_ServerFeature niet.
            Mock -ModuleName InfraDoc Get-CimInstance -MockWith { throw 'Invalid class' }

            $result = Get-IDocRoleInfo -ComputerName 'PC01'
        }

        It 'geeft de status Geen server' {
            $result.Status | Should -Be 'Geen server'
        }
    }

    Context 'De computer is niet bereikbaar' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-CimInstance -MockWith { throw 'WinRM cannot complete the operation' }

            $result = Get-IDocRoleInfo -ComputerName 'OFFLINE01' -WarningAction SilentlyContinue
        }

        It 'crasht niet en geeft de status Onbereikbaar' {
            $result.Status | Should -Be 'Onbereikbaar'
        }
    }

    Context 'Met -CimSession: een server, een onbereikbare server en een pc' {

        BeforeAll {
            # Sessie-objecten zonder verbinding; zie Get-IDocSystemInfo.Tests.ps1.
            $sessions = @(New-CimSession -ComputerName 'FS01', 'SRV01', 'PC01' -SkipTestConnection)

            Mock -ModuleName InfraDoc Get-CimInstance -MockWith {
                [PSCustomObject]@{ PSComputerName = 'FS01'; ID = 6; Name = 'File and Storage Services'; ParentID = 0 }
                Get-TestCimError -ComputerName 'SRV01' -Message 'WinRM cannot complete the operation'
                Get-TestCimError -ComputerName 'PC01' -Message 'Invalid class '
            }

            $result = Get-IDocRoleInfo -CimSession $sessions -WarningAction SilentlyContinue
        }

        AfterAll {
            $sessions | Remove-CimSession
        }

        It 'documenteert de rollen van de server die antwoordt' {
            ($result | Where-Object ComputerName -eq 'FS01').Name | Should -Be 'File and Storage Services'
        }

        It 'geeft de onbereikbare server de status Onbereikbaar' {
            ($result | Where-Object ComputerName -eq 'SRV01').Status | Should -Be 'Onbereikbaar'
        }

        It 'herkent per server een computer die geen Windows Server is' {
            ($result | Where-Object ComputerName -eq 'PC01').Status | Should -Be 'Geen server'
        }

        It 'vraagt de rollen een keer op, voor alle servers samen' {
            Should -Invoke -ModuleName InfraDoc Get-CimInstance -Scope Context -Times 1 -Exactly -ParameterFilter { $CimSession.Count -eq 3 }
        }
    }
}
