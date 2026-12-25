function New-IDocCimParameter {
    <#
    .SYNOPSIS
        Maakt de parameters voor Get-CimInstance klaar, voor een computer of voor sessies.

    .DESCRIPTION
        Interne hulpfunctie (Private): wordt enkel gebruikt door de collectors
        van InfraDoc en is niet zichtbaar voor de gebruiker.
        Geeft een hashtable terug om te splatten op Get-CimInstance.

        Met -ComputerName (een computer):
        - -ErrorAction Stop, zodat een fout in de catch belandt;
        - -ComputerName enkel voor een andere computer: voor de eigen computer
          is dan geen WinRM nodig.

        Met -CimSession (een of meer open sessies):
        - -CimSession met alle sessies, voor een aanroep voor alle servers samen;
        - -ErrorAction Continue: een fout op een server mag de andere servers
          niet stoppen. De aanroeper vangt de fouten op met 2>&1 (zie
          Invoke-IDocCimQuery).

    .PARAMETER ComputerName
        De naam van de computer.

    .PARAMETER CimSession
        Een of meer open CIM-sessies (uit New-CimSession).

    .EXAMPLE
        $cimParams = New-IDocCimParameter -ComputerName 'FS01'
        Get-CimInstance -ClassName Win32_OperatingSystem @cimParams

    .EXAMPLE
        $cimParams = New-IDocCimParameter -CimSession $sessions
        $output = Get-CimInstance -ClassName Win32_OperatingSystem @cimParams 2>&1
    #>
    # Het werkwoord New laat PSScriptAnalyzer -WhatIf (ShouldProcess) verwachten.
    # Deze functie maakt enkel een hashtable in het geheugen en verandert niets
    # aan het systeem, dus -WhatIf heeft hier geen zin.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Maakt enkel een hashtable in het geheugen, verandert niets aan het systeem.')]
    [CmdletBinding(DefaultParameterSetName = 'ComputerName')]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'ComputerName')]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName,

        [Parameter(Mandatory, ParameterSetName = 'CimSession')]
        [ValidateNotNullOrEmpty()]
        [Microsoft.Management.Infrastructure.CimSession[]]$CimSession
    )

    # Verbose = $false: -Verbose van de gebruiker wordt anders doorgegeven aan
    # Get-CimInstance, dat dan zelf meldingen als "Perform operation
    # 'Enumerate CimInstances'..." toont. Zo verschijnen enkel de meldingen
    # van InfraDoc zelf.
    if ($PSCmdlet.ParameterSetName -eq 'CimSession') {
        return @{ CimSession = $CimSession; ErrorAction = 'Continue'; Verbose = $false }
    }

    $cimParams = @{ ErrorAction = 'Stop'; Verbose = $false }

    if ($ComputerName -ne $env:COMPUTERNAME -and $ComputerName -ne 'localhost') {
        $cimParams.ComputerName = $ComputerName
    }

    # De hashtable teruggeven aan de functie die deze hulpfunctie aanroept.
    $cimParams
}
