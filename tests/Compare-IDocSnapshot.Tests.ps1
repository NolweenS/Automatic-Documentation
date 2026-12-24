# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()
BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force

    # Een vorige documentatie met twee servers.
    $script:previous = [PSCustomObject]@{
        GeneratedAt = '2026-12-22T16:44:00'
        Servers     = @(
            [PSCustomObject]@{ Name = 'FS01';  Status = 'OK' }
            [PSCustomObject]@{ Name = 'SRV01'; Status = 'OK' }
        )
        SystemInfo  = @(
            [PSCustomObject]@{ ComputerName = 'FS01';  OS = 'Windows Server 2025'; CPU = 'Intel Xeon'; MemoryGB = 3.9 }
            [PSCustomObject]@{ ComputerName = 'SRV01'; OS = 'Windows Server 2025'; CPU = 'Intel Xeon'; MemoryGB = 3.9 }
        )
        Disks       = @(
            [PSCustomObject]@{ ComputerName = 'FS01';  Drive = 'C:'; Label = 'Windows'; SizeGB = 126.9; FreeGB = 110.2 }
            [PSCustomObject]@{ ComputerName = 'SRV01'; Drive = 'C:'; Label = 'Windows'; SizeGB = 126.9; FreeGB = 109.5 }
        )
        Network     = @()
        Roles       = @(
            [PSCustomObject]@{ ComputerName = 'FS01';  Name = 'File and Storage Services' }
            [PSCustomObject]@{ ComputerName = 'SRV01'; Name = 'Print and Document Services' }
        )
        Shares      = @(
            [PSCustomObject]@{ ComputerName = 'FS01'; Share = 'Publiek'; Path = 'F:\Shares\Publiek'; Access = 'Everyone: Allow Full' }
        )
        Printers    = @()
        ADUsers     = @(
            [PSCustomObject]@{ Name = 'jan.willems'; OU = 'lab.local/HR'; Enabled = $false; Groups = 'GRP_HR'; LastLogonDate = $null }
            [PSCustomObject]@{ Name = 'lisa.maes';   OU = 'lab.local/HR'; Enabled = $true;  Groups = 'GRP_HR'; LastLogonDate = $null }
        )
        ADGroups    = @(
            [PSCustomObject]@{ Name = 'GRP_HR'; Members = 'jan.willems, lisa.maes' }
        )
    }

    # Een kopie via JSON, net zoals een echte snapshot terugkomt uit een bestand.
    function Copy-TestDocumentation {
        $script:previous | ConvertTo-Json -Depth 5 | ConvertFrom-Json
    }
}

