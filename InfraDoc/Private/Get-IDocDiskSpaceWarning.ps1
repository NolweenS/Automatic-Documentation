function Get-IDocDiskSpaceWarning {
    <#
    .SYNOPSIS
        Waarschuwingsregel: schijven met te weinig vrije ruimte.

    .DESCRIPTION
        Interne functie (Private), aangeroepen door Get-IDocWarning.
        Geeft een waarschuwing voor elke schijf waarvan het percentage vrije
        ruimte lager is dan DiskFreePercentWarning uit het configbestand.
        Een volle schijf kan programma's laten crashen en back-ups en updates
        laten mislukken.

    .PARAMETER Documentation
        Het resultaat van Invoke-IDocDocumentation.

    .PARAMETER Config
        De instellingen (Get-IDocConfig).
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        $Documentation,

        [Parameter(Mandatory)]
        $Config
    )

    $limit = $Config.DiskFreePercentWarning

    # Enkel schijven met een gekend percentage (geen onbereikbare servers).
    $disks = @($Documentation.Disks) | Where-Object { $null -ne $_.FreePercent }

    foreach ($disk in $disks) {
        if ($disk.FreePercent -lt $limit) {
            [PSCustomObject]@{
                Severity     = 'Hoog'
                Category     = 'Schijfruimte'
                ComputerName = $disk.ComputerName
                Subject      = $disk.Drive
                Message      = "Schijf $($disk.Drive) heeft nog maar $($disk.FreePercent) % vrije ruimte ($($disk.FreeGB) GB van $($disk.SizeGB) GB)."
                Advice       = 'Ruim bestanden op of vergroot de schijf.'
            }
        }
    }
}
