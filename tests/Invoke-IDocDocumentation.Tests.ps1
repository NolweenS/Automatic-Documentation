# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
    . "$PSScriptRoot\TestHelper.ps1"

    # Echte sessie-objecten, maar zonder verbinding (-SkipTestConnection), voor
    # alle servernamen in deze tests. De mock van New-CimSession geeft de
    # sessies terug van de servers waarvoor hij aangeroepen wordt.
    $script:fakeSessions = @(New-CimSession -ComputerName 'FS01', 'SRV01', 'OUD-SRV', $env:COMPUTERNAME -SkipTestConnection)
}

AfterAll {
    # Hier is Remove-CimSession niet gemockt: de mock geldt enkel binnen de module.
    $script:fakeSessions | Remove-CimSession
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

        # Sessies: een sessie voor elke gevraagde server, en sluiten doet niets.
        Mock -ModuleName InfraDoc New-CimSession -MockWith {
            $script:fakeSessions | Where-Object { $ComputerName -contains $_.ComputerName }
        }
        Mock -ModuleName InfraDoc Remove-CimSession -MockWith { }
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

        It 'roept de collectors een keer aan, met de sessies van beide servers' {
            Should -Invoke -ModuleName InfraDoc Get-IDocSystemInfo -Scope Context -Times 1 -Exactly -ParameterFilter {
                ((@($CimSession.ComputerName) | Sort-Object) -join ',') -eq 'FS01,SRV01'
            }
        }

        It 'sluit de sessies op het einde' {
            Should -Invoke -ModuleName InfraDoc Remove-CimSession -Scope Context -Times 1 -Exactly -ParameterFilter {
                $CimSession.Count -eq 2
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
                $CimSession.ComputerName -contains 'OUD-SRV'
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

    Context 'Een server waarvoor geen sessie lukt' {

        BeforeAll {
            # Test-WSMan lukt voor beide, maar de sessie enkel voor FS01.
            # Met 2>&1 komen de fouten tussen de uitvoer (zie TestHelper.ps1).
            Mock -ModuleName InfraDoc New-CimSession -MockWith {
                $script:fakeSessions | Where-Object ComputerName -eq 'FS01'
                Get-TestCimError -ComputerName 'SRV01' -Message 'Access is denied'
            }

            $result = Invoke-IDocDocumentation -ComputerName 'FS01', 'SRV01'
        }

        It 'markeert die server als Onbereikbaar, met de melding' {
            $srv01 = $result.Servers | Where-Object Name -eq 'SRV01'
            $srv01.Status | Should -Be 'Onbereikbaar'
            $srv01.Error | Should -Be 'Access is denied'
        }

        It 'documenteert de andere server toch' {
            ($result.Servers | Where-Object Name -eq 'FS01').Status | Should -Be 'OK'
            Should -Invoke -ModuleName InfraDoc Get-IDocSystemInfo -Scope Context -Times 1 -Exactly -ParameterFilter {
                ($CimSession.ComputerName -join ',') -eq 'FS01'
            }
        }
    }

    Context 'De eigen computer' {

        BeforeAll {
            $result = Invoke-IDocDocumentation -ComputerName $env:COMPUTERNAME
        }

        It 'opent een sessie via DCOM, zodat geen WinRM nodig is' {
            Should -Invoke -ModuleName InfraDoc New-CimSession -Scope Context -Times 1 -Exactly -ParameterFilter {
                "$($SessionOption.GetType().Name)" -eq 'DComSessionOptions'
            }
        }

        It 'test WinRM niet voor de eigen computer' {
            Should -Invoke -ModuleName InfraDoc Test-WSMan -Scope Context -Times 0 -Exactly
        }
    }

    Context 'ThrottleLimit' {

        BeforeAll {
            # ThrottleLimit 1: de collectors krijgen de sessies een voor een.
            Mock -ModuleName InfraDoc Get-IDocConfig -MockWith {
                [PSCustomObject]@{ LogPath = 'TestDrive:\Logs'; SnapshotPath = 'TestDrive:\Snapshots'; ComputerName = @(); SearchBase = ''; StaleLogonDays = 90; ThrottleLimit = 1 }
            }

            $result = Invoke-IDocDocumentation -ComputerName 'FS01', 'SRV01'
        }

        It 'geeft de sessies in groepjes van ThrottleLimit door' {
            Should -Invoke -ModuleName InfraDoc Get-IDocSystemInfo -Scope Context -Times 2 -Exactly -ParameterFilter {
                $CimSession.Count -eq 1
            }
        }
    }

    Context 'Een fout tijdens de documentatie' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-IDocWarning -MockWith { throw 'Er ging iets mis' }
        }

        It 'geeft de fout door' {
            { Invoke-IDocDocumentation -ComputerName 'FS01' } | Should -Throw -ExpectedMessage 'Er ging iets mis'
        }

        It 'sluit de sessies toch' {
            Should -Invoke -ModuleName InfraDoc Remove-CimSession -Scope Context -Times 1 -Exactly
        }
    }

    Context 'Met -Credential' {

        BeforeAll {
            # Een account zonder echt wachtwoord: een lege SecureString volstaat.
            $testAccount = [System.Management.Automation.PSCredential]::new('LAB\testbeheerder', [System.Security.SecureString]::new())

            # Zonder -ComputerName: zo wordt ook Find-IDocServer aangeroepen.
            Mock -ModuleName InfraDoc Find-IDocServer -MockWith {
                [PSCustomObject]@{ Name = 'FS01'; DaysSinceLogon = 1 }
            }

            $result = Invoke-IDocDocumentation -Credential $testAccount
        }

        It 'geeft het account door aan Find-IDocServer' {
            Should -Invoke -ModuleName InfraDoc Find-IDocServer -Scope Context -ParameterFilter { $Credential.UserName -eq 'LAB\testbeheerder' }
        }

        It 'geeft het account door aan Test-WSMan, met -Authentication Default' {
            Should -Invoke -ModuleName InfraDoc Test-WSMan -Scope Context -ParameterFilter {
                $Credential.UserName -eq 'LAB\testbeheerder' -and $Authentication -eq 'Default'
            }
        }

        It 'geeft het account door aan New-CimSession' {
            Should -Invoke -ModuleName InfraDoc New-CimSession -Scope Context -ParameterFilter { $Credential.UserName -eq 'LAB\testbeheerder' }
        }

        It 'geeft het account door aan de AD-collectors' {
            Should -Invoke -ModuleName InfraDoc Get-IDocADUserInfo -Scope Context -ParameterFilter { $Credential.UserName -eq 'LAB\testbeheerder' }
            Should -Invoke -ModuleName InfraDoc Get-IDocADGroupInfo -Scope Context -ParameterFilter { $Credential.UserName -eq 'LAB\testbeheerder' }
        }

        It 'bewaart het account niet in het resultaat' {
            $result.PSObject.Properties.Name | Should -Not -Contain 'Credential'
        }
    }

    Context 'Zonder -Credential' {

        BeforeAll {
            Mock -ModuleName InfraDoc Find-IDocServer -MockWith {
                [PSCustomObject]@{ Name = 'FS01'; DaysSinceLogon = 1 }
            }

            $result = Invoke-IDocDocumentation
        }

        It 'geeft geen -Credential door: dan geldt het eigen account' {
            Should -Invoke -ModuleName InfraDoc Find-IDocServer -Scope Context -Times 0 -Exactly -ParameterFilter { $null -ne $Credential }
            Should -Invoke -ModuleName InfraDoc Test-WSMan -Scope Context -Times 0 -Exactly -ParameterFilter { $null -ne $Credential }
            Should -Invoke -ModuleName InfraDoc New-CimSession -Scope Context -Times 0 -Exactly -ParameterFilter { $null -ne $Credential }
            Should -Invoke -ModuleName InfraDoc Get-IDocADUserInfo -Scope Context -Times 0 -Exactly -ParameterFilter { $null -ne $Credential }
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
