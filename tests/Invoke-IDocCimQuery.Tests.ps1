# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
param()

BeforeAll {
    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
    . "$PSScriptRoot\TestHelper.ps1"

    # Sessie-objecten zonder verbinding; zie Get-IDocSystemInfo.Tests.ps1.
    $script:sessions = @(New-CimSession -ComputerName 'FS01', 'SRV01' -SkipTestConnection)
}

AfterAll {
    $script:sessions | Remove-CimSession
}

# Invoke-IDocCimQuery en New-IDocCimParameter zijn Private: met InModuleScope
# voer ik de test uit "binnen" de module. De collectors testen het gewone
# geval al; hier enkel wat zij niet testen.

Describe 'Invoke-IDocCimQuery' {

    It 'geeft per sessie een object, ook voor een server zonder resultaten' {
        Mock -ModuleName InfraDoc Get-CimInstance -MockWith {
            [PSCustomObject]@{ PSComputerName = 'FS01'; Name = 'HP-Boekhouding' }
        }
        $results = @(InModuleScope InfraDoc -Parameters @{ Sessions = $script:sessions } {
                Invoke-IDocCimQuery -ClassName Win32_Printer -CimSession $Sessions
            })

        $results.Count | Should -Be 2
        @($results[0].Instances).Count | Should -Be 1
        # SRV01 heeft geen printers: geen fout, gewoon een lege lijst.
        @($results[1].Instances).Count | Should -Be 0
        $results[1].Error | Should -BeNullOrEmpty
    }

    It 'geeft alle servers de fout als de aanroep zelf mislukt' {
        # Een fout die niet bij een server hoort, maar de hele aanroep stopt.
        Mock -ModuleName InfraDoc Get-CimInstance -MockWith { throw 'De aanroep mislukte' }
        $results = @(InModuleScope InfraDoc -Parameters @{ Sessions = $script:sessions } {
                Invoke-IDocCimQuery -ClassName Win32_Printer -CimSession $Sessions
            })

        $results.Count | Should -Be 2
        $results.Error | Should -Be @('De aanroep mislukte', 'De aanroep mislukte')
    }
}

Describe 'New-IDocCimParameter' {

    It 'geeft met -CimSession de sessies door en laat fouten de rest niet stoppen' {
        $cimParams = InModuleScope InfraDoc -Parameters @{ Sessions = $script:sessions } {
            New-IDocCimParameter -CimSession $Sessions
        }
        $cimParams.CimSession.Count | Should -Be 2
        $cimParams.ErrorAction | Should -Be 'Continue'
        $cimParams.Verbose | Should -BeFalse
    }

    It 'geeft voor de eigen computer geen -ComputerName mee' {
        $cimParams = InModuleScope InfraDoc { New-IDocCimParameter -ComputerName $env:COMPUTERNAME }
        $cimParams.ContainsKey('ComputerName') | Should -BeFalse
    }
}
