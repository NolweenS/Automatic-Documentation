# Hulpfuncties voor de tests. Geen .Tests.ps1, dus Pester voert dit bestand
# niet zelf uit: de testbestanden laden het in met een punt (dot-sourcing):
#   . "$PSScriptRoot\TestHelper.ps1"

function Get-TestCimError {
    <#
    .SYNOPSIS
        Maakt een fout zoals CIM die geeft voor een server in een sessie.

    .DESCRIPTION
        Een echte fout van Get-CimInstance, Get-SmbShare of New-CimSession weet
        van welke server ze komt: OriginInfo.PSComputerName. Deze functie maakt
        zo'n fout na, voor de mocks.
        De collectors vangen fouten op met 2>&1: dan komen de fouten tussen de
        gewone uitvoer terecht. Een mock geeft de fout daarom gewoon terug als
        uitvoer, en de collector ziet hetzelfde als bij een echte fout.

    .EXAMPLE
        Mock -ModuleName InfraDoc Get-CimInstance -MockWith {
            [PSCustomObject]@{ PSComputerName = 'FS01'; Caption = 'Windows Server' }
            Get-TestCimError -ComputerName 'SRV01' -Message 'Access is denied'
        }
    #>
    param(
        [string]$ComputerName,
        [string]$Message
    )

    $record = [System.Management.Automation.ErrorRecord]::new(
        [System.Exception]::new($Message), 'TestFout', 'ConnectionError', $null)
    $origin = [System.Management.Automation.Remoting.OriginInfo]::new($ComputerName, [guid]::Empty)
    [System.Management.Automation.Runspaces.RemotingErrorRecord]::new($record, $origin)
}
