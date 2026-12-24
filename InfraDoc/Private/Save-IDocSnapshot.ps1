function Save-IDocSnapshot {
    <#
    .SYNOPSIS
        Bewaart de documentatie als snapshot in een JSON-bestand.

    .DESCRIPTION
        Interne functie (Private), gebruikt door Invoke-IDocDocumentation.
        Bewaart enkel de gegevens (servers, systeem, schijven, netwerk, rollen,
        shares, printers, gebruikers en groepen), niet de instellingen of de
        waarschuwingen. De naam van het bestand bevat de datum en het uur,
        tot op de seconde: InfraDoc_yyyyMMdd_HHmmss.json.
        Ondersteunt -WhatIf.

    .PARAMETER Documentation
        Het resultaat van Invoke-IDocDocumentation.

    .PARAMETER Path
        De map voor de snapshots (SnapshotPath uit het configbestand).

    .OUTPUTS
        System.IO.FileInfo: het snapshotbestand.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory)]
        $Documentation,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    $generated = Get-Date
    if ($Documentation.GeneratedAt) {
        $generated = [datetime]$Documentation.GeneratedAt
    }

    # [ordered]: de onderdelen komen in deze volgorde in het bestand,
    # zodat het ook voor een mens leesbaar is.
    $snapshot = [ordered]@{
        # 's' = 2026-12-24T16:52:00: een vast formaat, onafhankelijk van de taal.
        GeneratedAt = $generated.ToString('s')
    }
    $parts = 'Servers', 'SystemInfo', 'Disks', 'Network', 'Roles', 'Shares', 'Printers', 'ADUsers', 'ADGroups'
    foreach ($part in $parts) {
        $snapshot[$part] = @($Documentation.$part | Where-Object { $null -ne $_ })
    }

    $file = Join-Path -Path $Path -ChildPath ('InfraDoc_{0:yyyyMMdd_HHmmss}.json' -f $generated)

    if ($PSCmdlet.ShouldProcess($file, 'Snapshot bewaren')) {
        if (-not (Test-Path -Path $Path -PathType Container)) {
            New-Item -ItemType Directory -Path $Path -Force -ErrorAction Stop | Out-Null
        }
        # -Depth 5: zonder dit stopt ConvertTo-Json na 2 niveaus en worden de
        # objecten in de lijsten tekst zoals "@{Name=...}".
        $snapshot | ConvertTo-Json -Depth 5 | Set-Content -Path $file -Encoding UTF8 -ErrorAction Stop
        Get-Item -Path $file
    }
}
