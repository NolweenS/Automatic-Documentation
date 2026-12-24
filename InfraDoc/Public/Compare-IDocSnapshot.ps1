function Compare-IDocSnapshot {
    <#
    .SYNOPSIS
        Vergelijkt twee documentaties en geeft terug wat er veranderd is.

    .DESCRIPTION
        Vergelijkt een vorige documentatie (meestal een snapshot uit JSON) met
        de huidige. Elke wijziging wordt een object met:
        Category, ComputerName, Subject, Change (Nieuw, Verwijderd of Gewijzigd),
        Property, OldValue en NewValue.

        Wat NIET vergeleken wordt:
        - waarden die bij elke run anders zijn (vrije ruimte, laatste herstart,
          laatste aanmelding, status van een printer);
        - printers die RDP doorgeeft (poort TS...): die komen en gaan met elke sessie;
        - de gegevens van een server die in een van de twee runs niet OK was.
          Anders zouden al zijn schijven en rollen als "Verwijderd" verschijnen.
          De wijziging van de status zelf wordt wel gemeld;
        - Active Directory, als de gebruikers in een van de twee runs ontbreken
          (bv. omdat de ActiveDirectory-module er niet was).

    .PARAMETER Previous
        De vorige documentatie, bv. uit Get-IDocLatestSnapshot.

    .PARAMETER Current
        De huidige documentatie, bv. uit Invoke-IDocDocumentation.

    .EXAMPLE
        $previous = Get-Content .\InfraDoc_20261222_164400.json -Raw | ConvertFrom-Json
        Compare-IDocSnapshot -Previous $previous -Current $doc

    .OUTPUTS
        PSCustomObject: een object per wijziging.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        $Previous,

        [Parameter(Mandatory)]
        $Current
    )

    # Per onderdeel:
    # - Property: de naam van de lijst in de documentatie;
    # - Key:      de eigenschappen die samen een item uniek maken;
    # - Compare:  de eigenschappen die ik vergelijk.
    # Een nieuw onderdeel vergelijken = een regel toevoegen.
    $definitions = @(
        @{ Category = 'Systeem';    Property = 'SystemInfo'; Key = @('ComputerName');            Compare = @('OS', 'CPU', 'MemoryGB') }
        @{ Category = 'Schijven';   Property = 'Disks';      Key = @('ComputerName', 'Drive');   Compare = @('Label', 'SizeGB') }
        @{ Category = 'Netwerk';    Property = 'Network';    Key = @('ComputerName', 'Adapter'); Compare = @('IPv4', 'SubnetMask', 'Gateway', 'DNSServers', 'DHCP') }
        @{ Category = 'Rollen';     Property = 'Roles';      Key = @('ComputerName', 'Name');    Compare = @() }
        @{ Category = 'Shares';     Property = 'Shares';     Key = @('ComputerName', 'Share');   Compare = @('Path', 'Access') }
        @{ Category = 'Printers';   Property = 'Printers';   Key = @('ComputerName', 'Printer'); Compare = @('Driver', 'Port', 'Shared') }
        @{ Category = 'Gebruikers'; Property = 'ADUsers';    Key = @('Name');                    Compare = @('OU', 'Enabled', 'Groups') }
        @{ Category = 'Groepen';    Property = 'ADGroups';   Key = @('Name');                    Compare = @('Members') }
    )

    # Hulpje om een wijziging te maken, zodat elk object dezelfde vorm heeft.
    $newChange = {
        param($Category, $ComputerName, $Subject, $Change, $Property, $OldValue, $NewValue)
        [PSCustomObject]@{
            Category     = $Category
            ComputerName = $ComputerName
            Subject      = $Subject
            Change       = $Change
            Property     = $Property
            OldValue     = $OldValue
            NewValue     = $NewValue
        }
    }

    # --- De servers zelf ------------------------------------------------

    $oldServers = @{}
    foreach ($server in @($Previous.Servers) | Where-Object { $null -ne $_ }) {
        $oldServers[$server.Name] = $server.Status
    }
    $newServers = @{}
    foreach ($server in @($Current.Servers) | Where-Object { $null -ne $_ }) {
        $newServers[$server.Name] = $server.Status
    }

    foreach ($name in $newServers.Keys) {
        if (-not $oldServers.ContainsKey($name)) {
            & $newChange 'Servers' $name $name 'Nieuw' '' '' $newServers[$name]
        }
        elseif ($oldServers[$name] -ne $newServers[$name]) {
            & $newChange 'Servers' $name $name 'Gewijzigd' 'Status' $oldServers[$name] $newServers[$name]
        }
    }
    foreach ($name in $oldServers.Keys) {
        if (-not $newServers.ContainsKey($name)) {
            & $newChange 'Servers' $name $name 'Verwijderd' '' $oldServers[$name] ''
        }
    }

    # Enkel servers die in beide runs OK waren, vergelijk ik in detail.
    $okBoth = @($newServers.Keys | Where-Object {
            $newServers[$_] -eq 'OK' -and $oldServers[$_] -eq 'OK'
        })

    # --- De onderdelen --------------------------------------------------

    foreach ($def in $definitions) {
        $oldItems = @($Previous.($def.Property)) | Where-Object { $null -ne $_ }
        $newItems = @($Current.($def.Property)) | Where-Object { $null -ne $_ }
        $perServer = $def.Key -contains 'ComputerName'

        # Printers met een poort TS... geeft RDP door vanaf de pc van wie
        # aangemeld is (zie Export-IDocReport). Ze komen en gaan met elke
        # RDP-sessie: geen echte wijziging, dus niet vergelijken.
        if ($def.Property -eq 'Printers') {
            $oldItems = @($oldItems | Where-Object { "$($_.Port)" -notlike 'TS*' })
            $newItems = @($newItems | Where-Object { "$($_.Port)" -notlike 'TS*' })
        }

        if ($perServer) {
            $oldItems = @($oldItems | Where-Object { $okBoth -contains $_.ComputerName })
            $newItems = @($newItems | Where-Object { $okBoth -contains $_.ComputerName })
        }
        elseif (@($oldItems).Count -eq 0 -or @($newItems).Count -eq 0) {
            # Active Directory ontbrak in een van de twee runs: niet vergelijken.
            continue
        }

        # Een opzoektabel per run: sleutel -> item.
        # De sleutel is de waarden van Key aan elkaar, bv. "FS01|C:".
        $oldTable = @{}
        foreach ($item in $oldItems) {
            $key = ($def.Key | ForEach-Object { "$($item.$_)" }) -join '|'
            $oldTable[$key] = $item
        }
        $newTable = @{}
        foreach ($item in $newItems) {
            $key = ($def.Key | ForEach-Object { "$($item.$_)" }) -join '|'
            $newTable[$key] = $item
        }

        foreach ($key in $newTable.Keys) {
            $item = $newTable[$key]
            $computer = if ($perServer) { $item.ComputerName } else { '-' }
            $subject = $item.($def.Key[-1])

            if (-not $oldTable.ContainsKey($key)) {
                & $newChange $def.Category $computer $subject 'Nieuw' '' '' ''
                continue
            }

            # Bestaat in beide runs: vergelijk eigenschap per eigenschap.
            # "$waarde" zet alles om naar tekst, zodat 3.9 en "3.9" gelijk zijn
            # (uit JSON komen getallen soms anders terug).
            $oldItem = $oldTable[$key]
            foreach ($property in $def.Compare) {
                $oldValue = "$($oldItem.$property)"
                $newValue = "$($item.$property)"
                if ($oldValue -ne $newValue) {
                    & $newChange $def.Category $computer $subject 'Gewijzigd' $property $oldValue $newValue
                }
            }
        }

        foreach ($key in $oldTable.Keys) {
            if (-not $newTable.ContainsKey($key)) {
                $item = $oldTable[$key]
                $computer = if ($perServer) { $item.ComputerName } else { '-' }
                & $newChange $def.Category $computer $item.($def.Key[-1]) 'Verwijderd' '' '' ''
            }
        }
    }
}
