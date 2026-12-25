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

    Context 'Met -CimSession: twee servers, waarvan een een fout geeft' {

        BeforeAll {
            # Sessie-objecten zonder verbinding; zie Get-IDocSystemInfo.Tests.ps1.
            $sessions = @(New-CimSession -ComputerName 'FS01', 'SRV01' -SkipTestConnection)

            # Een aanroep voor beide sessies: FS01 geeft zijn shares (met een
            # beheershare), SRV01 geeft een fout.
            Mock -ModuleName InfraDoc Get-SmbShare -MockWith {
                [PSCustomObject]@{ PSComputerName = 'FS01'; Name = 'ADMIN$';  Path = 'C:\Windows';        Description = ''; Special = $true }
                [PSCustomObject]@{ PSComputerName = 'FS01'; Name = 'Publiek'; Path = 'F:\Shares\Publiek'; Description = ''; Special = $false; ShareType = 'FileSystemDirectory' }
                Get-TestCimError -ComputerName 'SRV01' -Message 'WinRM cannot complete the operation'
            }
            Mock -ModuleName InfraDoc Get-SmbShareAccess -MockWith {
                [PSCustomObject]@{ AccountName = 'Everyone'; AccessControlType = 'Allow'; AccessRight = 'Full' }
            }
            Mock -ModuleName InfraDoc New-CimSession -MockWith { }
            Mock -ModuleName InfraDoc Remove-CimSession -MockWith { }

            $result = Get-IDocShareInfo -CimSession $sessions -WarningAction SilentlyContinue
        }

        AfterAll {
            # Remove-CimSession is hier niet gemockt: de mock geldt enkel binnen de module.
            $sessions | Remove-CimSession
        }

        It 'documenteert de shares van de server die antwoordt, zonder beheershares' {
            $fs01 = @($result | Where-Object ComputerName -eq 'FS01')
            $fs01.Count | Should -Be 1
            $fs01[0].Share | Should -Be 'Publiek'
            $fs01[0].EveryoneRight | Should -Be 'Full'
        }

        It 'geeft de andere server de status Onbereikbaar, met de melding' {
            $srv01 = $result | Where-Object ComputerName -eq 'SRV01'
            $srv01.Status | Should -Be 'Onbereikbaar'
            $srv01.Error | Should -Match 'WinRM'
        }

        It 'vraagt de shares een keer op, voor beide servers samen' {
            Should -Invoke -ModuleName InfraDoc Get-SmbShare -Scope Context -Times 1 -Exactly -ParameterFilter { $CimSession.Count -eq 2 }
        }

        It 'vraagt de rechten op met de sessie van de juiste server' {
            Should -Invoke -ModuleName InfraDoc Get-SmbShareAccess -Scope Context -Times 1 -Exactly -ParameterFilter {
                $Name -eq 'Publiek' -and $CimSession.ComputerName -eq 'FS01'
            }
        }

        It 'opent en sluit zelf geen sessies: die zijn van wie ze meegaf' {
            Should -Invoke -ModuleName InfraDoc New-CimSession -Scope Context -Times 0 -Exactly
            Should -Invoke -ModuleName InfraDoc Remove-CimSession -Scope Context -Times 0 -Exactly
        }
    }
}
