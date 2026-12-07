#!/usr/bin/env bash
# Noklyr Companion — installateur Linux / macOS
#
# One-liner :
#   curl -fsSL https://github.com/garder500/noklyr/releases/download/companion-latest/install.sh | bash
#
# Options :
#   --dry-run           affiche le plan (OS, arch, asset, cible) sans rien télécharger
#   --no-service        n'installe pas le service utilisateur (systemd / launchd)
#   --install-dir DIR   répertoire d'installation (défaut : ~/.local/bin)
#   -h, --help          cette aide
#
# Variables d'environnement :
#   NO_KLYR_INSTALL_DIR  équivalent de --install-dir
#   NO_KLYR_RELEASE_TAG  release source (défaut : companion-latest ; épingler
#                        pour une version précise, ex. companion-v0.1.0)
#   NO_COLOR             désactive les couleurs
#
# Le binaire et SHA256SUMS sont téléchargés depuis la release flottante
# `companion-latest` (https://github.com/garder500/noklyr/releases/download/
# companion-latest/), jamais via l'API GitHub : 60 requêtes/heure non
# authentifiées, insuffisant pour un installateur public. Surtout pas
# `releases/latest` : ce dépôt publie aussi les releases du relais, et GitHub
# n'a qu'une seule « Latest » — le dernier canal publié casserait celui-ci.
#
# Le script est idempotent : relancer l'installateur met à jour le binaire et
# redémarre le service.

# Strict mode. `pipefail` est une extension bash : quand le script est pipé
# dans un shell POSIX (`curl ... | sh`, /bin/sh = dash sur Debian/Ubuntu), on
# retombe sur `set -eu` pour que le one-liner fonctionne quand même.
if [ -n "${BASH_VERSION:-}" ]; then
  set -euo pipefail
else
  set -eu
fi

REPO="garder500/noklyr"
RELEASE_TAG="${NO_KLYR_RELEASE_TAG:-companion-latest}"
RELEASE_BASE="https://github.com/${REPO}/releases/download/${RELEASE_TAG}"
BIN_NAME="noklyr-companion"
SERVICE_LABEL="app.noklyr.companion"
SYSTEMD_UNIT="noklyr-companion.service"
INSTALL_DIR="${NO_KLYR_INSTALL_DIR:-$HOME/.local/bin}"
DRY_RUN=0
NO_SERVICE=0
TMP_DIR=""

# --- sortie ---------------------------------------------------------------

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_DIM='\033[2m'; C_BLUE='\033[1;34m'; C_GREEN='\033[1;32m'
  C_YELLOW='\033[1;33m'; C_RED='\033[1;31m'; C_OFF='\033[0m'
else
  C_DIM=''; C_BLUE=''; C_GREEN=''; C_YELLOW=''; C_RED=''; C_OFF=''
fi

info() { printf '%b==>%b %s\n' "$C_BLUE" "$C_OFF" "$*"; }
ok()   { printf '%b  ✓%b %s\n' "$C_GREEN" "$C_OFF" "$*"; }
warn() { printf '%battention :%b %s\n' "$C_YELLOW" "$C_OFF" "$*" >&2; }
die()  { printf '%berreur :%b %s\n' "$C_RED" "$C_OFF" "$*" >&2; exit 1; }

usage() {
  cat <<'USAGE'
Noklyr Companion — installateur Linux / macOS

  --dry-run           affiche le plan (OS, arch, asset, cible) sans rien télécharger
  --no-service        n'installe pas le service utilisateur (systemd / launchd)
  --install-dir DIR   répertoire d'installation (défaut : ~/.local/bin)
  -h, --help          cette aide

Variables : NO_KLYR_INSTALL_DIR (équivalent de --install-dir), NO_COLOR.
USAGE
}

# --- détection ------------------------------------------------------------

detect_os() {
  case "$(uname -s)" in
    Linux*)  printf 'linux\n' ;;
    Darwin*) printf 'macos\n' ;;
    MINGW*|MSYS*|CYGWIN*) printf 'windows\n' ;;
    *)       printf 'unknown\n' ;;
  esac
}

