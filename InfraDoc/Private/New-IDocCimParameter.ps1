function New-IDocCimParameter {
    <#
    .SYNOPSIS
        Maakt de parameters voor Get-CimInstance klaar voor een computer.

    .DESCRIPTION
        Interne hulpfunctie (Private): wordt enkel gebruikt door de collectors
        van InfraDoc en is niet zichtbaar voor de gebruiker.
        Geeft een hashtable terug om te splatten op Get-CimInstance.
        -ErrorAction Stop staat er altijd in, zodat fouten in de catch belanden.
        -ComputerName wordt enkel toegevoegd voor een andere computer:
        voor de eigen computer is dan geen WinRM nodig.

    .PARAMETER ComputerName
        De naam van de computer.

    .EXAMPLE
        $cimParams = New-IDocCimParameter -ComputerName 'FS01'
        Get-CimInstance -ClassName Win32_OperatingSystem @cimParams
    #>
    # Het werkwoord New laat PSScriptAnalyzer -WhatIf (ShouldProcess) verwachten.
    # Deze functie maakt enkel een hashtable in het geheugen en verandert niets
    # aan het systeem, dus -WhatIf heeft hier geen zin.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Maakt enkel een hashtable in het geheugen, verandert niets aan het systeem.')]
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName
    )

    $cimParams = @{ ErrorAction = 'Stop' }

    if ($ComputerName -ne $env:COMPUTERNAME -and $ComputerName -ne 'localhost') {
        $cimParams.ComputerName = $ComputerName
    }

    # De hashtable teruggeven aan de functie die deze hulpfunctie aanroept.
    $cimParams
}
