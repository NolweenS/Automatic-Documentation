function Get-IDocConfig {
    <#
    .SYNOPSIS
        Leest het configbestand van InfraDoc in en controleert het.

    .DESCRIPTION
        Interne hulpfunctie (Private).
        Begint met de standaardwaarden en vervangt die door de waarden uit het
        configbestand. Zo werkt de tool ook als het configbestand een instelling
        niet bevat, of als er helemaal geen configbestand is.
        Daarna controleert de functie of de waarden geldig zijn. Een onbekende
        instelling (bv. een typfout) geeft een waarschuwing; een ongeldige waarde
        stopt de functie met een duidelijke melding.

    .PARAMETER Path
        Het pad naar een configbestand. Zonder -Path wordt InfraDoc.config.psd1
        in de map van de module gebruikt, als het bestaat.

    .EXAMPLE
        $config = Get-IDocConfig
        $config.DiskFreePercentWarning

    .OUTPUTS
        PSCustomObject met alle instellingen.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    # De standaardwaarden: gelden voor alles wat niet in het configbestand staat.
    # [ordered] houdt de volgorde van de instellingen vast, zodat ze altijd
    # in deze volgorde verschijnen (een gewone hashtable heeft geen volgorde).
    $config = [ordered]@{
        OutputPath             = 'C:\InfraDoc\Output'
        SnapshotPath           = 'C:\InfraDoc\Snapshots'
        LogPath                = 'C:\InfraDoc\Logs'
        ComputerName           = @()
        SearchBase             = ''
        ThrottleLimit          = 10
        DiskFreePercentWarning = 10
        StaleLogonDays         = 90
        HideFeatures           = @()
        HidePrinters           = @()
        IgnoreAccounts         = @('Guest', 'krbtgt')
    }

    # Welk bestand inlezen?
    if ($Path) {
        # Zelf opgegeven: dan moet het bestaan.
        if (-not (Test-Path -Path $Path -PathType Leaf)) {
            throw "Configbestand niet gevonden: $Path"
        }
        $configFile = $Path
    }
    else {
        # Niet opgegeven: het standaardbestand in de map van de module.
        # $PSScriptRoot is de map Private; Split-Path -Parent gaat een map hoger.
        $configFile = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'InfraDoc.config.psd1'
        if (-not (Test-Path -Path $configFile -PathType Leaf)) {
            Write-Verbose 'Geen configbestand gevonden, de standaardwaarden worden gebruikt'
            $configFile = $null
        }
    }

    if ($configFile) {
        Write-Verbose "Configbestand inlezen: $configFile"

        try {
            # Import-PowerShellDataFile leest een .psd1 in zonder code uit te voeren.
            $fromFile = Import-PowerShellDataFile -Path $configFile -ErrorAction Stop
        }
        catch {
            throw "Configbestand ongeldig ($configFile): $($_.Exception.Message)"
        }

        foreach ($key in $fromFile.Keys) {
            # Een [ordered]-hashtable kent geen ContainsKey, wel Contains.
            if ($config.Contains($key)) {
                # Een bekende instelling: de waarde uit het bestand vervangt de standaard.
                $config[$key] = $fromFile[$key]
            }
            else {
                # Een onbekende instelling, waarschijnlijk een typfout.
                Write-Warning "Onbekende instelling '$key' in het configbestand wordt genegeerd"
            }
        }
    }

    # Controleren of de getallen geldig zijn.
    if ($config.DiskFreePercentWarning -isnot [int] -or $config.DiskFreePercentWarning -lt 1 -or $config.DiskFreePercentWarning -gt 99) {
        throw "DiskFreePercentWarning moet een geheel getal tussen 1 en 99 zijn, niet '$($config.DiskFreePercentWarning)'"
    }
    if ($config.StaleLogonDays -isnot [int] -or $config.StaleLogonDays -lt 1) {
        throw "StaleLogonDays moet een geheel getal groter dan 0 zijn, niet '$($config.StaleLogonDays)'"
    }
    if ($config.ThrottleLimit -isnot [int] -or $config.ThrottleLimit -lt 1 -or $config.ThrottleLimit -gt 64) {
        throw "ThrottleLimit moet een geheel getal tussen 1 en 64 zijn, niet '$($config.ThrottleLimit)'"
    }

    # Lijsten altijd als lijst teruggeven, ook als er maar een waarde in staat.
    foreach ($key in 'ComputerName', 'HideFeatures', 'HidePrinters', 'IgnoreAccounts') {
        $config[$key] = @($config[$key])
    }

    # Een PSCustomObject, zodat je de instellingen leest als $config.OutputPath.
    [PSCustomObject]$config
}
