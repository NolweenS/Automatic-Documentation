function Get-IDocDiskInfo {
    <#
    .SYNOPSIS
        Haalt de lokale schijven van een of meer computers op, met hun grootte en vrije ruimte.

    .DESCRIPTION
        Geeft per schijf een object terug met de letter, het label, de grootte,
        de vrije ruimte in GB en het percentage vrije ruimte.
        Enkel vaste lokale schijven worden getoond (DriveType 3), dus geen
        cd-stations of netwerkschijven.
        Is een computer niet bereikbaar, dan geeft de functie voor die computer
        een object terug met de status 'Onbereikbaar' en gaat ze verder.

    .PARAMETER ComputerName
        De naam van een of meer computers. Standaard de lokale computer.
        De computers worden een na een bevraagd.

    .PARAMETER CimSession
        Een of meer open CIM-sessies (uit New-CimSession). Alle servers worden
        in een keer bevraagd: zo werkt Invoke-IDocDocumentation.

    .EXAMPLE
        Get-IDocDiskInfo

        Toont de schijven van de lokale computer.

    .EXAMPLE
        Get-IDocDiskInfo -ComputerName FS01 | Where-Object FreePercent -lt 10

        Toont de schijven van FS01 met minder dan 10 % vrije ruimte.

    .OUTPUTS
        PSCustomObject met ComputerName, Status, Drive, Label, SizeGB, FreeGB,
        FreePercent en Error.
    #>
    # Twee manieren van aanroepen: met namen of met sessies (zie Get-IDocSystemInfo).
    [CmdletBinding(DefaultParameterSetName = 'ComputerName')]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(ParameterSetName = 'ComputerName', ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('Name')]
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName = $env:COMPUTERNAME,

        [Parameter(Mandatory, ParameterSetName = 'CimSession')]
        [ValidateNotNullOrEmpty()]
        [Microsoft.Management.Infrastructure.CimSession[]]$CimSession
    )

    process {
        if ($PSCmdlet.ParameterSetName -eq 'CimSession') {
            $target = @{ CimSession = $CimSession }
        }
        else {
            $target = @{ ComputerName = $ComputerName }
        }

        # -Filter "DriveType=3": enkel vaste lokale schijven.
        # De filter wordt op de computer zelf uitgevoerd, dus er komt
        # minder data over het netwerk dan met Where-Object achteraf.
        # De hulpfunctie geeft een object per server: de schijven of de fout.
        $results = Invoke-IDocCimQuery -ClassName Win32_LogicalDisk -Filter 'DriveType=3' @target

        foreach ($result in $results) {

            $computer = $result.ComputerName

            if (-not $result.Error) {
                foreach ($disk in $result.Instances) {

                    # Delen door 0 vermijden bij een schijf zonder grootte.
                    if ($disk.Size -gt 0) {
                        $freePercent = [math]::Round(($disk.FreeSpace / $disk.Size) * 100, 1)
                    }
                    else {
                        $freePercent = 0
                    }

                    [PSCustomObject]@{
                        ComputerName = $computer
                        Status       = 'OK'
                        Drive        = $disk.DeviceID
                        Label        = $disk.VolumeName
                        SizeGB       = [math]::Round($disk.Size / 1GB, 1)
                        FreeGB       = [math]::Round($disk.FreeSpace / 1GB, 1)
                        FreePercent  = $freePercent
                        Error        = $null
                    }
                }
            }
            else {
                Write-Warning "Kon schijven van $computer niet ophalen: $($result.Error)"

                [PSCustomObject]@{
                    ComputerName = $computer
                    Status       = 'Onbereikbaar'
                    Drive        = $null
                    Label        = $null
                    SizeGB       = $null
                    FreeGB       = $null
                    FreePercent  = $null
                    Error        = $result.Error
                }
            }
        }
    }
}
