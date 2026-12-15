# Alle functies uit de mappen Public en Private zoeken
$public  = @(Get-ChildItem -Path "$PSScriptRoot\Public\*.ps1"  -ErrorAction SilentlyContinue)
$private = @(Get-ChildItem -Path "$PSScriptRoot\Private\*.ps1" -ErrorAction SilentlyContinue)

# Elk bestand inladen, zodat de functies erin beschikbaar worden
foreach ($file in @($public + $private)) {
    try {
        . $file.FullName
    }
    catch {
        Write-Error "Kon $($file.Name) niet laden: $_"
    }
}

# Alleen de publieke functies zichtbaar maken voor de gebruiker
Export-ModuleMember -Function $public.BaseName