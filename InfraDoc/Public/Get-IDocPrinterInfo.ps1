function Get-IDocPrinterInfo {
    <#
    .SYNOPSIS
        Haalt de printers van een of meer computers op.

    .DESCRIPTION
        Geeft per printer een object terug met de naam, het stuurprogramma,
        de poort, of de printer gedeeld is en onder welke naam, en de status
        van de printer (bv. Inactief, Offline).
        Is een computer niet bereikbaar, dan geeft de functie voor die computer
        een object terug met de status 'Onbereikbaar' en gaat ze verder.

    .PARAMETER ComputerName
        De naam van een of meer computers. Standaard de lokale computer.

    .EXAMPLE
        Get-IDocPrinterInfo -ComputerName SRV01

        Toont de printers van SRV01.

    .EXAMPLE
        Find-IDocServer | Get-IDocPrinterInfo | Where-Object Shared

        Toont alle gedeelde printers op alle servers.

    .OUTPUTS
        PSCustomObject met ComputerName, Status, Printer, Driver, Port, Shared,
        ShareName, PrinterStatus en Error.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('Name')]
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName = $env:COMPUTERNAME
    )

    begin {
        # begin { } wordt een keer uitgevoerd, voor het eerste object uit de pipeline.
        # Hier maak ik een opzoektabel: Win32_Printer geeft de status als getal,
        # deze hashtable vertaalt dat getal naar leesbare tekst.
        $statusText = @{
            1 = 'Anders'
            2 = 'Onbekend'
            3 = 'Inactief'
            4 = 'Aan het afdrukken'
            5 = 'Opwarmen'
            6 = 'Gestopt'
            7 = 'Offline'
        }
    }

    process {
        foreach ($computer in $ComputerName) {

            Write-Verbose "Printers ophalen van $computer"

            $cimParams = New-IDocCimParameter -ComputerName $computer

            try {
                $printers = Get-CimInstance -ClassName Win32_Printer @cimParams

                foreach ($printer in $printers) {

                    # Het getal opzoeken in de tabel; staat het er niet in, dan 'Onbekend'.
                    $code = [int]$printer.PrinterStatus
                    if ($statusText.ContainsKey($code)) {
                        $printerStatus = $statusText[$code]
                    }
                    else {
                        $printerStatus = 'Onbekend'
                    }

                    [PSCustomObject]@{
                        ComputerName  = $computer
                        Status        = 'OK'
                        Printer       = $printer.Name
                        Driver        = $printer.DriverName
                        Port          = $printer.PortName
                        Shared        = $printer.Shared
                        ShareName     = $printer.ShareName
                        PrinterStatus = $printerStatus
                        Error         = $null
                    }
                }
            }
            catch {
                Write-Warning "Kon printers van $computer niet ophalen: $($_.Exception.Message)"

                [PSCustomObject]@{
                    ComputerName  = $computer
                    Status        = 'Onbereikbaar'
                    Printer       = $null
                    Driver        = $null
                    Port          = $null
                    Shared        = $null
                    ShareName     = $null
                    PrinterStatus = $null
                    Error         = $_.Exception.Message
                }
            }
        }
    }
}