Describe 'Compare-IDocSnapshot' {

    Context 'Er is niets veranderd' {

        It 'geeft niets terug' {
            $current = Copy-TestDocumentation
            Compare-IDocSnapshot -Previous $script:previous -Current $current | Should -BeNullOrEmpty
        }
    }

    Context 'Enkel waarden die altijd veranderen' {

        It 'meldt een andere vrije ruimte niet' {
            $current = Copy-TestDocumentation
            $current.Disks[0].FreeGB = 50
            Compare-IDocSnapshot -Previous $script:previous -Current $current | Should -BeNullOrEmpty
        }
    }

    Context 'Printers die RDP doorgeeft' {

        It 'meldt een andere RDP-printer (poort TS...) niet' {
            # Bij elke RDP-sessie krijgt de doorgegeven printer een ander nummer.
            $old = Copy-TestDocumentation
            $old.Printers = @([PSCustomObject]@{ ComputerName = 'FS01'; Printer = 'Canon (redirected 2)'; Driver = 'x'; Port = 'TS002'; Shared = $false })
            $current = Copy-TestDocumentation
            $current.Printers = @([PSCustomObject]@{ ComputerName = 'FS01'; Printer = 'Canon (redirected 5)'; Driver = 'x'; Port = 'TS005'; Shared = $false })
            Compare-IDocSnapshot -Previous $old -Current $current | Should -BeNullOrEmpty
        }
    }

    Context 'Een server kreeg een andere grootte' {

        BeforeAll {
            $current = Copy-TestDocumentation
            $current.SystemInfo[0].CPU = 'AMD EPYC'
            $current.SystemInfo[0].MemoryGB = 7.9
            $changes = @(Compare-IDocSnapshot -Previous $script:previous -Current $current)
        }

        It 'meldt twee gewijzigde eigenschappen' {
            $changes.Count | Should -Be 2
            $changes.Change | Should -Be @('Gewijzigd', 'Gewijzigd')
        }

        It 'bewaart de oude en de nieuwe waarde' {
            $memory = $changes | Where-Object Property -eq 'MemoryGB'
            $memory.ComputerName | Should -Be 'FS01'
            $memory.OldValue | Should -Be '3.9'
            $memory.NewValue | Should -Be '7.9'
        }
    }

    Context 'Een nieuwe share en een verwijderde rol' {

        BeforeAll {
            $current = Copy-TestDocumentation
            $current.Shares = @($current.Shares) + [PSCustomObject]@{ ComputerName = 'FS01'; Share = 'HR'; Path = 'F:\Shares\HR'; Access = 'LAB\GRP_HR: Allow Full' }
            $current.Roles = @($current.Roles | Where-Object ComputerName -ne 'SRV01')
            $changes = @(Compare-IDocSnapshot -Previous $script:previous -Current $current)
        }

        It 'meldt de nieuwe share' {
            $share = $changes | Where-Object Category -eq 'Shares'
            $share.Change | Should -Be 'Nieuw'
            $share.Subject | Should -Be 'HR'
        }

        It 'meldt de verwijderde rol' {
            $role = $changes | Where-Object Category -eq 'Rollen'
            $role.Change | Should -Be 'Verwijderd'
            $role.Subject | Should -Be 'Print and Document Services'
        }
    }

    Context 'Een server is nu onbereikbaar' {

        BeforeAll {
            $current = Copy-TestDocumentation
            $current.Servers[1].Status = 'Onbereikbaar'
            # Van een onbereikbare server zijn er geen gegevens.
            $current.SystemInfo = @($current.SystemInfo | Where-Object ComputerName -ne 'SRV01')
            $current.Disks = @($current.Disks | Where-Object ComputerName -ne 'SRV01')
            $current.Roles = @($current.Roles | Where-Object ComputerName -ne 'SRV01')
            $changes = @(Compare-IDocSnapshot -Previous $script:previous -Current $current)
        }

        It 'meldt enkel de nieuwe status' {
            $changes.Count | Should -Be 1
            $changes[0].Category | Should -Be 'Servers'
            $changes[0].OldValue | Should -Be 'OK'
            $changes[0].NewValue | Should -Be 'Onbereikbaar'
        }

        It 'meldt de schijven en rollen niet als verwijderd' {
            $changes | Where-Object Change -eq 'Verwijderd' | Should -BeNullOrEmpty
        }
    }

    Context 'Een nieuwe server' {

        It 'meldt de server als nieuw' {
            $current = Copy-TestDocumentation
            $current.Servers = @($current.Servers) + [PSCustomObject]@{ Name = 'DC01'; Status = 'OK' }
            $change = Compare-IDocSnapshot -Previous $script:previous -Current $current
            $change.Category | Should -Be 'Servers'
            $change.Change | Should -Be 'Nieuw'
            $change.Subject | Should -Be 'DC01'
        }
    }

    Context 'Active Directory' {

        It 'meldt een gebruiker die uitgeschakeld werd' {
            $current = Copy-TestDocumentation
            $current.ADUsers[1].Enabled = $false
            $change = Compare-IDocSnapshot -Previous $script:previous -Current $current
            $change.Category | Should -Be 'Gebruikers'
            $change.Subject | Should -Be 'lisa.maes'
            $change.Property | Should -Be 'Enabled'
        }

        It 'vergelijkt niet als Active Directory ontbrak in de huidige run' {
            $current = Copy-TestDocumentation
            $current.ADUsers = @()
            $current.ADGroups = @()
            Compare-IDocSnapshot -Previous $script:previous -Current $current | Should -BeNullOrEmpty
        }
    }
}
