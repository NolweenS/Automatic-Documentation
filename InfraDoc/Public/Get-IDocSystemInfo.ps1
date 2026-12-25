function Get-IDocSystemInfo {
    <#
    .SYNOPSIS
        Haalt basisinformatie op over een of meer computers.

    .DESCRIPTION
        Geeft per computer het besturingssysteem, de versie, de laatste herstart,
        het domein, de processor en het geheugen terug als object.
        De gegevens komen uit CIM (Win32_OperatingSystem, Win32_ComputerSystem
        en Win32_Processor).
        Is een computer niet bereikbaar, dan stopt de functie niet: ze geeft
        voor die computer een object terug met de status 'Onbereikbaar' en de
        foutmelding, en gaat verder met de volgende computer.

    .PARAMETER ComputerName
        De naam van een of meer computers. Standaard de lokale computer.
        De computers worden een na een bevraagd.

    .PARAMETER CimSession
        Een of meer open CIM-sessies (uit New-CimSession). Alle servers worden
        in een keer bevraagd: zo werkt Invoke-IDocDocumentation.

    .EXAMPLE
        Get-IDocSystemInfo

        Haalt de systeeminfo op van de lokale computer.

    .EXAMPLE
        $sessions = New-CimSession -ComputerName FS01, SRV01
        Get-IDocSystemInfo -CimSession $sessions
        $sessions | Remove-CimSession

        Bevraagt FS01 en SRV01 tegelijk, via sessies.

    .EXAMPLE
        Get-IDocSystemInfo -ComputerName FS01, SRV01

        Haalt de systeeminfo op van FS01 en SRV01.

    .EXAMPLE
        'FS01', 'SRV01' | Get-IDocSystemInfo

        Dezelfde computers, maar via de pipeline.

    .OUTPUTS
        PSCustomObject met ComputerName, Status, OS, Version, LastBoot, Domain,
        CPU, Cores, MemoryGB en Error.
    #>
    # Twee manieren van aanroepen (parameter sets): met namen of met sessies.
    # Zonder iets op te geven geldt ComputerName (de eigen computer).
    [CmdletBinding(DefaultParameterSetName = 'ComputerName')]
    [OutputType([PSCustomObject])]
    param(
        # ValueFromPipeline: namen kunnen via de pipeline binnenkomen.
        # ValueFromPipelineByPropertyName: objecten met een eigenschap
        # ComputerName (of Name, via de alias) werken ook, bv. de uitvoer
        # van Get-ADComputer.
        [Parameter(ParameterSetName = 'ComputerName', ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('Name')]
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName = $env:COMPUTERNAME,

        [Parameter(Mandatory, ParameterSetName = 'CimSession')]
        [ValidateNotNullOrEmpty()]
        [Microsoft.Management.Infrastructure.CimSession[]]$CimSession
    )

    # process { } wordt uitgevoerd voor elk object dat via de pipeline binnenkomt.
    process {
        # Welke servers: de namen of de sessies. Splatting geeft het juiste
        # door aan de hulpfunctie Invoke-IDocCimQuery.
        if ($PSCmdlet.ParameterSetName -eq 'CimSession') {
            $target = @{ CimSession = $CimSession }
        }
        else {
            $target = @{ ComputerName = $ComputerName }
        }

        # Drie klassen, elk in een keer voor alle servers. De hulpfunctie geeft
        # per server een object terug, telkens in dezelfde volgorde: plaats $i
        # is dus in alle drie de lijsten dezelfde server.
        $osResults  = @(Invoke-IDocCimQuery -ClassName Win32_OperatingSystem @target)
        $csResults  = @(Invoke-IDocCimQuery -ClassName Win32_ComputerSystem  @target)
        $cpuResults = @(Invoke-IDocCimQuery -ClassName Win32_Processor       @target)

        for ($i = 0; $i -lt $osResults.Count; $i++) {

            $computer = $osResults[$i].ComputerName

            # De eerste fout van de drie, als er een is.
            $errorText = @($osResults[$i].Error, $csResults[$i].Error, $cpuResults[$i].Error) |
                Where-Object { $_ } | Select-Object -First 1

            if (-not $errorText) {
                $os  = $osResults[$i].Instances | Select-Object -First 1
                $cs  = $csResults[$i].Instances | Select-Object -First 1
                $cpu = $cpuResults[$i].Instances

                [PSCustomObject]@{
                    ComputerName = $computer
                    Status       = 'OK'
                    OS           = $os.Caption
                    Version      = $os.Version
                    LastBoot     = $os.LastBootUpTime
                    Domain       = $cs.Domain
                    # Een computer kan meerdere processors hebben:
                    # de naam van de eerste volstaat, de kernen tel ik op.
                    CPU          = ($cpu | Select-Object -First 1).Name
                    Cores        = ($cpu | Measure-Object -Property NumberOfCores -Sum).Sum
                    # TotalPhysicalMemory is in bytes; 1GB is een ingebouwde constante.
                    MemoryGB     = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
                    Error        = $null
                }
            }
            else {
                Write-Warning "Kon systeeminfo van $computer niet ophalen: $errorText"

                # Toch een object teruggeven, met dezelfde eigenschappen,
                # zodat het rapport de computer als 'Onbereikbaar' kan tonen.
                [PSCustomObject]@{
                    ComputerName = $computer
                    Status       = 'Onbereikbaar'
                    OS           = $null
                    Version      = $null
                    LastBoot     = $null
                    Domain       = $null
                    CPU          = $null
                    Cores        = $null
                    MemoryGB     = $null
                    Error        = $errorText
                }
            }
        }
    }
}
