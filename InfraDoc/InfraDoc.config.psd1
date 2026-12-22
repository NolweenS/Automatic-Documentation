# Configbestand van InfraDoc
#
# Hier staan alle instellingen van de tool. Pas ze hier aan, niet in de code.
# Dit is een PowerShell-datafile (.psd1): het wordt ingelezen met
# Import-PowerShellDataFile. Daarbij wordt geen code uitgevoerd, dus het is
# veilig, en commentaar zoals deze regels is toegelaten (in JSON niet).
#
# Instellingen die hier ontbreken, krijgen hun standaardwaarde uit Get-IDocConfig.

@{
    # --- Mappen --------------------------------------------------------------

    # Waar het HTML-rapport komt.
    OutputPath   = 'C:\InfraDoc\Output'

    # Waar de JSON-snapshots voor change tracking komen.
    SnapshotPath = 'C:\InfraDoc\Snapshots'

    # Waar het logbestand komt.
    LogPath      = 'C:\InfraDoc\Logs'

    # --- Welke servers -------------------------------------------------------

    # Leeg = automatisch alle servers zoeken in Active Directory.
    # Ingevuld = enkel deze servers, bv. @('FS01', 'SRV01').
    ComputerName = @()

    # Optioneel: enkel servers zoeken in deze OU, bv. 'OU=Servers,DC=lab,DC=local'.
    SearchBase   = ''

    # Hoeveel servers tegelijk gescand worden.
    ThrottleLimit = 10

    # --- Drempelwaarden voor waarschuwingen ----------------------------------

    # Waarschuwing als een schijf minder dan dit percentage vrij heeft.
    DiskFreePercentWarning = 10

    # Waarschuwing als een account langer dan dit aantal dagen niet aangemeld is.
    StaleLogonDays = 90

    # --- Wat het rapport verbergt --------------------------------------------

    # Jokertekens zijn toegelaten in HideFeatures en HidePrinters:
    # * = eender welke tekst, bv. 'BitLocker*'.

    # Standaardonderdelen van Windows Server die een IT-partner weinig zeggen.
    HideFeatures = @(
        'Windows PowerShell'
        'Microsoft Defender Antivirus'
        '.NET Framework 4.8 Features'
        'WoW64 Support'
        'XPS Viewer'
        'System Data Archiver'
        'Wireless LAN Service'
        # Standaard geinstalleerd op servers in Azure (vastgesteld op het lab).
        'BitLocker*'
        'Enhanced Storage'
        'Windows Admin Center Setup*'
    )

    # Standaardprinters van Windows. Printers die RDP doorgeeft vanaf je
    # eigen pc (poort TS...) verbergt het rapport altijd.
    HidePrinters = @(
        'Microsoft Print to PDF*'
        'Microsoft XPS Document Writer*'
    )

    # Ingebouwde accounts die de waarschuwingen overslaan
    # (ze zijn standaard uitgeschakeld en zitten standaard in een groep).
    IgnoreAccounts = @(
        'Guest'
        'krbtgt'
    )
}
