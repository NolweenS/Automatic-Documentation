function Invoke-IDocCimQuery {
    <#
    .SYNOPSIS
        Vraagt een CIM-klasse op bij een of meer servers en geeft het resultaat per server terug.

    .DESCRIPTION
        Interne hulpfunctie (Private), gebruikt door de collectors.
        Geeft per server een object terug met:
        - ComputerName: de naam van de server;
        - Instances:    wat Get-CimInstance teruggaf (kan leeg zijn);
        - Error:        de foutmelding als het mislukte, anders $null.
        Zo moet een collector enkel nog die objecten omzetten naar zijn uitvoer,
        op dezelfde manier voor -ComputerName en voor -CimSession.

        Met -ComputerName: een aanroep per computer, een na een.
        Met -CimSession:   EEN aanroep voor alle sessies samen. Volgens de
        design-test (README, "Design-test: parallel scannen") is dat de snelste
        manier: Get-CimInstance vraagt alle servers tegelijk, en de wachttijd op
        een trage of onbereikbare server telt niet op.

    .PARAMETER ClassName
        De CIM-klasse, bv. Win32_LogicalDisk.

    .PARAMETER Filter
        Optioneel: een filter, bv. 'DriveType=3'.

    .PARAMETER ComputerName
        Een of meer computernamen.

    .PARAMETER CimSession
        Een of meer open CIM-sessies.

    .EXAMPLE
        Invoke-IDocCimQuery -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -CimSession $sessions
    #>
    [CmdletBinding(DefaultParameterSetName = 'ComputerName')]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ClassName,

        [string]$Filter,

        [Parameter(Mandatory, ParameterSetName = 'ComputerName')]
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [Parameter(Mandatory, ParameterSetName = 'CimSession')]
        [ValidateNotNullOrEmpty()]
        [Microsoft.Management.Infrastructure.CimSession[]]$CimSession
    )

    $query = @{ ClassName = $ClassName }
    if ($Filter) {
        $query.Filter = $Filter
    }

    # --- Met computernamen: een na een, zoals vroeger -----------------------

    if ($PSCmdlet.ParameterSetName -eq 'ComputerName') {
        foreach ($computer in $ComputerName) {
            Write-Verbose "$ClassName ophalen van $computer"
            $cimParams = New-IDocCimParameter -ComputerName $computer
            try {
                $instances = @(Get-CimInstance @query @cimParams)
                [PSCustomObject]@{ ComputerName = $computer; Instances = $instances; Error = $null }
            }
            catch {
                [PSCustomObject]@{ ComputerName = $computer; Instances = @(); Error = $_.Exception.Message }
            }
        }
        return
    }

    # --- Met sessies: een aanroep voor alle servers samen -------------------

    Write-Verbose "$ClassName ophalen van $($CimSession.ComputerName -join ', ')"
    $cimParams = New-IDocCimParameter -CimSession $CimSession

    try {
        # -ErrorAction Continue (uit $cimParams): een fout op een server stopt
        # de andere niet. 2>&1 stuurt de fouten (stroom 2) mee naar de gewone
        # uitvoer (stroom 1). Daarna scheid ik ze op type: een fout is een
        # ErrorRecord, een resultaat niet.
        $output = @(Get-CimInstance @query @cimParams 2>&1)
        $cimErrors = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
        $instances = @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })
    }
    catch {
        # De aanroep zelf mislukte (niet een enkele server): dan geldt de fout
        # voor alle servers.
        foreach ($session in $CimSession) {
            [PSCustomObject]@{ ComputerName = $session.ComputerName; Instances = @(); Error = $_.Exception.Message }
        }
        return
    }

    # Elk resultaat weet van welke server het komt (PSComputerName), en elke
    # fout ook (OriginInfo.PSComputerName). Zo verdeel ik alles per server.
    foreach ($session in $CimSession) {
        $name = $session.ComputerName
        $serverError = $cimErrors | Where-Object { $_.OriginInfo.PSComputerName -eq $name } | Select-Object -First 1

        if ($serverError) {
            [PSCustomObject]@{ ComputerName = $name; Instances = @(); Error = $serverError.Exception.Message }
        }
        else {
            [PSCustomObject]@{
                ComputerName = $name
                Instances    = @($instances | Where-Object { $_.PSComputerName -eq $name })
                Error        = $null
            }
        }
    }
}
