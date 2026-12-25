function Get-IDocRoleInfo {
    <#
    .SYNOPSIS
        Haalt de geïnstalleerde rollen en onderdelen van een of meer Windows Servers op.

    .DESCRIPTION
        Geeft per geïnstalleerde rol of onderdeel (feature) een object terug,
        bv. 'Active Directory Domain Services', 'File Server' of 'Web Server (IIS)'.
        De gegevens komen uit de CIM-klasse Win32_ServerFeature, die enkel
        bestaat op Windows Server.
        Op een gewone Windows-pc (zonder serverrollen) geeft de functie
        één object terug met de status 'Geen server'.
        Is een computer niet bereikbaar, dan is de status 'Onbereikbaar'.

    .PARAMETER ComputerName
        De naam van een of meer computers. Standaard de lokale computer.
        De computers worden een na een bevraagd.

    .PARAMETER CimSession
        Een of meer open CIM-sessies (uit New-CimSession). Alle servers worden
        in een keer bevraagd: zo werkt Invoke-IDocDocumentation.

    .EXAMPLE
        Get-IDocRoleInfo -ComputerName DC01

        Toont de rollen en onderdelen van DC01.

    .EXAMPLE
        Get-IDocRoleInfo -ComputerName FS01, SRV01 | Where-Object IsTopLevel

        Toont van FS01 en SRV01 enkel de hoofdrollen, zonder de onderdelen eronder.

    .OUTPUTS
        PSCustomObject met ComputerName, Status, FeatureId, Name, IsTopLevel en Error.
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

        $results = Invoke-IDocCimQuery -ClassName Win32_ServerFeature @target

        foreach ($result in $results) {

            $computer = $result.ComputerName

            if (-not $result.Error) {
                foreach ($feature in $result.Instances) {
                    [PSCustomObject]@{
                        ComputerName = $computer
                        Status       = 'OK'
                        FeatureId    = $feature.ID
                        Name         = $feature.Name
                        # Rollen en onderdelen vormen een boom.
                        # ParentID 0 betekent: dit staat bovenaan, het is geen
                        # onderdeel van een andere rol.
                        IsTopLevel   = ($feature.ParentID -eq 0)
                        Error        = $null
                    }
                }
            }
            else {
                # Twee soorten fouten onderscheiden, per server:
                # - 'Invalid class': de klasse bestaat niet, dus het is geen Windows Server.
                # - al het andere: de computer is niet bereikbaar.
                if ($result.Error -match 'Invalid class') {
                    Write-Verbose "$computer is geen Windows Server"
                    $status = 'Geen server'
                }
                else {
                    Write-Warning "Kon rollen van $computer niet ophalen: $($result.Error)"
                    $status = 'Onbereikbaar'
                }

                [PSCustomObject]@{
                    ComputerName = $computer
                    Status       = $status
                    FeatureId    = $null
                    Name         = $null
                    IsTopLevel   = $null
                    Error        = $result.Error
                }
            }
        }
    }
}
