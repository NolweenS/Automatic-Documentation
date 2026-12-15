<#
.SYNOPSIS
    Maakt testdata aan in het InfraDoc-lab.

.DESCRIPTION
    Dit script vult de labomgeving met realistische testdata:
    - een OU en een groep per afdeling
    - testgebruikers, elk in de groep van hun afdeling
    - een share per afdeling op FS01
    Het bouwt ook bewust twee fouten in, zodat de waarschuwingen
    van InfraDoc later getest kunnen worden:
    - een uitgeschakeld account dat nog in een groep zit
    - een share waar "Everyone" volledige toegang heeft

.NOTES
    Uitvoeren op DC01 als LAB\autoProject, in PowerShell als administrator.
    Vereist: de rol File Server op FS01 en een dataschijf F: op FS01.

.EXAMPLE
    C:\Lab\New-LabTestData.ps1
#>

# ---------------------------------------------------------------
# Instellingen
# ---------------------------------------------------------------

# De plek in Active Directory waar alles komt.
# 'DC=lab,DC=local' is de schrijfwijze van het domein lab.local
# als "distinguished name".
$domein = 'DC=lab,DC=local'

# De afdelingen. Voor elke afdeling maakt het script een OU,
# een groep en een share aan.
$afdelingen = 'Boekhouding', 'HR', 'IT'

# De map op FS01 waar de shares komen (de dataschijf F:).
$shareMap = 'F:\Shares'

# Het wachtwoord voor alle testgebruikers.
# -AsSecureString zorgt ervoor dat het niet leesbaar op het scherm
# verschijnt en veilig in het geheugen bewaard wordt.
$wachtwoord = Read-Host -AsSecureString 'Wachtwoord voor de testgebruikers'

# ---------------------------------------------------------------
# 1. Een OU en een groep per afdeling
# ---------------------------------------------------------------

foreach ($afdeling in $afdelingen) {

    # Een OU (organizational unit) is een map in Active Directory.
    # -ProtectedFromAccidentalDeletion $false laat toe om de OU later
    # te verwijderen als ik het lab opnieuw wil opbouwen.
    New-ADOrganizationalUnit -Name $afdeling -Path $domein -ProtectedFromAccidentalDeletion $false

    # Een groep per afdeling, in de OU van die afdeling.
    # Tussen dubbele aanhalingstekens vult PowerShell de variabele in,
    # dus "GRP_$afdeling" wordt bv. GRP_HR.
    # -GroupScope Global is het gebruikelijke type voor groepen
    # met gebruikers uit hetzelfde domein.
    New-ADGroup -Name "GRP_$afdeling" -GroupScope Global -Path "OU=$afdeling,$domein"

    Write-Host "OU en groep aangemaakt voor $afdeling"
}

# ---------------------------------------------------------------
# 2. Testgebruikers
# ---------------------------------------------------------------

# Een lijst (@( ... )) van hashtables (@{ ... }).
# Elke hashtable is één gebruiker met een naam en een afdeling.
$gebruikers = @(
    @{ Naam = 'an.peeters';   Afdeling = 'Boekhouding' }
    @{ Naam = 'tom.janssens'; Afdeling = 'Boekhouding' }
    @{ Naam = 'lisa.maes';    Afdeling = 'HR' }
    @{ Naam = 'jan.willems';  Afdeling = 'HR' }
    @{ Naam = 'sara.claes';   Afdeling = 'IT' }
)

foreach ($g in $gebruikers) {

    # De gebruiker aanmaken in de OU van zijn afdeling.
    # $g.Naam haalt de naam uit de hashtable.
    # "$($g.Naam)@lab.local": met $( ) vul je een eigenschap in een
    # tekst in. Zonder de haakjes zou PowerShell enkel $g invullen.
    # De backtick (`) op het einde van een regel betekent dat het
    # commando doorloopt op de volgende regel.
    New-ADUser -Name $g.Naam -SamAccountName $g.Naam `
        -UserPrincipalName "$($g.Naam)@lab.local" `
        -Path "OU=$($g.Afdeling),$domein" `
        -AccountPassword $wachtwoord -Enabled $true

    # De gebruiker toevoegen aan de groep van zijn afdeling.
    Add-ADGroupMember -Identity "GRP_$($g.Afdeling)" -Members $g.Naam

    Write-Host "Gebruiker $($g.Naam) aangemaakt in $($g.Afdeling)"
}

# ---------------------------------------------------------------
# 3. Bewuste fout: een uitgeschakeld account dat nog in een groep zit
# ---------------------------------------------------------------

# jan.willems is "vertrokken": zijn account wordt uitgeschakeld,
# maar hij blijft lid van GRP_HR. InfraDoc moet dit later melden.
Disable-ADAccount -Identity 'jan.willems'
Write-Host 'Account jan.willems uitgeschakeld (bewuste fout)'

# ---------------------------------------------------------------
# 4. Shares op FS01
# ---------------------------------------------------------------

# Invoke-Command voert het blok tussen { } uit op FS01,
# terwijl het script zelf op DC01 draait.
Invoke-Command -ComputerName FS01 -ScriptBlock {

    # Variabelen van DC01 bestaan niet op FS01.
    # Met $using: geef ik ze mee naar de andere server.
    foreach ($afdeling in $using:afdelingen) {

        $pad = "$using:shareMap\$afdeling"

        # De map aanmaken. -Force maakt ook de bovenliggende map aan
        # en geeft geen fout als de map al bestaat.
        # | Out-Null verbergt de uitvoer, die ik niet nodig heb.
        New-Item -ItemType Directory -Path $pad -Force | Out-Null

        # De map delen op het netwerk. Enkel de groep van de afdeling
        # krijgt volledige toegang.
        New-SmbShare -Name $afdeling -Path $pad -FullAccess "LAB\GRP_$afdeling" | Out-Null

        Write-Host "Share $afdeling aangemaakt op FS01"
    }

    # Bewuste fout: een share waar iedereen (Everyone) alles mag.
    # InfraDoc moet dit later als beveiligingsrisico melden.
    $publiek = "$using:shareMap\Publiek"
    New-Item -ItemType Directory -Path $publiek -Force | Out-Null
    New-SmbShare -Name 'Publiek' -Path $publiek -FullAccess 'Everyone' | Out-Null
    Write-Host 'Share Publiek aangemaakt met Everyone-rechten (bewuste fout)'
}

Write-Host 'Testdata klaar.'