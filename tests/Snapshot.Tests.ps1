# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()
BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
}

# Save-IDocSnapshot en Get-IDocLatestSnapshot zijn Private: ze worden niet
# geexporteerd. Met InModuleScope voer ik de test uit "binnen" de module.

Describe 'Save-IDocSnapshot' {

    BeforeAll {
        $script:doc = [PSCustomObject]@{
            GeneratedAt = [datetime]'2026-12-24 16:52:30'
            Config      = [PSCustomObject]@{ OutputPath = 'C:\geheim' }
            Servers     = @([PSCustomObject]@{ Name = 'FS01'; Status = 'OK' })
            Shares      = @([PSCustomObject]@{ ComputerName = 'FS01'; Share = 'Publiek' })
            Warnings    = @([PSCustomObject]@{ Severity = 'Hoog' })
        }
    }

    It 'maakt een JSON-bestand met de datum en het uur in de naam' {
        $path = Join-Path $TestDrive 'Snapshots1'
        $file = InModuleScope InfraDoc -Parameters @{ Doc = $script:doc; Path = $path } {
            Save-IDocSnapshot -Documentation $Doc -Path $Path
        }
        $file.Name | Should -Be 'InfraDoc_20261224_165230.json'
    }

    It 'bewaart de gegevens zodat ze terug te lezen zijn' {
        $path = Join-Path $TestDrive 'Snapshots2'
        $file = InModuleScope InfraDoc -Parameters @{ Doc = $script:doc; Path = $path } {
            Save-IDocSnapshot -Documentation $Doc -Path $Path
        }
        $back = Get-Content $file.FullName -Raw | ConvertFrom-Json
        @($back.Shares)[0].Share | Should -Be 'Publiek'
        @($back.Servers)[0].Status | Should -Be 'OK'
    }

    It 'bewaart de instellingen en waarschuwingen niet' {
        $path = Join-Path $TestDrive 'Snapshots3'
        $file = InModuleScope InfraDoc -Parameters @{ Doc = $script:doc; Path = $path } {
            Save-IDocSnapshot -Documentation $Doc -Path $Path
        }
        $text = Get-Content $file.FullName -Raw
        $text | Should -Not -Match 'geheim'
        $text | Should -Not -Match 'Warnings'
    }

    It 'maakt geen bestand met -WhatIf' {
        $path = Join-Path $TestDrive 'Snapshots4'
        InModuleScope InfraDoc -Parameters @{ Doc = $script:doc; Path = $path } {
            Save-IDocSnapshot -Documentation $Doc -Path $Path -WhatIf
        }
        $path | Should -Not -Exist
    }
}

Describe 'Get-IDocLatestSnapshot' {

    It 'geeft niets terug als de map niet bestaat' {
        $path = Join-Path $TestDrive 'BestaatNiet'
        InModuleScope InfraDoc -Parameters @{ Path = $path } {
            Get-IDocLatestSnapshot -Path $Path
        } | Should -BeNullOrEmpty
    }

    It 'geeft niets terug als er nog geen snapshot is' {
        $path = Join-Path $TestDrive 'Leeg'
        New-Item -ItemType Directory -Path $path | Out-Null
        InModuleScope InfraDoc -Parameters @{ Path = $path } {
            Get-IDocLatestSnapshot -Path $Path
        } | Should -BeNullOrEmpty
    }

    It 'kiest de nieuwste snapshot' {
        $path = Join-Path $TestDrive 'Twee'
        New-Item -ItemType Directory -Path $path | Out-Null
        Set-Content -Path (Join-Path $path 'InfraDoc_20261222_164400.json') -Value '{"GeneratedAt":"2026-12-22T16:44:00"}'
        Set-Content -Path (Join-Path $path 'InfraDoc_20261224_165200.json') -Value '{"GeneratedAt":"2026-12-24T16:52:00"}'

        $snapshot = InModuleScope InfraDoc -Parameters @{ Path = $path } {
            Get-IDocLatestSnapshot -Path $Path
        }
        # [datetime]: PowerShell 7 maakt van zo'n tekst zelf een datum, 5.1 niet.
        [datetime]$snapshot.GeneratedAt | Should -Be ([datetime]'2026-12-24 16:52:00')
    }

    It 'stopt niet bij een beschadigd bestand, maar geeft een waarschuwing' {
        $path = Join-Path $TestDrive 'Kapot'
        New-Item -ItemType Directory -Path $path | Out-Null
        Set-Content -Path (Join-Path $path 'InfraDoc_20261224_165200.json') -Value 'dit is geen json'

        # 3>&1: stuur de waarschuwingen (stroom 3) naar de gewone uitvoer (stroom 1),
        # zodat ik ze kan controleren. Er mag enkel een waarschuwing uitkomen.
        $output = @(InModuleScope InfraDoc -Parameters @{ Path = $path } {
                Get-IDocLatestSnapshot -Path $Path 3>&1
            })
        $output.Count | Should -Be 1
        $output[0] | Should -BeOfType [System.Management.Automation.WarningRecord]
        $output[0].Message | Should -Match 'kan niet gelezen worden'
    }
}
