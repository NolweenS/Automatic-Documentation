# PSScriptAnalyzer ziet niet dat Pester variabelen uit BeforeAll doorgeeft
# aan de It-blokken, en de computernamen zijn bewust gekozen testdata.
# Zie Get-IDocSystemInfo.Tests.ps1 voor de volledige uitleg.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '')]
# De stubs van de AD-commando's hebben parameters die ze zelf niet gebruiken:
# ze bestaan enkel om door de mocks vervangen te worden.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '')]
param()

BeforeAll {
    # Op een pc zonder ActiveDirectory-module bestaan de AD-commando's niet,
    # en Pester kan geen commando mocken dat niet bestaat. Daarom maak ik
    # lege stubs aan. Get-ADComputer is nodig voor de controle in
    # Assert-IDocADModule, Get-ADUser voor de functie zelf.
    $script:stubs = @()
    if (-not (Get-Command -Name Get-ADComputer -ErrorAction SilentlyContinue)) {
        function global:Get-ADComputer { [CmdletBinding()] param($Filter, $Properties, $SearchBase, [System.Management.Automation.PSCredential]$Credential) }
        $script:stubs += 'Get-ADComputer'
    }
    if (-not (Get-Command -Name Get-ADUser -ErrorAction SilentlyContinue)) {
        function global:Get-ADUser { [CmdletBinding()] param($Filter, $Properties, $SearchBase, [System.Management.Automation.PSCredential]$Credential) }
        $script:stubs += 'Get-ADUser'
    }

    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
}

AfterAll {
    # De stubs weer opruimen.
    foreach ($stub in $script:stubs) {
        Remove-Item -Path "Function:\$stub"
    }
}

Describe 'Get-IDocADUserInfo' {

    Context 'Active Directory geeft twee gebruikers terug' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-ADUser -MockWith {
                [PSCustomObject]@{
                    Name = 'lisa.maes'; SamAccountName = 'lisa.maes'; Enabled = $true
                    CanonicalName = 'lab.local/HR/lisa.maes'
                    LastLogonDate = (Get-Date).AddDays(-3)
                    MemberOf = @('CN=GRP_HR,OU=HR,DC=lab,DC=local')
                }
                [PSCustomObject]@{
                    Name = 'jan.willems'; SamAccountName = 'jan.willems'; Enabled = $false
                    CanonicalName = 'lab.local/HR/jan.willems'
                    LastLogonDate = $null
                    MemberOf = @('CN=GRP_HR,OU=HR,DC=lab,DC=local', 'CN=GRP_IT,OU=IT,DC=lab,DC=local')
                }
            }

            $result = Get-IDocADUserInfo
        }

        It 'geeft een object per gebruiker' {
            $result.Count | Should -Be 2
        }

        It 'haalt de OU uit het pad' {
            ($result | Where-Object Name -eq 'lisa.maes').OU | Should -Be 'lab.local/HR'
        }

        It 'houdt enkel de namen van de groepen over' {
            ($result | Where-Object Name -eq 'jan.willems').Groups | Should -Be 'GRP_HR, GRP_IT'
        }

        It 'neemt over of het account ingeschakeld is' {
            ($result | Where-Object Name -eq 'jan.willems').Enabled | Should -BeFalse
        }

        It 'laat DaysSinceLogon leeg als de gebruiker zich nooit aanmeldde' {
            ($result | Where-Object Name -eq 'jan.willems').DaysSinceLogon | Should -BeNullOrEmpty
        }
    }

    Context 'Met -Credential' {

        It 'geeft het account door aan Get-ADUser' {
            Mock -ModuleName InfraDoc Get-ADUser -MockWith { }
            # Een account zonder echt wachtwoord: een lege SecureString volstaat.
            $testAccount = [System.Management.Automation.PSCredential]::new('LAB\testbeheerder', [System.Security.SecureString]::new())

            Get-IDocADUserInfo -Credential $testAccount
            Should -Invoke -ModuleName InfraDoc Get-ADUser -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'LAB\testbeheerder' }
        }
    }

    Context 'Active Directory is niet bereikbaar' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-ADUser -MockWith { throw 'Unable to contact the server' }
        }

        It 'stopt met een duidelijke melding' {
            { Get-IDocADUserInfo } | Should -Throw -ExpectedMessage '*Kon Active Directory niet bevragen*'
        }
    }

    Context 'De ActiveDirectory-module ontbreekt' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-Command -MockWith { $null }
        }

        It 'stopt met een melding over RSAT' {
            { Get-IDocADUserInfo } | Should -Throw -ExpectedMessage '*RSAT*'
        }
    }
}
