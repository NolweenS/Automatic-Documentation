function Get-IDocShareInfo {
    <#
    .SYNOPSIS
        Haalt de gedeelde mappen (shares) van een of meer computers op, met hun rechten.

    .DESCRIPTION
        Geeft per share een object terug met de naam, het pad, wie welke
        rechten heeft, en of 'Everyone' toegang heeft (en met welk recht).
        Verborgen beheershares die Windows zelf aanmaakt (ADMIN$, C$, IPC$, ...)
        worden weggelaten.
        Heeft een computer geen gewone shares, dan geeft de functie voor die
        computer niets terug (geen fout).
        Voor een andere computer wordt een CIM-sessie geopend; die wordt na
        afloop altijd weer gesloten, ook bij een fout.
        Is een computer niet bereikbaar, dan geeft de functie voor die computer
        een object terug met de status 'Onbereikbaar' en gaat ze verder.

    .PARAMETER ComputerName
        De naam van een of meer computers. Standaard de lokale computer.

    .EXAMPLE
        Get-IDocShareInfo -ComputerName FS01

        Toont de shares van FS01 met hun rechten.

    .EXAMPLE
        Find-IDocServer | Get-IDocShareInfo | Where-Object EveryoneRight -match 'Full|Change'

        Zoekt op alle servers naar shares waar Everyone mag schrijven of alles mag.
        Shares waar Everyone enkel mag lezen (zoals SYSVOL en NETLOGON op een
        domeincontroller) vallen hierbuiten.

    .OUTPUTS
        PSCustomObject met ComputerName, Status, Share, Path, Description,
        Access, EveryoneAccess, EveryoneRight, ShareType en Error.

    .NOTES
        EveryoneAccess zoekt naar de accountnaam 'Everyone'. Op een Windows
        in een andere taal heet die groep anders (bv. 'Iedereen').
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

            Write-Verbose "Shares ophalen van $computer"

            $cimParams = New-IDocCimParameter -ComputerName $computer
            $session = $null

            try {
                $smbParams = @{ ErrorAction = 'Stop' }

                # De SMB-cmdlets kennen geen -ComputerName, wel -CimSession.
                # Voor een andere computer open ik dus eerst een CIM-sessie.
                if ($cimParams.ContainsKey('ComputerName')) {
                    $session = New-CimSession -ComputerName $computer -ErrorAction Stop
                    $smbParams.CimSession = $session
                }

                # Alle shares ophalen en de verborgen beheershares (Special) zelf
                # wegfilteren. Met Get-SmbShare -Special $false zou een server
                # zonder gewone shares een fout geven in plaats van een lege lijst
                # (vastgesteld op SRV01 in het lab).
                $shares = Get-SmbShare @smbParams | Where-Object { -not $_.Special }

                if (-not $shares) {
                    Write-Verbose "$computer heeft geen gewone shares"
                }

                foreach ($share in $shares) {

                    $access = Get-SmbShareAccess -Name $share.Name @smbParams

                    # Elke regel van de rechten als tekst, bv. 'LAB\GRP_HR: Allow Full'.
                    $accessText = ($access | ForEach-Object {
                            "$($_.AccountName): $($_.AccessControlType) $($_.AccessRight)"
                        }) -join '; '

                    # De regels die Everyone iets toestaan.
                    $everyoneAce = $access | Where-Object {
                        $_.AccountName -eq 'Everyone' -and "$($_.AccessControlType)" -eq 'Allow'
                    }

                    [PSCustomObject]@{
                        ComputerName   = $computer
                        Status         = 'OK'
                        Share          = $share.Name
                        Path           = $share.Path
                        Description    = $share.Description
                        Access         = $accessText
                        # [bool]: True als er minstens een regel is, anders False.
                        EveryoneAccess = [bool]$everyoneAce
                        # Welk recht Everyone heeft: Read, Change of Full.
                        # Read op SYSVOL en NETLOGON is normaal; Change of Full is een risico.
                        EveryoneRight  = ($everyoneAce | ForEach-Object { "$($_.AccessRight)" }) -join ', '
                        # FileSystemDirectory = een gewone map, PrintQueue = een gedeelde printer.
                        # De aanhalingstekens maken er gewone tekst van, makkelijk om te vergelijken.
                        ShareType      = "$($share.ShareType)"
                        Error          = $null
                    }
                }
            }
            catch {
                Write-Warning "Kon shares van $computer niet ophalen: $($_.Exception.Message)"

                [PSCustomObject]@{
                    ComputerName   = $computer
                    Status         = 'Onbereikbaar'
                    Share          = $null
                    Path           = $null
                    Description    = $null
                    Access         = $null
                    EveryoneAccess = $null
                    EveryoneRight  = $null
                    ShareType      = $null
                    Error          = $_.Exception.Message
                }
            }
            finally {
                # finally wordt ALTIJD uitgevoerd, met of zonder fout.
                # Zo blijft er nooit een open sessie hangen op de server.
                if ($session) {
                    Remove-CimSession -CimSession $session
                }
            }
        }
    }
}
