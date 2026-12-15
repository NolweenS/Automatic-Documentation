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

    .EXAMPLE
        Get-IDocRoleInfo -ComputerName DC01

        Toont de rollen en onderdelen van DC01.

    .EXAMPLE
        Get-IDocRoleInfo -ComputerName FS01, SRV01 | Where-Object IsTopLevel

        Toont van FS01 en SRV01 enkel de hoofdrollen, zonder de onderdelen eronder.

    .OUTPUTS
        PSCustomObject met ComputerName, Status, FeatureId, Name, IsTopLevel en Error.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('Name')]
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName = $env:COMPUTERNAME
    )

    process {
        foreach ($computer in $ComputerName) {

            Write-Verbose "Rollen ophalen van $computer"

            $cimParams = New-IDocCimParameter -ComputerName $computer

            try {
                $features = Get-CimInstance -ClassName Win32_ServerFeature @cimParams

                foreach ($feature in $features) {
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
            catch {
                # Twee soorten fouten onderscheiden:
                # - 'Invalid class': de klasse bestaat niet, dus het is geen Windows Server.
                # - al het andere: de computer is niet bereikbaar.
                if ($_.Exception.Message -match 'Invalid class') {
                    Write-Verbose "$computer is geen Windows Server"
                    $status = 'Geen server'
                }
                else {
                    Write-Warning "Kon rollen van $computer niet ophalen: $($_.Exception.Message)"
                    $status = 'Onbereikbaar'
                }

                [PSCustomObject]@{
                    ComputerName = $computer
                    Status       = $status
                    FeatureId    = $null
                    Name         = $null
                    IsTopLevel   = $null
                    Error        = $_.Exception.Message
                }
            }
        }
    }
}
