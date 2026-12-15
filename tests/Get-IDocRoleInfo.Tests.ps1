# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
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
}
