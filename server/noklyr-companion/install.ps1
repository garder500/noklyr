<#
.SYNOPSIS
    Installateur Noklyr Companion pour Windows (PowerShell 5.1+).

.DESCRIPTION
    One-liner :
        irm https://github.com/garder500/noklyr/releases/download/companion-latest/install.ps1 | iex

    Télécharge noklyr-companion-windows-x86_64.exe et SHA256SUMS depuis la
    release flottante `companion-latest` (jamais l'API, et jamais
    `releases/latest` : le dépôt publie aussi les releases du relais, GitHub
    n'ayant qu'une seule « Latest »), vérifie la somme SHA-256, installe
    dans %LOCALAPPDATA%\Noklyr, ajoute ce dossier au PATH utilisateur (sans
    admin) et crée un raccourci de démarrage dans shell:startup.

    Aucun argument n'est obligatoire : la fonction ne dépend d'aucun fichier
    local. Options (facultatives) :
        -DryRun     affiche le plan sans réseau ni écriture
        -NoStartup  n'installe pas le raccourci de démarrage

    Idempotent : relancer met à jour le binaire et le raccourci.
#>

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest est très lent avec la barre de progression en 5.1

$Repo        = 'garder500/noklyr'
$ReleaseTag  = if ($env:NO_KLYR_RELEASE_TAG) { $env:NO_KLYR_RELEASE_TAG } else { 'companion-latest' }
$ReleaseBase = "https://github.com/$Repo/releases/download/$ReleaseTag"
$Asset       = 'noklyr-companion-windows-x86_64.exe'
$BinName     = 'noklyr-companion.exe'

# Pas de bloc param() : sous `irm ... | iex` il n'est pas garanti d'être
# interprété comme un script paramétré. $args fonctionne dans les deux cas.
$DryRun    = $false
$NoStartup = $false
foreach ($a in @($args)) {
    if (-not $a) { continue }
    switch -Regex ($a) {
        '^(--?)?dry-?run$'     { $DryRun    = $true }
        '^(--?)?no-?startup$'  { $NoStartup = $true }
        default { throw "Noklyr Companion: argument inconnu '$a' (options : -DryRun, -NoStartup)" }
    }
}

function Write-Info([string]$Message) { Write-Host "==> $Message" -ForegroundColor Cyan }
function Write-Ok([string]$Message)   { Write-Host "  OK  $Message" -ForegroundColor Green }
function Fail([string]$Message)       { throw "Noklyr Companion: $Message" }

# --- détection de l'architecture -----------------------------------------

$rawArch = $env:PROCESSOR_ARCHITECTURE
# PROCESSOR_ARCHITEW6432 est défini quand un PowerShell 32 bits tourne sur un
# OS 64 bits : c'est la vraie architecture machine.
if ($env:PROCESSOR_ARCHITEW6432) { $rawArch = $env:PROCESSOR_ARCHITEW6432 }
if (-not $rawArch) { $rawArch = 'unknown' }

switch ($rawArch.ToUpperInvariant()) {
    'AMD64' { $arch = 'x86_64' }
    'X86'   { $arch = 'x86' }
    'ARM64' { $arch = 'arm64' }
    default { $arch = $rawArch.ToLowerInvariant() }
}

if ($arch -ne 'x86_64') {
    Fail @"
aucun binaire Windows précompilé pour l'architecture '$rawArch' (normalisée : '$arch').
Seul x86_64 est publié ($Asset) ; voir https://github.com/$Repo/releases
Pour compiler depuis les sources :
    cd server; cargo build --release --package noklyr-companion
"@
}

# --- répertoire d'installation -------------------------------------------

$InstallDir = $env:NO_KLYR_INSTALL_DIR
if (-not $InstallDir) { $InstallDir = Join-Path $env:LOCALAPPDATA 'Noklyr' }
$InstallDir = [IO.Path]::GetFullPath($InstallDir)
$Dest = Join-Path $InstallDir $BinName

$AssetUrl = "$ReleaseBase/$Asset"
$SumsUrl  = "$ReleaseBase/SHA256SUMS"

if ($DryRun) {
    Write-Host ''
    Write-Host 'Plan d''installation (dry-run, aucune modification)' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host "  OS détecté        : windows"
    Write-Host "  Arch détectée     : $arch (PROCESSOR_ARCHITECTURE=$rawArch)"
    Write-Host "  Asset             : $Asset"
    Write-Host "  Binaire           : $AssetUrl"
    Write-Host "  Sommes            : $SumsUrl"
    Write-Host "  Cible             : $Dest"
    if ($NoStartup) {
        Write-Host "  Démarrage auto    : désactivé (-NoStartup)"
    } else {
        $startupDir = [Environment]::GetFolderPath('Startup')
        if (-not $startupDir) { $startupDir = 'shell:startup' }
        Write-Host "  Démarrage auto    : raccourci dans $startupDir"
    }
    Write-Host '  Vérification      : SHA-256 contre SHA256SUMS de la même release'
    Write-Host ''
    Write-Host "Rien n'a été téléchargé ni écrit. Relancez sans -DryRun pour installer."
    Write-Host ''
    return
}

# --- téléchargement -------------------------------------------------------