detect_arch() {
  case "$(uname -m)" in
    x86_64|amd64|x64)    printf 'x86_64\n' ;;
    arm64|arm64e|aarch64|armv8*) printf 'aarch64\n' ;;
    *)                   printf 'unknown\n' ;;
  esac
}

# Table asset publiée par .github/workflows/companion-release.yml.
asset_for() {
  case "$1/$2" in
    linux/x86_64)   printf 'noklyr-companion-linux-x86_64\n' ;;
    linux/aarch64)  printf 'noklyr-companion-linux-aarch64\n' ;;
    macos/aarch64)  printf 'noklyr-companion-macos-arm64\n' ;;
    macos/x86_64)   printf 'noklyr-companion-macos-x86_64\n' ;;
    *)              return 1 ;;
  esac
}

service_kind() {
  case "$1" in
    linux) printf 'systemd --user\n' ;;
    macos) printf 'launchd (LaunchAgent)\n' ;;
    *)     printf 'aucun\n' ;;
  esac
}

systemd_unit_path() { printf '%s\n' "$HOME/.config/systemd/user/${SYSTEMD_UNIT}"; }
launchd_plist_path() { printf '%s\n' "$HOME/Library/LaunchAgents/${SERVICE_LABEL}.plist"; }

# --- réseau ---------------------------------------------------------------

fetch() { # fetch <url> <destination>
  _url="$1"; _dest="$2"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --proto '=https' --retry 3 --retry-delay 2 --connect-timeout 15 -o "$_dest" "$_url"
  elif command -v wget >/dev/null 2>&1; then
    wget -q --https-only -O "$_dest" "$_url"
  else
    die "curl (ou wget) est requis pour télécharger ${_url}"
  fi
}

# --- vérification ---------------------------------------------------------

sha256_of() { # sha256_of <fichier>
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | cut -d' ' -f1
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 "$1" | awk '{print $NF}'
  else
    die "aucun outil SHA-256 disponible (sha256sum, shasum ou openssl)"
  fi
}

expected_sum_for() { # expected_sum_for <asset> <fichier SHA256SUMS>
  # Format `sha256sum` : "<hash>  <nom>", avec parfois "*" devant le nom
  # (mode binaire). On tolère les deux ainsi que les espaces multiples.
  awk -v want="$1" '
    {
      name = $2
      sub(/^\*/, "", name)
      if (name == want) { print tolower($1); exit }
    }
  ' "$2"
}

# --- installation ---------------------------------------------------------

install_binary() { # install_binary <source> <destination>
  mkdir -p "$(dirname "$2")"
  # `rm` d'abord : remplacer un binaire en cours d'exécution renvoie ETXTBSY
  # sur Linux, et évite de laisser un fichier à moitié écrit.
  rm -f "$2"
  if command -v install >/dev/null 2>&1; then
    install -m 0755 "$1" "$2"
  else
    cp "$1" "$2"
    chmod 0755 "$2"
  fi
}

install_systemd_user() {
  if ! command -v systemctl >/dev/null 2>&1; then
    warn "systemctl introuvable : service utilisateur ignoré."
    warn "Démarrez le compagnon à la main : $BIN_PATH"
    return 0
  fi
  if [ "$(id -u)" -eq 0 ]; then
    warn "installateur lancé en root : pas de service --user. Créez une unité système si besoin."
    return 0
  fi

  # systemd --user a besoin du bus de session ; en SSH il est souvent absent
  # de l'environnement alors que le bus existe.
  if [ -z "${XDG_RUNTIME_DIR:-}" ] && [ -d "/run/user/$(id -u)" ]; then
    XDG_RUNTIME_DIR="/run/user/$(id -u)"; export XDG_RUNTIME_DIR
  fi
  if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -S "/run/user/$(id -u)/bus" ]; then
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"; export DBUS_SESSION_BUS_ADDRESS
  fi

  unit_dir="$HOME/.config/systemd/user"
  unit="$unit_dir/$SYSTEMD_UNIT"
  mkdir -p "$unit_dir"

  cat > "$unit" <<EOF
