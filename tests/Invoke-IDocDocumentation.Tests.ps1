# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
}

Describe 'Invoke-IDocDocumentation' {

    # Het hoofdcommando roept veel andere functies aan. In deze tests vervang
    # ik ze allemaal door mocks: zo test ik enkel of het hoofdcommando de
    # juiste functies aanroept, met de juiste servers, en de resultaten goed
    # samenbrengt. De collectors zelf hebben hun eigen tests.

    BeforeAll {
        Mock -ModuleName InfraDoc Get-IDocConfig -MockWith {
            [PSCustomObject]@{ LogPath = 'TestDrive:\Logs'; SnapshotPath = 'TestDrive:\Snapshots'; ComputerName = @(); SearchBase = ''; StaleLogonDays = 90 }
        }
        Mock -ModuleName InfraDoc Write-IDocLog -MockWith { }
        Mock -ModuleName InfraDoc Test-WSMan -MockWith { }

        Mock -ModuleName InfraDoc Get-IDocSystemInfo  -MockWith { [PSCustomObject]@{ ComputerName = 'FS01'; Status = 'OK' } }
        Mock -ModuleName InfraDoc Get-IDocDiskInfo    -MockWith { [PSCustomObject]@{ ComputerName = 'FS01'; Drive = 'C:' } }
        Mock -ModuleName InfraDoc Get-IDocNetworkInfo -MockWith { }
        Mock -ModuleName InfraDoc Get-IDocRoleInfo    -MockWith { }
        Mock -ModuleName InfraDoc Get-IDocShareInfo   -MockWith { }
        Mock -ModuleName InfraDoc Get-IDocPrinterInfo -MockWith { }

        Mock -ModuleName InfraDoc Get-IDocADUserInfo  -MockWith { [PSCustomObject]@{ Name = 'lisa.maes' } }
        Mock -ModuleName InfraDoc Get-IDocADGroupInfo -MockWith { [PSCustomObject]@{ Name = 'GRP_HR' } }

        # Doen alsof de ActiveDirectory-module er is.
        Mock -ModuleName InfraDoc Get-Command -ParameterFilter { $Name -eq 'Get-ADUser' } -MockWith {
            [PSCustomObject]@{ Name = 'Get-ADUser' }
        }

        Mock -ModuleName InfraDoc Find-IDocServer -MockWith { }

        # De waarschuwingen hebben hun eigen tests (Get-IDocWarning.Tests.ps1).
        Mock -ModuleName InfraDoc Get-IDocWarning -MockWith { }

        # De snapshots ook (Snapshot.Tests.ps1 en Compare-IDocSnapshot.Tests.ps1).
        # Standaard: er is nog geen vorige snapshot.
        Mock -ModuleName InfraDoc Get-IDocLatestSnapshot -MockWith { }
        Mock -ModuleName InfraDoc Compare-IDocSnapshot -MockWith { }
        Mock -ModuleName InfraDoc Save-IDocSnapshot -MockWith { }
    }

    Context 'Met -ComputerName' {

        BeforeAll {
            $result = Invoke-IDocDocumentation -ComputerName 'FS01', 'SRV01'
        }

        It 'zoekt geen servers in AD' {
            Should -Invoke -ModuleName InfraDoc Find-IDocServer -Scope Context -Times 0 -Exactly
        }

        It 'markeert beide servers als OK' {
            $result.Servers.Count | Should -Be 2
            $result.Servers.Status | Should -Not -Contain 'Onbereikbaar'
        }

        It 'roept de collectors aan met beide servers' {
            Should -Invoke -ModuleName InfraDoc Get-IDocSystemInfo -Scope Context -ParameterFilter {
                ($ComputerName -join ',') -eq 'FS01,SRV01'
            }
        }

        It 'brengt de resultaten samen in een object' {
            $result.Disks[0].Drive | Should -Be 'C:'
            $result.ADUsers[0].Name | Should -Be 'lisa.maes'
        }
    }

    Context 'Zonder -ComputerName: servers uit AD, waarvan een niet bereikbaar' {

        BeforeAll {
            Mock -ModuleName InfraDoc Find-IDocServer -MockWith {
                [PSCustomObject]@{ Name = 'FS01';    DaysSinceLogon = 1 }
                [PSCustomObject]@{ Name = 'OUD-SRV'; DaysSinceLogon = 200 }
            }
            Mock -ModuleName InfraDoc Test-WSMan -ParameterFilter { $ComputerName -eq 'OUD-SRV' } -MockWith {
                throw 'WinRM cannot complete the operation'
            }

            $result = Invoke-IDocDocumentation
        }

        It 'zoekt de servers in AD' {
            Should -Invoke -ModuleName InfraDoc Find-IDocServer -Scope Context -Times 1 -Exactly
        }

        It 'markeert een server die zich al lang niet aanmeldde als mogelijk verouderd' {
            ($result.Servers | Where-Object Name -eq 'OUD-SRV').Status | Should -Be 'Mogelijk verouderd account'
        }

        It 'roept de collectors niet aan voor de onbereikbare server' {
            Should -Invoke -ModuleName InfraDoc Get-IDocSystemInfo -Scope Context -Times 0 -Exactly -ParameterFilter {
                $ComputerName -contains 'OUD-SRV'
            }
        }
    }

    Context 'Active Directory vindt geen enkele server' {

        BeforeAll {
            # Bv. door een typfout in SearchBase: Find-IDocServer geeft niets terug.
            Mock -ModuleName InfraDoc Find-IDocServer -MockWith { }
            Mock -ModuleName InfraDoc Write-Warning -MockWith { }

            $result = Invoke-IDocDocumentation
        }

        It 'crasht niet en geeft een lege lijst van servers' {
            @($result.Servers).Count | Should -Be 0
        }

        It 'geeft een waarschuwing' {
            Should -Invoke -ModuleName InfraDoc Write-Warning -Scope Context -ParameterFilter { $Message -match 'Geen servers gevonden' }
        }
    }

    Context 'Een opgegeven server die niet bereikbaar is' {

        BeforeAll {
            Mock -ModuleName InfraDoc Test-WSMan -MockWith { throw 'WinRM cannot complete the operation' }

            $result = Invoke-IDocDocumentation -ComputerName 'OFFLINE01'
        }

        It 'markeert de server als Onbereikbaar' {
            $result.Servers[0].Status | Should -Be 'Onbereikbaar'
        }

        It 'bewaart de foutmelding' {
            $result.Servers[0].Error | Should -Be 'WinRM cannot complete the operation'
        }

        It 'roept geen enkele collector aan' {
            Should -Invoke -ModuleName InfraDoc Get-IDocSystemInfo -Scope Context -Times 0 -Exactly
        }
    }

    Context 'Test-WSMan geeft zijn fout als XML' {

        BeforeAll {
            # Zo ziet een echte fout van Test-WSMan eruit (vastgesteld op een pc).
            Mock -ModuleName InfraDoc Test-WSMan -MockWith {
                throw '<f:WSManFault xmlns:f="http://schemas.microsoft.com/wbem/wsman/1/wsmanfault" Code="2150859193" Machine="pc01"><f:Message>The WinRM client cannot process the request because the server name cannot be resolved. </f:Message></f:WSManFault>'
            }

            $result = Invoke-IDocDocumentation -ComputerName 'BESTAATNIET01'
        }

        It 'houdt enkel de leesbare melding over' {
            $result.Servers[0].Error | Should -Be 'The WinRM client cannot process the request because the server name cannot be resolved.'
        }
    }

    Context 'Zonder ActiveDirectory-module' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-Command -ParameterFilter { $Name -eq 'Get-ADUser' } -MockWith { $null }
            Mock -ModuleName InfraDoc Write-Warning -MockWith { }

            $result = Invoke-IDocDocumentation -ComputerName 'FS01'
        }

        It 'documenteert de servers toch' {
            $result.SystemInfo.Count | Should -Be 1
        }

        It 'slaat de gebruikers en groepen over met een waarschuwing' {
            $result.ADUsers | Should -BeNullOrEmpty
            Should -Invoke -ModuleName InfraDoc Write-Warning -Scope Context
        }
    }

    Context 'Active Directory is niet bereikbaar' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-IDocADUserInfo -MockWith { throw 'Unable to contact the server' }
            Mock -ModuleName InfraDoc Write-Warning -MockWith { }

            $result = Invoke-IDocDocumentation -ComputerName 'FS01'
        }

        It 'stopt de documentatie niet' {
            $result.SystemInfo.Count | Should -Be 1
        }

        It 'geeft een waarschuwing' {
            Should -Invoke -ModuleName InfraDoc Write-Warning -Scope Context
        }
    }

    Context 'Eerste run: nog geen vorige snapshot' {

        BeforeAll {
            $result = Invoke-IDocDocumentation -ComputerName 'FS01'
        }

        It 'heeft een datum voor de run' {
            $result.GeneratedAt | Should -BeOfType [datetime]
        }

        It 'heeft geen wijzigingen en geen vorige snapshot' {
            @($result.Changes).Count | Should -Be 0
            $result.PreviousSnapshot | Should -BeNullOrEmpty
        }

        It 'vergelijkt niet' {
            Should -Invoke -ModuleName InfraDoc Compare-IDocSnapshot -Scope Context -Times 0 -Exactly
        }

        It 'bewaart wel een snapshot, in SnapshotPath' {
            Should -Invoke -ModuleName InfraDoc Save-IDocSnapshot -Scope Context -Times 1 -Exactly -ParameterFilter {
                $Path -eq 'TestDrive:\Snapshots'
            }
        }
    }

    Context 'Met een vorige snapshot' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-IDocLatestSnapshot -MockWith {
                [PSCustomObject]@{ GeneratedAt = '2026-12-22T16:44:00'; Servers = @() }
            }
            Mock -ModuleName InfraDoc Compare-IDocSnapshot -MockWith {
                [PSCustomObject]@{ Category = 'Shares'; Change = 'Nieuw'; Subject = 'HR' }
            }

            $result = Invoke-IDocDocumentation -ComputerName 'FS01'
        }

        It 'vergelijkt met de vorige snapshot' {
            Should -Invoke -ModuleName InfraDoc Compare-IDocSnapshot -Scope Context -Times 1 -Exactly
        }

        It 'voegt de wijzigingen toe, altijd als lijst' {
            # Een wijziging: zonder @(...) zou Changes geen lijst zijn.
            $result.Changes.Count | Should -Be 1
            $result.Changes[0].Subject | Should -Be 'HR'
        }

        It 'onthoudt de datum van de vorige snapshot' {
            $result.PreviousSnapshot | Should -Be '2026-12-22T16:44:00'
        }
    }

    Context 'Met -NoSnapshot' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-IDocLatestSnapshot -MockWith {
                [PSCustomObject]@{ GeneratedAt = '2026-12-22T16:44:00'; Servers = @() }
            }

            $result = Invoke-IDocDocumentation -ComputerName 'FS01' -NoSnapshot
        }

        It 'vergelijkt wel' {
            Should -Invoke -ModuleName InfraDoc Compare-IDocSnapshot -Scope Context -Times 1 -Exactly
        }

        It 'bewaart geen snapshot' {
            Should -Invoke -ModuleName InfraDoc Save-IDocSnapshot -Scope Context -Times 0 -Exactly
        }
    }

    Context 'De snapshot bewaren mislukt' {

        BeforeAll {
            Mock -ModuleName InfraDoc Save-IDocSnapshot -MockWith { throw 'Access to the path is denied' }
            Mock -ModuleName InfraDoc Write-Warning -MockWith { }

            $result = Invoke-IDocDocumentation -ComputerName 'FS01'
        }

        It 'geeft de documentatie toch terug' {
            $result.SystemInfo.Count | Should -Be 1
        }

        It 'geeft een waarschuwing' {
            Should -Invoke -ModuleName InfraDoc Write-Warning -Scope Context -ParameterFilter { $Message -match 'snapshot kon niet bewaard' }
        }
    }
}
