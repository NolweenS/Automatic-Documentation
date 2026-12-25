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
    # Stubs voor de AD-commando's, zoals in Get-IDocADUserInfo.Tests.ps1.
    $script:stubs = @()
    if (-not (Get-Command -Name Get-ADComputer -ErrorAction SilentlyContinue)) {
        function global:Get-ADComputer { [CmdletBinding()] param($Filter, $Properties, $SearchBase, [System.Management.Automation.PSCredential]$Credential) }
        $script:stubs += 'Get-ADComputer'
    }
    if (-not (Get-Command -Name Get-ADUser -ErrorAction SilentlyContinue)) {
        function global:Get-ADUser { [CmdletBinding()] param($Filter, $Properties, $SearchBase, [System.Management.Automation.PSCredential]$Credential) }
        $script:stubs += 'Get-ADUser'
    }
    if (-not (Get-Command -Name Get-ADGroup -ErrorAction SilentlyContinue)) {
        function global:Get-ADGroup { [CmdletBinding()] param($Filter, $Properties, $SearchBase, [System.Management.Automation.PSCredential]$Credential) }
        $script:stubs += 'Get-ADGroup'
    }

    Import-Module "$PSScriptRoot\..\InfraDoc\InfraDoc.psd1" -Force
}

AfterAll {
    foreach ($stub in $script:stubs) {
        Remove-Item -Path "Function:\$stub"
    }
}

Describe 'Get-IDocADGroupInfo' {

    Context 'Een groep met een ingeschakeld en een uitgeschakeld lid, en een groep met een geneste groep' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-ADGroup -MockWith {
                [PSCustomObject]@{
                    Name = 'GRP_HR'; GroupScope = 'Global'
                    CanonicalName = 'lab.local/HR/GRP_HR'
                    Members = @(
                        'CN=lisa.maes,OU=HR,DC=lab,DC=local'
                        'CN=jan.willems,OU=HR,DC=lab,DC=local'
                    )
                }
                [PSCustomObject]@{
                    Name = 'Administrators'; GroupScope = 'DomainLocal'
                    CanonicalName = 'lab.local/Builtin/Administrators'
                    Members = @('CN=Domain Admins,CN=Users,DC=lab,DC=local')
                }
            }

            Mock -ModuleName InfraDoc Get-ADUser -MockWith {
                [PSCustomObject]@{ DistinguishedName = 'CN=lisa.maes,OU=HR,DC=lab,DC=local';   SamAccountName = 'lisa.maes';   Enabled = $true }
                [PSCustomObject]@{ DistinguishedName = 'CN=jan.willems,OU=HR,DC=lab,DC=local'; SamAccountName = 'jan.willems'; Enabled = $false }
            }

            $result = Get-IDocADGroupInfo
        }

        It 'telt de leden van een groep' {
            ($result | Where-Object Name -eq 'GRP_HR').MemberCount | Should -Be 2
        }

        It 'toont de namen van de leden' {
            ($result | Where-Object Name -eq 'GRP_HR').Members | Should -Be 'lisa.maes, jan.willems'
        }

        It 'vindt het uitgeschakelde lid' {
            ($result | Where-Object Name -eq 'GRP_HR').DisabledMembers | Should -Be 'jan.willems'
        }

        It 'toont de naam van een geneste groep die geen gebruiker is' {
            ($result | Where-Object Name -eq 'Administrators').Members | Should -Be 'Domain Admins'
        }

        It 'vraagt de gebruikers maar een keer op, niet per groep' {
            Should -Invoke -ModuleName InfraDoc Get-ADUser -Scope Context -Times 1 -Exactly
        }
    }

    Context 'Met -Credential' {

        It 'geeft het account door aan Get-ADGroup en Get-ADUser' {
            Mock -ModuleName InfraDoc Get-ADGroup -MockWith { }
            Mock -ModuleName InfraDoc Get-ADUser -MockWith { }
            # Een account zonder echt wachtwoord: een lege SecureString volstaat.
            $testAccount = [System.Management.Automation.PSCredential]::new('LAB\testbeheerder', [System.Security.SecureString]::new())

            Get-IDocADGroupInfo -Credential $testAccount
            Should -Invoke -ModuleName InfraDoc Get-ADGroup -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'LAB\testbeheerder' }
            Should -Invoke -ModuleName InfraDoc Get-ADUser -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'LAB\testbeheerder' }
        }
    }

    Context 'Active Directory is niet bereikbaar' {

        BeforeAll {
            Mock -ModuleName InfraDoc Get-ADGroup -MockWith { throw 'Unable to contact the server' }
        }

        It 'stopt met een duidelijke melding' {
            { Get-IDocADGroupInfo } | Should -Throw -ExpectedMessage '*Kon Active Directory niet bevragen*'
        }
    }
}
