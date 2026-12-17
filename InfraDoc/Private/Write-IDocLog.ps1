function Write-IDocLog {
    <#
    .SYNOPSIS
        Schrijft een regel naar het logbestand van InfraDoc.

    .DESCRIPTION
        Interne hulpfunctie (Private).
        Voegt een regel toe aan het logbestand van vandaag, bv.
        C:\InfraDoc\Logs\InfraDoc_20261217.log, met de tijd, het niveau en de melding:
        2026-12-17 10:30:00 [INFO] Documentatie gestart
        De map wordt aangemaakt als ze nog niet bestaat.
        De melding verschijnt ook als Verbose-uitvoer, zodat -Verbose ze toont.
        Lukt het schrijven niet (bv. geen rechten), dan geeft de functie een
        waarschuwing, maar stopt de documentatie niet.

    .PARAMETER Message
        De melding.

    .PARAMETER Level
        INFO, WARNING of ERROR. Standaard INFO.

    .PARAMETER LogPath
        De map van het logbestand.

    .EXAMPLE
        Write-IDocLog -Message 'Documentatie gestart' -LogPath 'C:\InfraDoc\Logs'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Message,

        [ValidateSet('INFO', 'WARNING', 'ERROR')]
        [string]$Level = 'INFO',

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$LogPath
    )

    Write-Verbose $Message

    try {
        if (-not (Test-Path -Path $LogPath -PathType Container)) {
            New-Item -ItemType Directory -Path $LogPath -Force -ErrorAction Stop | Out-Null
        }

        # Een logbestand per dag: de datum zit in de bestandsnaam.
        $file = Join-Path -Path $LogPath -ChildPath ("InfraDoc_{0:yyyyMMdd}.log" -f (Get-Date))
        $line = '{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}' -f (Get-Date), $Level, $Message

        Add-Content -Path $file -Value $line -ErrorAction Stop
    }
    catch {
        # Loggen mag de documentatie zelf nooit tegenhouden.
        Write-Warning "Kon niet naar het logbestand schrijven: $($_.Exception.Message)"
    }
}
