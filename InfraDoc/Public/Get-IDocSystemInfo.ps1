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

    .EXAMPLE
        Get-IDocSystemInfo

        Haalt de systeeminfo op van de lokale computer.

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
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        # ValueFromPipeline: namen kunnen via de pipeline binnenkomen.
        # ValueFromPipelineByPropertyName: objecten met een eigenschap
        # ComputerName (of Name, via de alias) werken ook, bv. de uitvoer
        # van Get-ADComputer.
        [Parameter(ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('Name')]
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName = $env:COMPUTERNAME
    )

    # process { } wordt uitgevoerd voor elk object dat via de pipeline binnenkomt.
    process {
        foreach ($computer in $ComputerName) {

            Write-Verbose "Systeeminfo ophalen van $computer"

            # De hulpfunctie uit Private maakt de parameters klaar (splatting).
            $cimParams = New-IDocCimParameter -ComputerName $computer

            try {
                $os  = Get-CimInstance -ClassName Win32_OperatingSystem @cimParams
                $cs  = Get-CimInstance -ClassName Win32_ComputerSystem  @cimParams
                $cpu = Get-CimInstance -ClassName Win32_Processor       @cimParams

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
            catch {
                Write-Warning "Kon systeeminfo van $computer niet ophalen: $($_.Exception.Message)"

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
                    Error        = $_.Exception.Message
                }
            }
        }
    }
}
