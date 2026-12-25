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
        Met -ComputerName opent de functie zelf een CIM-sessie voor een andere
        computer, en sluit ze na afloop altijd weer, ook bij een fout.
        Met -CimSession gebruikt ze de sessies die ze krijgt, en sluit ze die
        niet: wie de sessies opende, sluit ze ook.
        Is een computer niet bereikbaar, dan geeft de functie voor die computer
        een object terug met de status 'Onbereikbaar' en gaat ze verder.

    .PARAMETER ComputerName
        De naam van een of meer computers. Standaard de lokale computer.
        De computers worden een na een bevraagd.

    .PARAMETER CimSession
        Een of meer open CIM-sessies (uit New-CimSession). Alle servers worden
        in een keer bevraagd: zo werkt Invoke-IDocDocumentation.

    .EXAMPLE
        Get-IDocShareInfo -ComputerName FS01

        Toont de shares van FS01 met hun rechten.

    .EXAMPLE
        Find-IDocServer | Get-IDocShareInfo | Where-Object EveryoneRight -match 'Full|Change'

        Zoekt op alle servers naar shares waar Everyone mag schrijven of alles mag.
        Shares waar Everyone enkel mag lezen (zoals SYSVOL en NETLOGON op een
        domeincontroller) vallen hierbuiten.

    .EXAMPLE
        $sessions = New-CimSession -ComputerName FS01, SRV01
        Get-IDocShareInfo -CimSession $sessions
        $sessions | Remove-CimSession

        Bevraagt FS01 en SRV01 tegelijk, via sessies.

    .OUTPUTS
        PSCustomObject met ComputerName, Status, Share, Path, Description,
        Access, EveryoneAccess, EveryoneRight, ShareType en Error.

    .NOTES
        EveryoneAccess zoekt naar de accountnaam 'Everyone'. Op een Windows
        in een andere taal heet die groep anders (bv. 'Iedereen').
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

    begin {
        # Twee stukjes code die beide manieren van aanroepen nodig hebben.
        # In een scriptblock staan ze maar een keer in het bestand.

        # Een object per share, met de rechten. $smbParams bevat de sessie van
        # die server (of niets voor de eigen computer).
        $newShareObject = {
            param($computer, $share, $smbParams)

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

        # Een object voor een server die niet bevraagd kon worden.
        $newErrorObject = {
            param($computer, $message)

            Write-Warning "Kon shares van $computer niet ophalen: $message"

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
                Error          = $message
            }
        }
    }

    process {

        # --- Met sessies: een aanroep voor alle servers samen ---------------

        if ($PSCmdlet.ParameterSetName -eq 'CimSession') {

            Write-Verbose "Shares ophalen van $($CimSession.ComputerName -join ', ')"

            try {
                # Get-SmbShare aanvaardt zelf een lijst sessies: een aanroep voor
                # alle servers (zie de design-test in de README).
                # -ErrorAction Continue: een fout op een server stopt de andere
                # niet. 2>&1 stuurt de fouten mee naar de gewone uitvoer, daarna
                # scheid ik ze op type (zoals in Invoke-IDocCimQuery).
                $output = @(Get-SmbShare -CimSession $CimSession -Verbose:$false -ErrorAction Continue 2>&1)
                $smbErrors = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
                $allShares = @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })
            }
            catch {
                # De aanroep zelf mislukte: de fout geldt voor alle servers.
                foreach ($session in $CimSession) {
                    & $newErrorObject $session.ComputerName $_.Exception.Message
                }
                return
            }

            foreach ($session in $CimSession) {
                $name = $session.ComputerName

                # Elke fout weet van welke server ze komt (OriginInfo).
                $serverError = $smbErrors | Where-Object { $_.OriginInfo.PSComputerName -eq $name } | Select-Object -First 1
                if ($serverError) {
                    & $newErrorObject $name $serverError.Exception.Message
                    continue
                }

                try {
                    # De rechten vraag ik per share op, met de sessie van die server.
                    $smbParams = @{ CimSession = $session; ErrorAction = 'Stop'; Verbose = $false }

                    # Elk resultaat weet van welke server het komt (PSComputerName).
                    # De verborgen beheershares (Special) filter ik zelf weg.
                    $shares = $allShares | Where-Object { $_.PSComputerName -eq $name -and -not $_.Special }

                    if (-not $shares) {
                        Write-Verbose "$name heeft geen gewone shares"
                    }
                    foreach ($share in $shares) {
                        & $newShareObject $name $share $smbParams
                    }
                }
                catch {
                    & $newErrorObject $name $_.Exception.Message
                }
            }
            return
        }

        # --- Met computernamen: een na een, met een eigen sessie ------------

        foreach ($computer in $ComputerName) {

            Write-Verbose "Shares ophalen van $computer"

            $cimParams = New-IDocCimParameter -ComputerName $computer
            $session = $null

            try {
                $smbParams = @{ ErrorAction = 'Stop'; Verbose = $false }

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
                    & $newShareObject $computer $share $smbParams
                }
            }
            catch {
                & $newErrorObject $computer $_.Exception.Message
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
