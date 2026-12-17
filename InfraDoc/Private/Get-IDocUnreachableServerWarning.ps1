function Get-IDocUnreachableServerWarning {
    <#
    .SYNOPSIS
        Waarschuwingsregel: servers die niet bereikbaar waren.

    .DESCRIPTION
        Interne functie (Private), aangeroepen door Get-IDocWarning.
        Geeft een waarschuwing voor elke server die niet gedocumenteerd kon
        worden. Een server met de status 'Mogelijk verouderd account' meldde
        zich al lang niet meer aan bij het domein: misschien bestaat hij niet
        meer en kan het computeraccount opgeruimd worden.

    .PARAMETER Documentation
        Het resultaat van Invoke-IDocDocumentation.

    .PARAMETER Config
        De instellingen (Get-IDocConfig). Niet gebruikt door deze regel.
    #>
    # Elke regel krijgt dezelfde parameters, omdat Get-IDocWarning ze allemaal
    # op dezelfde manier aanroept (& $rule -Documentation ... -Config ...).
    # Deze regel gebruikt -Config niet, maar moet hem wel aanvaarden.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Config',
        Justification = 'Elke regel heeft dezelfde parameters, ook als ze niet allemaal gebruikt worden.')]
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        $Documentation,

        [Parameter(Mandatory)]
        $Config
    )

    foreach ($server in @($Documentation.Servers)) {

        if ($server.Status -eq 'Mogelijk verouderd account') {
            [PSCustomObject]@{
                Severity     = 'Laag'
                Category     = 'Servers'
                ComputerName = $server.Name
                Subject      = $server.Name
                Message      = "$($server.Name) is niet bereikbaar en meldde zich al lang niet meer aan bij het domein."
                Advice       = 'Controleer of de server nog bestaat; zo niet, verwijder het computeraccount uit AD.'
            }
        }
        elseif ($server.Status -ne 'OK') {
            [PSCustomObject]@{
                Severity     = 'Middel'
                Category     = 'Servers'
                ComputerName = $server.Name
                Subject      = $server.Name
                Message      = "$($server.Name) is niet bereikbaar en werd niet gedocumenteerd: $($server.Error)"
                Advice       = 'Controleer of de server aan staat en of PowerShell Remoting (WinRM) werkt.'
            }
        }
    }
}