# TLS 1.2 explicite : Windows PowerShell 5.1 sur d'anciens Windows ne l'active
# pas par défaut, et GitHub refuse TLS 1.0/1.1.
try {
    [Net.ServicePointManager]::SecurityProtocol =
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("noklyr-companion-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

try {
    $tmpExe  = Join-Path $tmp $Asset
    $tmpSums = Join-Path $tmp 'SHA256SUMS'

    Write-Info "Téléchargement de $Asset"
    try {
        Invoke-WebRequest -UseBasicParsing -Uri $AssetUrl -OutFile $tmpExe
    } catch {
        Fail @"
téléchargement impossible depuis $AssetUrl
Aucune release companion ne publie d'asset Windows ? Vérifiez :
  https://github.com/$Repo/releases
Détail : $($_.Exception.Message)
"@
    }
    if (-not (Test-Path -LiteralPath $tmpExe) -or (Get-Item -LiteralPath $tmpExe).Length -eq 0) {
        Fail "fichier téléchargé vide : $AssetUrl"
    }

    Write-Info 'Vérification de la somme SHA-256'
    try {
        Invoke-WebRequest -UseBasicParsing -Uri $SumsUrl -OutFile $tmpSums
    } catch {
        Fail "SHA256SUMS introuvable dans la release : $SumsUrl — détail : $($_.Exception.Message)"
    }

    # Lignes au format sha256sum : "<64 hex>  <nom>" (parfois "*<nom>").
    $expected = $null
    foreach ($line in (Get-Content -LiteralPath $tmpSums)) {
        if ($line -match '^\s*([0-9A-Fa-f]{64})\s+\*?(.+?)\s*$') {
            if ($Matches[2] -eq $Asset) { $expected = $Matches[1].ToLowerInvariant(); break }
        }
    }
    if (-not $expected) { Fail "SHA256SUMS ne contient aucune entrée pour $Asset." }

    $actual = (Get-FileHash -LiteralPath $tmpExe -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $expected) {
        Fail @"
somme SHA-256 invalide pour $Asset
  attendu : $expected
  obtenu  : $actual
Téléchargement corrompu ou interrompu : relancez l'installateur.
"@
    }
    Write-Ok "somme SHA-256 vérifiée ($actual)"

    # --- installation -----------------------------------------------------

    Write-Info "Installation dans $InstallDir"
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null

    $running = Get-Process -Name 'noklyr-companion' -ErrorAction SilentlyContinue
    if ($running) {
        # Mise à jour : on arrête l'ancienne instance, sinon le fichier reste
        # verrouillé (Windows n'autorise pas le remplacement d'un exe en cours).
        Write-Info 'Arrêt du compagnon en cours d''exécution pour la mise à jour'
        $running | Stop-Process -Force
        Start-Sleep -Milliseconds 500
    }

    try {
        Copy-Item -LiteralPath $tmpExe -Destination $Dest -Force
    } catch {
        Fail @"
impossible d'écrire $Dest (le compagnon tourne peut-être encore).
Fermez-le puis relancez l'installateur. Détail : $($_.Exception.Message)
"@
    }
    Write-Ok "binaire installé : $Dest"

    # --- PATH utilisateur -------------------------------------------------
    # Lecture/écriture au niveau 'User' : aucun droit administrateur requis.
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (-not $userPath) { $userPath = '' }
    $entries = @($userPath -split ';' | Where-Object { $_ -ne '' })
    $alreadyInPath = @($entries | Where-Object { $_.TrimEnd('\') -ieq $InstallDir.TrimEnd('\') }).Count -gt 0

    if ($alreadyInPath) {
        Write-Ok "PATH utilisateur déjà configuré ($InstallDir)"
    } else {
        $newPath = (@($entries) + $InstallDir) -join ';'
        [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
        Write-Ok "PATH utilisateur mis à jour (nouveaux terminaux uniquement)"
    }
    # Pour l'affichage de fin dans la session courante.
    $env:Path = "$InstallDir;$env:Path"

    # --- démarrage automatique -------------------------------------------
    $shortcutPath = $null
    if ($NoStartup) {
        Write-Info 'Raccourci de démarrage ignoré (-NoStartup)'
    } else {
        $startupDir = [Environment]::GetFolderPath('Startup')
        try {
            if (-not $startupDir) {
                # Fallback : shell:startup = %APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup
                $startupDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'
            }
            if (-not (Test-Path -LiteralPath $startupDir)) {
                New-Item -ItemType Directory -Path $startupDir -Force | Out-Null
            }
            $shortcutPath = Join-Path $startupDir 'Noklyr Companion.lnk'

            $shell    = New-Object -ComObject WScript.Shell
            $shortcut = $shell.CreateShortcut($shortcutPath)
            $shortcut.TargetPath       = $Dest
            $shortcut.WorkingDirectory = $InstallDir
            $shortcut.WindowStyle      = 7          # 7 = minimisé (pas d'invite plein écran au logon)
            $shortcut.Description      = 'Noklyr Companion'
            $shortcut.Save()
            Write-Ok "démarrage automatique : $shortcutPath"
        } catch {
            # Le binaire est installé : on n'échoue pas pour un raccourci.
            $shortcutPath = $null
            Write-Warning "raccourci de démarrage non créé : $($_.Exception.Message)"
            Write-Warning "démarrage manuel possible via : schtasks /Create /SC ONLOGON /TN `"Noklyr Companion`" /TR `"$Dest`" /F"
        }
    }

    # --- résumé -----------------------------------------------------------
    Write-Host ''
    Write-Host 'Noklyr Companion installé.' -ForegroundColor Green
    Write-Host ''
    Write-Host "Appairez cet ordinateur avec l'application Noklyr :"
    Write-Host "    `"$Dest`" pair"
    Write-Host ''
    Write-Host 'Puis déclarez un dossier à partager (lecture seule par défaut) :'
    Write-Host "    `"$Dest`" add-project `"$env:USERPROFILE\Documents\mon-projet`""
    Write-Host ''
    Write-Host "Aide : `"$Dest`" --help"
    Write-Host "Désinstallation : supprimez $Dest, le raccourci de démarrage et l'entrée de PATH."
}
finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