[Unit]
Description=Noklyr Companion (dossiers et commandes autorisés pour l'app Noklyr)
Documentation=https://github.com/${REPO}/blob/main/docs/companion-protocol.md
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart="$BIN_PATH"
Restart=on-failure
RestartSec=5
NoNewPrivileges=yes
PrivateTmp=yes

[Install]
WantedBy=default.target
EOF

  if ! systemctl --user daemon-reload >/dev/null 2>&1; then
    warn "session systemd --user indisponible (pas de bus utilisateur)."
    warn "Unité écrite dans $unit ; activez-la plus tard :"
    warn "  systemctl --user daemon-reload && systemctl --user enable --now $SYSTEMD_UNIT"
    return 0
  fi
  systemctl --user enable "$SYSTEMD_UNIT" >/dev/null 2>&1 || warn "systemctl --user enable a échoué."
  # `restart` démarre aussi une unité arrêtée : idempotent au premier passage
  # comme lors d'une mise à jour du binaire.
  if systemctl --user restart "$SYSTEMD_UNIT" >/dev/null 2>&1; then
    ok "service systemd --user actif ($SYSTEMD_UNIT)"
  else
    warn "démarrage du service impossible ; lancez : $BIN_PATH"
  fi
}

install_launchd_agent() {
  agents_dir="$HOME/Library/LaunchAgents"
  log_dir="$HOME/Library/Logs"
  plist="$agents_dir/${SERVICE_LABEL}.plist"
  mkdir -p "$agents_dir" "$log_dir"

  cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${SERVICE_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${BIN_PATH}</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <dict>
    <key>SuccessfulExit</key>
    <false/>
  </dict>
  <key>ThrottleInterval</key>
  <integer>10</integer>
  <key>StandardOutPath</key>
  <string>${log_dir}/noklyr-companion.log</string>
  <key>StandardErrorPath</key>
  <string>${log_dir}/noklyr-companion.err.log</string>
</dict>
</plist>
EOF

  # `unload` échoue si l'agent n'est pas chargé : c'est le cas nominal au
  # premier passage, donc on ignore. `load -w` est idempotent ensuite.
  launchctl unload "$plist" >/dev/null 2>&1 || true
  if launchctl load -w "$plist" >/dev/null 2>&1; then
    ok "agent launchd chargé (${SERVICE_LABEL})"
  else
    warn "chargement launchd impossible ; lancez : $BIN_PATH"
  fi
}

# --- arguments ------------------------------------------------------------

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --no-service) NO_SERVICE=1 ;;
    --install-dir)
      [ $# -ge 2 ] || die "--install-dir attend un chemin"
      INSTALL_DIR="$2"; shift
      ;;
    --install-dir=*) INSTALL_DIR="${1#*=}" ;;
    -h|--help) usage; exit 0 ;;
    *) die "argument inconnu : $1 (voir --help)" ;;
  esac
  shift
done

