# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
}

Describe 'Get-IDocShareInfo' {

    Context 'De eigen computer met shares' {

        BeforeAll {
            # Een beheershare (Special) en drie gewone shares:
            # een met een groep, een met Everyone: Full, een met Everyone: Read.
            Mock -ModuleName InfraDoc Get-SmbShare -MockWith {
                [PSCustomObject]@{ Name = 'ADMIN$';  Path = 'C:\Windows';        Description = 'Remote Admin'; Special = $true }
                [PSCustomObject]@{ Name = 'HR';      Path = 'F:\Shares\HR';      Description = '';             Special = $false }
                [PSCustomObject]@{ Name = 'Publiek'; Path = 'F:\Shares\Publiek'; Description = '';             Special = $false }
                [PSCustomObject]@{ Name = 'SYSVOL';  Path = 'C:\Windows\SYSVOL'; Description = '';             Special = $false; ShareType = 'FileSystemDirectory' }
            }

            # De rechten verschillen per share: -ParameterFilter kiest de juiste mock.
            Mock -ModuleName InfraDoc Get-SmbShareAccess -ParameterFilter { $Name -eq 'HR' } -MockWith {
                [PSCustomObject]@{ AccountName = 'LAB\GRP_HR'; AccessControlType = 'Allow'; AccessRight = 'Full' }
            }
            Mock -ModuleName InfraDoc Get-SmbShareAccess -ParameterFilter { $Name -eq 'Publiek' } -MockWith {
                [PSCustomObject]@{ AccountName = 'Everyone'; AccessControlType = 'Allow'; AccessRight = 'Full' }
            }
            Mock -ModuleName InfraDoc Get-SmbShareAccess -ParameterFilter { $Name -eq 'SYSVOL' } -MockWith {
                [PSCustomObject]@{ AccountName = 'Everyone'; AccessControlType = 'Allow'; AccessRight = 'Read' }
            }

            Mock -ModuleName InfraDoc New-CimSession -MockWith { }

            # De eigen computernaam: dan opent de functie geen CIM-sessie.
            $result = Get-IDocShareInfo -ComputerName $env:COMPUTERNAME
        }

        It 'laat de verborgen beheershares weg' {
            $result.Share | Should -Not -Contain 'ADMIN$'
        }

        It 'geeft een object per gewone share' {
            $result.Count | Should -Be 3
        }

        It 'zet de rechten om naar leesbare tekst' {
            ($result | Where-Object Share -eq 'HR').Access | Should -Be 'LAB\GRP_HR: Allow Full'
        }

        It 'herkent een share waar Everyone alles mag' {
            ($result | Where-Object Share -eq 'Publiek').EveryoneRight | Should -Be 'Full'
        }

        It 'neemt het type van de share over als tekst' {
            ($result | Where-Object Share -eq 'SYSVOL').ShareType | Should -Be 'FileSystemDirectory'
        }

        It 'herkent een share waar Everyone enkel mag lezen' {
            ($result | Where-Object Share -eq 'SYSVOL').EveryoneRight | Should -Be 'Read'
        }

        It 'markeert een gewone share niet' {
            ($result | Where-Object Share -eq 'HR').EveryoneAccess | Should -BeFalse
        }

        It 'opent geen sessie voor de eigen computer' {
            Should -Invoke -ModuleName InfraDoc New-CimSession -Scope Context -Times 0 -Exactly
        }
    }

    Context 'Een computer zonder gewone shares' {

        BeforeAll {
            # Enkel beheershares, zoals op SRV01 in het lab.
            Mock -ModuleName InfraDoc Get-SmbShare -MockWith {
                [PSCustomObject]@{ Name = 'ADMIN$'; Path = 'C:\Windows'; Description = 'Remote Admin'; Special = $true }
                [PSCustomObject]@{ Name = 'C$';     Path = 'C:\';        Description = 'Default share'; Special = $true }
            }

            $result = Get-IDocShareInfo -ComputerName $env:COMPUTERNAME -WarningVariable warnings -WarningAction SilentlyContinue
        }

        It 'geeft niets terug' {
            $result | Should -BeNullOrEmpty
        }

        It 'meldt de computer niet als onbereikbaar' {
            $warnings | Should -BeNullOrEmpty
        }
    }

    Context 'De computer is niet bereikbaar' {

        BeforeAll {
            Mock -ModuleName InfraDoc New-CimSession -MockWith { throw 'WinRM cannot complete the operation' }
            Mock -ModuleName InfraDoc Remove-CimSession -MockWith { }

            $result = Get-IDocShareInfo -ComputerName 'OFFLINE01' -WarningAction SilentlyContinue
        }

        It 'crasht niet en geeft de status Onbereikbaar' {
            $result.Status | Should -Be 'Onbereikbaar'
        }

        It 'probeert geen sessie te sluiten die nooit geopend werd' {
            Should -Invoke -ModuleName InfraDoc Remove-CimSession -Scope Context -Times 0 -Exactly
        }
    }
}
