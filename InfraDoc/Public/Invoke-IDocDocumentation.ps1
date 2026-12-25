function Invoke-IDocDocumentation {
    <#
    .SYNOPSIS
        Documenteert een Windows-omgeving: zoekt de servers en verzamelt alle gegevens in een keer.

    .DESCRIPTION
        Het hoofdcommando van InfraDoc. Het:
        1. leest het configbestand in;
        2. bepaalt welke servers gedocumenteerd worden: de opgegeven servers
           (-ComputerName), anders die uit het configbestand, anders automatisch
           alle servers uit Active Directory;
        3. controleert per server of hij bereikbaar is. Een onbereikbare server
           wordt overgeslagen en gemarkeerd als 'Onbereikbaar', of als
           'Mogelijk verouderd account' als hij zich al lang niet meer aanmeldde;
        4. opent een keer een CIM-sessie per bereikbare server (voor de eigen
           computer via DCOM, zodat geen WinRM nodig is) en roept alle
           collectors aan met die sessies. Elke collector bevraagt alle servers
           tegelijk, in groepjes van ThrottleLimit (configbestand). Dat is de
           keuze uit de design-test (README, "Design-test: parallel scannen").
           De sessies worden altijd gesloten, ook bij een fout;
        5. haalt de gebruikers en groepen uit Active Directory, als de
           ActiveDirectory-module beschikbaar is;
        6. zoekt de waarschuwingen;
        7. vergelijkt met de vorige snapshot (SnapshotPath uit het configbestand)
           en bewaart daarna een nieuwe snapshot. Bij de eerste run is er nog
           niets om mee te vergelijken. Lukt het bewaren niet, dan volgt een
           waarschuwing, maar de documentatie stopt niet.
        Alles komt samen in een object, dat het rapport later gebruikt.
        De stappen verschijnen in een voortgangsbalk en in het logbestand.

    .PARAMETER ComputerName
        Optioneel: enkel deze servers documenteren.

    .PARAMETER ConfigPath
        Optioneel: een ander configbestand gebruiken.

    .PARAMETER NoSnapshot
        Wel vergelijken met de vorige snapshot, maar geen nieuwe bewaren.
        Handig voor een test, zodat die de reeks snapshots niet verandert.

    .PARAMETER Credential
        Optioneel: een ander account voor de servers en Active Directory.
        Standaard het account waarmee je aangemeld bent. Het wachtwoord komt
        nooit in het logbestand of in een snapshot.

    .EXAMPLE
        Invoke-IDocDocumentation

        Zoekt alle servers in AD en documenteert ze.

    .EXAMPLE
        $doc = Invoke-IDocDocumentation -NoSnapshot
        $doc.Changes | Format-Table

        Toont wat er veranderd is sinds de vorige snapshot, zonder een nieuwe te bewaren.

    .EXAMPLE
        Invoke-IDocDocumentation -Credential (Get-Credential)

        Vraagt een gebruikersnaam en wachtwoord, en documenteert met dat account.

    .EXAMPLE
        $doc = Invoke-IDocDocumentation -ComputerName FS01, SRV01
        $doc.Disks | Format-Table

        Documenteert enkel FS01 en SRV01, en toont daarna hun schijven.

    .OUTPUTS
        PSCustomObject met GeneratedAt, Config, Servers, SystemInfo, Disks,
        Network, Roles, Shares, Printers, ADUsers, ADGroups, Warnings,
        Changes en PreviousSnapshot.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string[]]$ComputerName,

        [ValidateNotNullOrEmpty()]
        [string]$ConfigPath,

        [switch]$NoSnapshot,

        # [Credential()]: je mag ook enkel een gebruikersnaam geven, dan vraagt
        # PowerShell zelf het wachtwoord.
        [System.Management.Automation.PSCredential]
        [System.Management.Automation.Credential()]
        $Credential
    )

    # --- 1. Configbestand ----------------------------------------------------

    if ($ConfigPath) {
        $config = Get-IDocConfig -Path $ConfigPath
    }
    else {
        $config = Get-IDocConfig
    }

    $logPath = $config.LogPath
    Write-IDocLog -Message 'Documentatie gestart' -LogPath $logPath

    $activity = 'InfraDoc: documentatie'

    # -Credential enkel doorgeven als het ingevuld is (splatting). Zonder
    # -Credential gebruikt elke functie het account waarmee je aangemeld bent.
    # Het wachtwoord zelf komt nergens in het log of in het resultaat.
    $credentialParams = @{}
    if ($Credential) {
        $credentialParams.Credential = $Credential
    }

    # De sessies staan buiten try, zodat finally ze altijd kan sluiten.
    $sessions = @()

    try {
        # --- 2. Welke servers? -----------------------------------------------

        Write-Progress -Activity $activity -Status 'Servers bepalen' -PercentComplete 0

        # Info uit AD per server (voor DaysSinceLogon); blijft leeg als de
        # servers zelf opgegeven worden.
        $adServers = @{}

        if ($ComputerName) {
            $servers = $ComputerName
            Write-IDocLog -Message "Opgegeven servers: $($servers -join ', ')" -LogPath $logPath
        }
        elseif ($config.ComputerName.Count -gt 0) {
            $servers = $config.ComputerName
            Write-IDocLog -Message "Servers uit het configbestand: $($servers -join ', ')" -LogPath $logPath
        }
        else {
            $findParams = @{}
            if ($config.SearchBase) {
                $findParams.SearchBase = $config.SearchBase
            }
            $found = Find-IDocServer @findParams @credentialParams
            foreach ($server in $found) {
                $adServers[$server.Name] = $server
            }
            # Niet @($found.Name): vindt AD niets, dan is $found leeg en geeft
            # @($found.Name) een lijst met een leeg element in plaats van een
            # lege lijst. ForEach-Object geeft bij niets ook echt niets terug.
            $servers = @($found | ForEach-Object { $_.Name })

            if ($servers.Count -eq 0) {
                Write-Warning 'Geen servers gevonden in Active Directory. Controleer SearchBase in het configbestand, of geef servers zelf op met -ComputerName.'
                Write-IDocLog -Message 'Geen servers gevonden in AD' -Level WARNING -LogPath $logPath
            }
            else {
                Write-IDocLog -Message "Servers gevonden in AD: $($servers -join ', ')" -LogPath $logPath
            }
        }

        # --- 3. Bereikbaarheid -----------------------------------------------

        Write-Progress -Activity $activity -Status 'Bereikbaarheid controleren' -PercentComplete 10

        $serverStatus = foreach ($server in $servers) {

            # Voor de eigen computer is geen WinRM nodig: geen test.
            $isRemote = (New-IDocCimParameter -ComputerName $server).ContainsKey('ComputerName')

            try {
                if ($isRemote) {
                    # Met een ander account moet Test-WSMan zich aanmelden:
                    # -Authentication Default (zonder doet Test-WSMan een
                    # anonieme test, en dan mag er geen -Credential bij).
                    $wsmanParams = @{ ComputerName = $server; ErrorAction = 'Stop' }
                    if ($Credential) {
                        $wsmanParams.Credential = $Credential
                        $wsmanParams.Authentication = 'Default'
                    }
                    Test-WSMan @wsmanParams | Out-Null
                }
                $status = 'OK'
                $errorText = $null
            }
            catch {
                $errorText = $_.Exception.Message

                # Test-WSMan geeft zijn fout als XML, bv.
                # <f:WSManFault ...><f:Message>The WinRM client cannot ...</f:Message></f:WSManFault>.
                # Enkel de zin tussen <f:Message> en </f:Message> is leesbaar:
                # die hou ik over. (?s) laat . ook regeleinden meenemen.
                if ($errorText -match '(?s)<f:Message>(.*?)</f:Message>') {
                    $errorText = $Matches[1].Trim()
                }

                # Kent AD deze server, en meldde hij zich al lang niet meer aan?
                $adInfo = $adServers[$server]
                if ($adInfo -and $adInfo.DaysSinceLogon -gt $config.StaleLogonDays) {
                    $status = 'Mogelijk verouderd account'
                }
                else {
                    $status = 'Onbereikbaar'
                }
                Write-IDocLog -Message "$server is niet bereikbaar ($status): $errorText" -Level WARNING -LogPath $logPath
            }

            [PSCustomObject]@{
                Name   = $server
                Status = $status
                Error  = $errorText
            }
        }

        $reachable = @($serverStatus | Where-Object Status -eq 'OK' | Select-Object -ExpandProperty Name)

        # --- 4. Sessies openen -----------------------------------------------

        # Een keer een CIM-sessie per server, die alle collectors hergebruiken.
        # Met de sessies bevraagt een collector alle servers in een aanroep:
        # de snelste optie uit de design-test (README, "Design-test: parallel
        # scannen"), en het werkt ook in PowerShell 5.1.
        Write-Progress -Activity $activity -Status 'Verbindingen openen' -PercentComplete 15

        $remote = @($reachable | Where-Object { (New-IDocCimParameter -ComputerName $_).ContainsKey('ComputerName') })
        $local = @($reachable | Where-Object { $remote -notcontains $_ })

        # -ErrorAction Continue: lukt een sessie niet, dan gaan de andere servers
        # gewoon verder. 2>&1 stuurt de fouten mee naar de gewone uitvoer; daarna
        # scheid ik sessies en fouten op type (zoals in Invoke-IDocCimQuery).
        # -Verbose:$false: zonder dit toont New-CimSession bij -Verbose zelf
        # meldingen als "Operation '' complete.".
        $output = @()
        if ($remote.Count -gt 0) {
            $output += @(New-CimSession -ComputerName $remote @credentialParams -Verbose:$false -ErrorAction Continue 2>&1)
        }
        if ($local.Count -gt 0) {
            # De eigen computer via DCOM: dat werkt ook op een pc zonder WinRM.
            # Geen -Credential: Windows aanvaardt geen ander account voor een
            # verbinding met de computer zelf.
            $dcom = New-CimSessionOption -Protocol Dcom
            $output += @(New-CimSession -ComputerName $local -SessionOption $dcom -Verbose:$false -ErrorAction Continue 2>&1)
        }
        $sessionErrors = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
        $sessions = @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })

        # Een server zonder sessie is toch niet bereikbaar. Elke fout weet van
        # welke server ze komt (OriginInfo.PSComputerName).
        $sessionNames = @($sessions | ForEach-Object { $_.ComputerName })
        foreach ($status in @($serverStatus | Where-Object Status -eq 'OK')) {
            if ($sessionNames -notcontains $status.Name) {
                $sessionError = $sessionErrors | Where-Object { $_.OriginInfo.PSComputerName -eq $status.Name } | Select-Object -First 1
                $status.Status = 'Onbereikbaar'
                if ($sessionError) {
                    $status.Error = $sessionError.Exception.Message
                }
                else {
                    $status.Error = 'Er kon geen CIM-sessie geopend worden.'
                }
                Write-IDocLog -Message "$($status.Name) is niet bereikbaar (geen sessie): $($status.Error)" -Level WARNING -LogPath $logPath
            }
        }

        Write-IDocLog -Message "$($sessions.Count) van de $(@($servers).Count) servers bereikbaar" -LogPath $logPath

        # ThrottleLimit: hoeveel servers een collector tegelijk bevraagt.
        # Get-CimInstance heeft zelf geen -ThrottleLimit, dus ik geef de
        # sessies in groepjes van die grootte door.
        $throttle = [int]$config.ThrottleLimit
        if ($throttle -lt 1) {
            $throttle = 10
        }

        # --- 5. Collectors ---------------------------------------------------

        # Een lijst van stappen: naam voor de voortgangsbalk, naam van de
        # eigenschap in het resultaat, en de functie die aangeroepen wordt.
        $steps = @(
            @{ Status = 'Systeeminfo ophalen';  Key = 'SystemInfo'; Command = 'Get-IDocSystemInfo' }
            @{ Status = 'Schijven ophalen';     Key = 'Disks';      Command = 'Get-IDocDiskInfo' }
            @{ Status = 'Netwerk ophalen';      Key = 'Network';    Command = 'Get-IDocNetworkInfo' }
            @{ Status = 'Rollen ophalen';       Key = 'Roles';      Command = 'Get-IDocRoleInfo' }
            @{ Status = 'Shares ophalen';       Key = 'Shares';     Command = 'Get-IDocShareInfo' }
            @{ Status = 'Printers ophalen';     Key = 'Printers';   Command = 'Get-IDocPrinterInfo' }
        )

        $data = [ordered]@{}
        $stepNumber = 0

        foreach ($step in $steps) {
            $stepNumber++
            $percent = 10 + [int](70 * $stepNumber / $steps.Count)
            Write-Progress -Activity $activity -Status $step.Status -PercentComplete $percent

            # Per groepje van $throttle sessies een aanroep. Met 3 servers en
            # ThrottleLimit 10 is dat gewoon een aanroep voor alle servers.
            # & roept een functie aan waarvan de naam in een variabele staat.
            $data[$step.Key] = @(
                for ($i = 0; $i -lt $sessions.Count; $i += $throttle) {
                    $last = [Math]::Min($i + $throttle, $sessions.Count) - 1
                    & $step.Command -CimSession $sessions[$i..$last]
                }
            )
            Write-IDocLog -Message "$($step.Status): $($data[$step.Key].Count) resultaten" -LogPath $logPath
        }

        # --- 6. Active Directory ---------------------------------------------

        Write-Progress -Activity $activity -Status 'Gebruikers en groepen ophalen' -PercentComplete 90

        if (Get-Command -Name Get-ADUser -ErrorAction SilentlyContinue) {
            try {
                $data.ADUsers = @(Get-IDocADUserInfo @credentialParams)
                $data.ADGroups = @(Get-IDocADGroupInfo @credentialParams)
                Write-IDocLog -Message "AD: $($data.ADUsers.Count) gebruikers, $($data.ADGroups.Count) groepen" -LogPath $logPath
            }
            catch {
                # AD niet bereikbaar: de servers zijn al gedocumenteerd,
                # dus dit mag de hele documentatie niet stoppen.
                Write-Warning "Gebruikers en groepen konden niet opgehaald worden: $($_.Exception.Message)"
                Write-IDocLog -Message "AD mislukt: $($_.Exception.Message)" -Level WARNING -LogPath $logPath
                $data.ADUsers = @()
                $data.ADGroups = @()
            }
        }
        else {
            # Geen AD: de rest van de documentatie is nog altijd bruikbaar.
            Write-Warning 'De ActiveDirectory-module is niet beschikbaar: gebruikers en groepen worden overgeslagen.'
            Write-IDocLog -Message 'AD overgeslagen: ActiveDirectory-module niet beschikbaar' -Level WARNING -LogPath $logPath
            $data.ADUsers = @()
            $data.ADGroups = @()
        }

        # --- Resultaat -------------------------------------------------------

        $result = [PSCustomObject]@{
            GeneratedAt = Get-Date
            Config      = $config
            Servers     = @($serverStatus)
            SystemInfo  = $data.SystemInfo
            Disks       = $data.Disks
            Network     = $data.Network
            Roles       = $data.Roles
            Shares      = $data.Shares
            Printers    = $data.Printers
            ADUsers     = $data.ADUsers
            ADGroups    = $data.ADGroups
        }

        # --- 7. Waarschuwingen -----------------------------------------------

        # De waarschuwingen berekenen op de verzamelde gegevens en toevoegen aan het resultaat.
        # Add-Member voegt een eigenschap toe aan een object dat al bestaat.
        Write-Progress -Activity $activity -Status 'Waarschuwingen controleren' -PercentComplete 95
        $warnings = @(Get-IDocWarning -Documentation $result)
        $result | Add-Member -NotePropertyName Warnings -NotePropertyValue $warnings
        Write-IDocLog -Message "$($warnings.Count) waarschuwingen" -LogPath $logPath

        # --- 8. Wijzigingen sinds de vorige snapshot -------------------------

        Write-Progress -Activity $activity -Status 'Vergelijken met de vorige snapshot' -PercentComplete 98
        $snapshotPath = $config.SnapshotPath
        $previous = $null
        if ($snapshotPath) {
            $previous = Get-IDocLatestSnapshot -Path $snapshotPath
        }
        else {
            Write-Warning 'SnapshotPath is leeg in het configbestand: er wordt niet vergeleken en geen snapshot bewaard.'
            Write-IDocLog -Message 'Geen SnapshotPath: geen vergelijking, geen snapshot' -Level WARNING -LogPath $logPath
        }

        if ($previous) {
            $changes = @(Compare-IDocSnapshot -Previous $previous -Current $result)
            $previousDate = $previous.GeneratedAt
            Write-IDocLog -Message "$($changes.Count) wijzigingen sinds de snapshot van $previousDate" -LogPath $logPath
        }
        else {
            # Eerste run (of geen leesbare snapshot): niets om mee te vergelijken.
            $changes = @()
            $previousDate = $null
            Write-IDocLog -Message 'Geen vorige snapshot: niet vergeleken' -LogPath $logPath
        }
        $result | Add-Member -NotePropertyName Changes -NotePropertyValue $changes
        $result | Add-Member -NotePropertyName PreviousSnapshot -NotePropertyValue $previousDate

        # Pas na de vergelijking bewaren: anders zou de nieuwe snapshot zelf
        # de "vorige" zijn.
        if ($snapshotPath -and -not $NoSnapshot) {
            try {
                $snapshotFile = Save-IDocSnapshot -Documentation $result -Path $snapshotPath
                Write-IDocLog -Message "Snapshot bewaard: $($snapshotFile.FullName)" -LogPath $logPath
            }
            catch {
                # De documentatie is klaar; enkel de volgende vergelijking mist dit.
                Write-Warning "De snapshot kon niet bewaard worden: $($_.Exception.Message)"
                Write-IDocLog -Message "Snapshot bewaren mislukt: $($_.Exception.Message)" -Level WARNING -LogPath $logPath
            }
        }

        Write-Progress -Activity $activity -Completed
        Write-IDocLog -Message 'Documentatie klaar' -LogPath $logPath

        $result
    }
    catch {
        # Een fout die alles stopt (bv. AD niet bereikbaar): eerst loggen,
        # dan doorgeven aan de gebruiker met throw.
        Write-IDocLog -Message "Documentatie gestopt: $($_.Exception.Message)" -Level ERROR -LogPath $logPath
        Write-Progress -Activity $activity -Completed
        throw
    }
    finally {
        # finally wordt ALTIJD uitgevoerd, met of zonder fout: zo blijft er
        # nooit een open sessie hangen op een server.
        if ($sessions.Count -gt 0) {
            Remove-CimSession -CimSession $sessions -Verbose:$false -ErrorAction SilentlyContinue
            Write-IDocLog -Message "$($sessions.Count) sessies gesloten" -LogPath $logPath
        }
    }
}