[ -n "$INSTALL_DIR" ] || die "répertoire d'installation vide"
# ~ n'est pas développé dans une variable : on le fait à la main.
TILDE='~'
case "$INSTALL_DIR" in
  "$TILDE")   INSTALL_DIR="$HOME" ;;
  "$TILDE"/*) INSTALL_DIR="$HOME/${INSTALL_DIR#"$TILDE"/}" ;;
  /*)         : ;;
  *)          INSTALL_DIR="$PWD/$INSTALL_DIR" ;;
esac
BIN_PATH="$INSTALL_DIR/$BIN_NAME"

OS="$(detect_os)"
ARCH="$(detect_arch)"

if ! ASSET="$(asset_for "$OS" "$ARCH")"; then
  if [ "$OS" = "windows" ]; then
    die "Windows n'est pas géré par install.sh. Utilisez install.ps1 :
  irm https://github.com/${REPO}/releases/download/companion-latest/install.ps1 | iex"
  fi
  die "aucun binaire précompilé pour ${OS}/${ARCH} (uname -s=$(uname -s), uname -m=$(uname -m)).
Plateformes publiées : linux/x86_64, linux/aarch64, macos/x86_64, macos/arm64.
Voir https://github.com/${REPO}/releases — ou compilez depuis les sources :
  cd server && cargo build --release --package ${BIN_NAME}"
fi

ASSET_URL="${RELEASE_BASE}/${ASSET}"
SUMS_URL="${RELEASE_BASE}/SHA256SUMS"

if [ "$DRY_RUN" -eq 1 ]; then
  SERVICE_DESC="$(service_kind "$OS")"
  if [ "$NO_SERVICE" -eq 1 ]; then
    SERVICE_DESC="désactivé (--no-service)"
  fi
  printf "\n%sPlan d'installation (dry-run, aucune modification)%s\n\n" "$C_DIM" "$C_OFF"
  printf '  OS détecté        : %s\n' "$OS"
  printf '  Arch détectée     : %s (uname -m = %s)\n' "$ARCH" "$(uname -m)"
  printf '  Asset             : %s\n' "$ASSET"
  printf '  Binaire           : %s\n' "$ASSET_URL"
  printf '  Sommes            : %s\n' "$SUMS_URL"
  printf '  Cible             : %s\n' "$BIN_PATH"
  printf '  Service           : %s\n' "$SERVICE_DESC"
  case "$OS" in
    linux) printf '  Unité systemd     : %s\n' "$(systemd_unit_path)" ;;
    macos) printf '  Plist launchd     : %s\n' "$(launchd_plist_path)" ;;
  esac
  printf '  Vérification      : SHA-256 contre SHA256SUMS de la même release\n'
  printf "\nRien n'a été téléchargé ni écrit. Relancez sans --dry-run pour installer.\n\n"
  exit 0
fi

# --- téléchargement + installation ---------------------------------------

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/noklyr-companion.XXXXXX")"
cleanup() { [ -z "${TMP_DIR:-}" ] || rm -rf "$TMP_DIR"; }
trap cleanup EXIT HUP INT TERM

info "Téléchargement de ${ASSET} (${OS}/${ARCH})"
if ! fetch "$ASSET_URL" "$TMP_DIR/$ASSET"; then
  die "téléchargement de ${ASSET} impossible.
Aucune release ne publie d'asset pour cette plateforme ? Vérifiez :
  https://github.com/${REPO}/releases"
fi
[ -s "$TMP_DIR/$ASSET" ] || die "fichier téléchargé vide : ${ASSET_URL}"

info "Vérification de la somme SHA-256"
fetch "$SUMS_URL" "$TMP_DIR/SHA256SUMS" \
  || die "SHA256SUMS introuvable dans la release : ${SUMS_URL}"

EXPECTED="$(expected_sum_for "$ASSET" "$TMP_DIR/SHA256SUMS")"
[ -n "$EXPECTED" ] || die "SHA256SUMS ne contient aucune entrée pour ${ASSET}."
ACTUAL="$(sha256_of "$TMP_DIR/$ASSET" | tr 'A-F' 'a-f')"
[ "$EXPECTED" = "$ACTUAL" ] || die "somme SHA-256 invalide pour ${ASSET}
  attendu : ${EXPECTED}
  obtenu  : ${ACTUAL}
Téléchargement corrompu ou interrompu : relancez l'installateur."
ok "somme SHA-256 vérifiée (${ACTUAL})"

info "Installation dans ${INSTALL_DIR}"
install_binary "$TMP_DIR/$ASSET" "$BIN_PATH"
ok "binaire installé : ${BIN_PATH}"

if [ "$NO_SERVICE" -eq 1 ]; then
  info "Service utilisateur ignoré (--no-service)"
else
  case "$OS" in
    linux) install_systemd_user ;;
    macos) install_launchd_agent ;;
  esac
fi

case ":${PATH}:" in
  *":${INSTALL_DIR}:"*) : ;;
  *)
    warn "${INSTALL_DIR} n'est pas dans PATH. Ajoutez à votre shell :"
    warn "  export PATH=\"${INSTALL_DIR}:\$PATH\""
    ;;
esac

cat <<EOF

${C_GREEN}Noklyr Companion ${C_OFF}installé.

Appairez cet ordinateur avec l'application Noklyr :
    ${BIN_PATH} pair

Puis déclarez un dossier à partager (lecture seule par défaut) :
    ${BIN_PATH} add-project ~/Code/mon-projet

Aide : ${BIN_PATH} --help
Désinstallation : supprimez ${BIN_PATH} puis le service utilisateur (unité systemd ou agent launchd).
EOF
