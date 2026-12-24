function Get-IDocLatestSnapshot {
    <#
    .SYNOPSIS
        Leest de nieuwste snapshot uit de map met snapshots.

    .DESCRIPTION
        Interne functie (Private), gebruikt door Invoke-IDocDocumentation.
        Zoekt het nieuwste bestand InfraDoc_*.json en leest het in.
        Geeft $null terug als:
        - de map niet bestaat of leeg is (de eerste run);
        - het bestand beschadigd is (dan ook een waarschuwing).
        De documentatie gaat in die gevallen gewoon verder, zonder vergelijking.

    .PARAMETER Path
        De map met de snapshots (SnapshotPath uit het configbestand).

    .OUTPUTS
        PSCustomObject: de snapshot, of $null.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    if (-not (Test-Path -Path $Path -PathType Container)) {
        return
    }

    # Sorteren op naam en niet op LastWriteTime: de naam bevat de datum en het
    # uur van de documentatie. LastWriteTime verandert als je een bestand
    # kopieert.
    $file = Get-ChildItem -Path $Path -Filter 'InfraDoc_*.json' -File |
        Sort-Object -Property Name -Descending |
        Select-Object -First 1

    if (-not $file) {
        return
    }

    try {
        Get-Content -Path $file.FullName -Raw -Encoding UTF8 -ErrorAction Stop |
            ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        Write-Warning "De vorige snapshot $($file.Name) kan niet gelezen worden: $($_.Exception.Message) Er wordt niet vergeleken."
        # Gewoon return, niet return $null: dat zet echt een $null in de
        # uitvoer, naast de waarschuwing. Wie het resultaat opvangt, krijgt
        # met een gewone return toch $null.
        return
    }
}
