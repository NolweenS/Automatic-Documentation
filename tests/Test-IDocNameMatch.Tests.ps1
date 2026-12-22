# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
}

Describe 'Test-IDocNameMatch' {

    # Interne functie (Private): daarom InModuleScope, zoals bij Get-IDocConfig.

    It 'herkent een exacte naam, zoals vroeger met -contains' {
        InModuleScope InfraDoc { Test-IDocNameMatch -Name 'XPS Viewer' -Pattern 'Windows PowerShell', 'XPS Viewer' } | Should -BeTrue
    }

    It 'aanvaardt jokertekens' {
        InModuleScope InfraDoc { Test-IDocNameMatch -Name 'Microsoft Print to PDF (redirected 2)' -Pattern 'Microsoft Print to PDF*' } | Should -BeTrue
    }

    It 'maakt geen verschil tussen hoofdletters en kleine letters' {
        InModuleScope InfraDoc { Test-IDocNameMatch -Name 'bitlocker drive encryption' -Pattern 'BitLocker*' } | Should -BeTrue
    }

    It 'geeft False als geen enkel patroon overeenkomt' {
        InModuleScope InfraDoc { Test-IDocNameMatch -Name 'File and Storage Services' -Pattern 'BitLocker*', 'XPS Viewer' } | Should -BeFalse
    }

    It 'geeft False bij een lege lijst, zodat dan niets verborgen wordt' {
        InModuleScope InfraDoc { Test-IDocNameMatch -Name 'File Server' -Pattern @() } | Should -BeFalse
    }
}
