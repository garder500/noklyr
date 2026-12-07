#!/usr/bin/env bash
# Noklyr Relay — installateur idempotent (dépôt local ou `curl | bash` via SSH)
#
# Usage (depuis le dépôt) :
#   sudo ./server/noklyr-relay/deploy/install.sh
#
# Usage (distant via release GitHub / SSH depuis l'app) :
#   curl -fsSL https://github.com/garder500/noklyr/releases/download/relay-latest/install-relay.sh \
#     | sudo bash -s -- --from-release --bind 0.0.0.0:8099 --public-url http://1.2.3.4:8099
#
# Options :
#   --dry-run           affiche le plan sans rien compiler, télécharger ni écrire
#   --from-release      télécharge le binaire Linux précompilé + vérifie RELAY_SHA256SUMS
#   --tag TAG           tag de release GitHub (ex. relay-v0.2.0 ; défaut : relay-latest)
#   --binary PATH       installe un binaire déjà compilé
#   --no-build          réutilise server/target/release/noklyr-relay sans recompiler
#   --bind ADDR         écrit RELAY_BIND=ADDR dans relay.env (défaut initial : 127.0.0.1:8099)
#   --public-url URL    écrit RELAY_PUBLIC_BASE_URL=URL dans relay.env
#   --user-mode         installe en mode utilisateur (~/.local/bin + systemd --user)
#   --bin-dir DIR       répertoire du binaire (défaut : /usr/local/bin)
#   --etc-dir DIR       répertoire de configuration (défaut : /etc/noklyr-relay)
#   --unit-dir DIR      répertoire des unités systemd (défaut : /etc/systemd/system)
#   --no-systemd        installe les fichiers sans appeler systemctl
#   -h, --help          affiche cette aide

set -euo pipefail

REPO="garder500/noklyr"
# Canal flottant du relais. Ne PAS revenir à `releases/latest` : le dépôt publie
# aussi les releases du compagnon, et GitHub n'a qu'une seule « Latest » — le
# dernier canal publié casserait l'autre installateur.
RELEASE_CHANNEL="relay-latest"
BIN_NAME="noklyr-relay"
UNIT_NAME="noklyr-relay.service"

# Compatible exécution via pipe (`curl | bash`) où BASH_SOURCE[0] est vide.
SELF_PATH="${BASH_SOURCE[0]:-}"
SCRIPT_DIR=""
RELAY_DIR=""
SERVER_DIR=""
if [ -n "$SELF_PATH" ] && [ -f "$SELF_PATH" ]; then
  SCRIPT_DIR="$(cd -- "$(dirname -- "$SELF_PATH")" && pwd)"
  RELAY_DIR="$(cd -- "${SCRIPT_DIR}/.." 2>/dev/null && pwd || true)"
  SERVER_DIR="$(cd -- "${RELAY_DIR}/.." 2>/dev/null && pwd || true)"
fi

BIN_DIR="/usr/local/bin"
ETC_DIR="/etc/noklyr-relay"
UNIT_DIR="/etc/systemd/system"
CUSTOM_DIRS=0
USER_MODE=0
FROM_RELEASE=0
RELEASE_TAG="$RELEASE_CHANNEL"
BINARY_PATH=""
NO_BUILD=0
NO_SYSTEMD=0
DRY_RUN=0
BIND_ADDR=""
HAS_BIND=0
PUBLIC_URL=""
HAS_PUBLIC_URL=0
TMP_DIR=""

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

cleanup() { [ -z "${TMP_DIR:-}" ] || rm -rf "$TMP_DIR"; }
trap cleanup EXIT HUP INT TERM

usage() {
  cat <<'USAGE'
Noklyr Relay — installateur idempotent

Options :
  --dry-run           affiche le plan sans rien compiler, télécharger ni écrire
  --from-release      télécharge le binaire Linux précompilé + vérifie RELAY_SHA256SUMS
  --tag TAG           tag de release GitHub (ex. relay-v0.1.0 ; défaut : latest)
  --binary PATH       installe un binaire déjà compilé
  --no-build          réutilise server/target/release/noklyr-relay sans recompiler
  --bind ADDR         écrit RELAY_BIND=ADDR dans relay.env
  --public-url URL    écrit RELAY_PUBLIC_BASE_URL=URL dans relay.env
  --user-mode         installe en mode utilisateur (~/.local/bin + systemd --user)
  --bin-dir DIR       répertoire du binaire (défaut : /usr/local/bin)
  --etc-dir DIR       répertoire de configuration (défaut : /etc/noklyr-relay)
  --unit-dir DIR      répertoire des unités systemd (défaut : /etc/systemd/system)
  --no-systemd        installe les fichiers sans appeler systemctl
  -h, --help          affiche cette aide
USAGE
}

detect_os() {
  case "$(uname -s)" in
    Linux*) printf 'linux\n' ;;
    *)      printf 'unsupported\n' ;;
  esac
}

detect_arch() {
  case "$(uname -m)" in
    x86_64|amd64|x64)            printf 'x86_64\n' ;;
    arm64|arm64e|aarch64|armv8*) printf 'aarch64\n' ;;
    *)                           printf 'unknown\n' ;;
  esac
}

asset_for() {
  case "$1/$2" in
    linux/x86_64)  printf 'noklyr-relay-linux-x86_64\n' ;;
    linux/aarch64) printf 'noklyr-relay-linux-aarch64\n' ;;
    *)             return 1 ;;
  esac
}

fetch() {
  _url="$1"; _dest="$2"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --proto '=https' --retry 3 --retry-delay 2 --connect-timeout 15 -o "$_dest" "$_url"
  elif command -v wget >/dev/null 2>&1; then
    wget -q --https-only -O "$_dest" "$_url"
  else
    die "curl (ou wget) est requis pour télécharger ${_url}"
  fi
}

sha256_of() {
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

expected_sum_for() {
  awk -v want="$1" '
    {
      name = $2
      sub(/^\*/, "", name)
      if (name == want) { print tolower($1); exit }
    }
  ' "$2"
}

upsert_env_key() { # upsert_env_key <file> <key> <value>
  _file="$1"; _key="$2"; _val="$3"
  _tmp="${_file}.tmp.$$"
  awk -v k="$_key" -v v="$_val" '
    BEGIN { done = 0 }
    $0 ~ ("^[[:space:]]*" k "=") {
      if (!done) { print k "=" v; done = 1 }
      next
    }
    { print }
    END {
      if (!done) print k "=" v
    }
  ' "$_file" > "$_tmp"
  mv -f "$_tmp" "$_file"
}

write_default_env() {
  cat <<'EOF'
# Configuration de noklyr-relay (/etc/noklyr-relay/relay.env)
RELAY_BIND=127.0.0.1:8099
RELAY_PUBLIC_BASE_URL=https://relay.example.com
RELAY_MAX_ROOMS=20
RELAY_MAX_GUESTS=8
RELAY_CREATIONS_PER_MINUTE=5
RELAY_MAX_PAGE_BYTES=2097152
RELAY_MAX_FRAME_BYTES=65536
RELAY_HOST_GRACE_SECS=30
RELAY_IDLE_TTL_SECS=7200
EOF
}

write_system_unit() {
  cat <<'EOF'
[Unit]
Description=Noklyr Relay (relais public pour Mini-Tools multijoueur)
Documentation=https://github.com/garder500/noklyr/blob/main/docs/relay-protocol.md
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/bin/noklyr-relay
EnvironmentFile=-/etc/noklyr-relay/relay.env
Restart=on-failure
RestartSec=3

DynamicUser=yes
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectControlGroups=yes
RestrictAddressFamilies=AF_INET AF_INET6
RestrictNamespaces=yes
LockPersonality=yes
MemoryDenyWriteExecute=yes
CapabilityBoundingSet=
AmbientCapabilities=
SystemCallFilter=@system-service
SystemCallArchitectures=native
MemoryMax=128M
TasksMax=128
LimitNOFILE=4096

[Install]
WantedBy=multi-user.target
EOF
}

write_user_unit() {
  cat <<EOF
[Unit]
Description=Noklyr Relay (relais public pour Mini-Tools multijoueur)
Documentation=https://github.com/garder500/noklyr/blob/main/docs/relay-protocol.md
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=${TARGET_BIN}
EnvironmentFile=-${TARGET_ENV}
Restart=on-failure
RestartSec=3
NoNewPrivileges=yes
PrivateTmp=yes
MemoryMax=128M

[Install]
WantedBy=default.target
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --from-release) FROM_RELEASE=1 ;;
    --user-mode) USER_MODE=1 ;;
    --no-build) NO_BUILD=1 ;;
    --no-systemd) NO_SYSTEMD=1 ;;
    --tag)
      [ $# -ge 2 ] || die "--tag attend un nom de tag"
      RELEASE_TAG="$2"; shift
      ;;
    --tag=*) RELEASE_TAG="${1#*=}" ;;
    --binary)
      [ $# -ge 2 ] || die "--binary attend un chemin"
      BINARY_PATH="$2"; shift
      ;;
    --binary=*) BINARY_PATH="${1#*=}" ;;
    --bind)
      [ $# -ge 2 ] || die "--bind attend une adresse"
      BIND_ADDR="$2"; HAS_BIND=1; shift
      ;;
    --bind=*) BIND_ADDR="${1#*=}"; HAS_BIND=1 ;;
    --public-url)
      [ $# -ge 2 ] || die "--public-url attend une URL"
      PUBLIC_URL="$2"; HAS_PUBLIC_URL=1; shift
      ;;
    --public-url=*) PUBLIC_URL="${1#*=}"; HAS_PUBLIC_URL=1 ;;
    --bin-dir)
      [ $# -ge 2 ] || die "--bin-dir attend un répertoire"
      BIN_DIR="$2"; CUSTOM_DIRS=1; shift
      ;;
    --bin-dir=*) BIN_DIR="${1#*=}"; CUSTOM_DIRS=1 ;;
    --etc-dir)
      [ $# -ge 2 ] || die "--etc-dir attend un répertoire"
      ETC_DIR="$2"; CUSTOM_DIRS=1; shift
      ;;
    --etc-dir=*) ETC_DIR="${1#*=}"; CUSTOM_DIRS=1 ;;
    --unit-dir)
      [ $# -ge 2 ] || die "--unit-dir attend un répertoire"
      UNIT_DIR="$2"; CUSTOM_DIRS=1; shift
      ;;
    --unit-dir=*) UNIT_DIR="${1#*=}"; CUSTOM_DIRS=1 ;;
    -h|--help) usage; exit 0 ;;
    *) die "argument inconnu : $1 (voir --help)" ;;
  esac
  shift
done

# Bascule automatique en mode utilisateur si lancé sans root ni chemins custom.
if [ "$USER_MODE" -eq 0 ] && [ "$CUSTOM_DIRS" -eq 0 ] && [ "$NO_SYSTEMD" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
  USER_MODE=1
fi

if [ "$USER_MODE" -eq 1 ] && [ "$CUSTOM_DIRS" -eq 0 ]; then
  BIN_DIR="${HOME}/.local/bin"
  ETC_DIR="${HOME}/.config/noklyr-relay"
  UNIT_DIR="${HOME}/.config/systemd/user"
fi

[ -n "$BIN_DIR" ] || die "--bin-dir vide"
[ -n "$ETC_DIR" ] || die "--etc-dir vide"
[ -n "$UNIT_DIR" ] || die "--unit-dir vide"

TARGET_BIN="${BIN_DIR%/}/${BIN_NAME}"
TARGET_ENV="${ETC_DIR%/}/relay.env"
TARGET_UNIT="${UNIT_DIR%/}/${UNIT_NAME}"
ENV_TEMPLATE="${SCRIPT_DIR:+$SCRIPT_DIR/.env.example}"
UNIT_TEMPLATE="${SCRIPT_DIR:+$SCRIPT_DIR/$UNIT_NAME}"

HAS_REPO=0
if [ -n "$SERVER_DIR" ] && [ -f "${SERVER_DIR}/Cargo.toml" ] && [ -d "${SERVER_DIR}/noklyr-relay" ]; then
  HAS_REPO=1
fi

if [ -n "$BINARY_PATH" ]; then
  BUILD_MODE="binaire fourni (${BINARY_PATH})"
elif [ "$FROM_RELEASE" -eq 1 ] || [ "$HAS_REPO" -eq 0 ]; then
  FROM_RELEASE=1
  OS="$(detect_os)"
  ARCH="$(detect_arch)"
  if ! ASSET="$(asset_for "$OS" "$ARCH")"; then
    die "aucun binaire release pour ${OS}/${ARCH} (attendu linux/x86_64 ou linux/aarch64)"
  fi
  RELEASE_BASE="https://github.com/${REPO}/releases/download/${RELEASE_TAG}"
  BUILD_MODE="release GitHub (${RELEASE_BASE}/${ASSET})"
elif [ "$NO_BUILD" -eq 1 ]; then
  BINARY_PATH="${SERVER_DIR}/target/release/${BIN_NAME}"
  BUILD_MODE="binaire existant (--no-build : ${BINARY_PATH})"
else
  BINARY_PATH="${SERVER_DIR}/target/release/${BIN_NAME}"
  BUILD_MODE="cargo build --release --package ${BIN_NAME}"
fi

if [ "$DRY_RUN" -eq 1 ]; then
  printf "\n%bPlan d'installation de noklyr-relay (dry-run)%b\n\n" "$C_DIM" "$C_OFF"
  printf '  Mode              : %s\n' "$([ "$USER_MODE" -eq 1 ] && echo 'utilisateur (systemd --user)' || echo 'système (root / DynamicUser)')"
  printf '  Source binaire    : %s\n' "$BUILD_MODE"
  printf '  Binaire cible     : %s\n' "$TARGET_BIN"
  printf '  Configuration     : %s\n' "$TARGET_ENV"
  [ "$HAS_BIND" -eq 1 ] && printf '  RELAY_BIND        : %s\n' "$BIND_ADDR"
  [ "$HAS_PUBLIC_URL" -eq 1 ] && printf '  RELAY_PUBLIC_BASE : %s\n' "$PUBLIC_URL"
  printf '  Unité systemd     : %s\n' "$TARGET_UNIT"
  printf '  Systemd           : %s\n' "$([ "$NO_SYSTEMD" -eq 1 ] && echo 'ignoré (--no-systemd)' || echo 'daemon-reload + enable + restart')"
  printf "\nRien n'a été compilé, téléchargé ni écrit. Relancez sans --dry-run pour installer.\n\n"
  exit 0
fi

if [ "$NO_SYSTEMD" -eq 0 ] && [ "$USER_MODE" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
  die "les droits root sont requis pour le mode système (relancez avec sudo, --user-mode ou --no-systemd)"
fi

for dir in "$BIN_DIR" "$ETC_DIR" "$UNIT_DIR"; do
  parent="$dir"
  while [ ! -d "$parent" ] && [ "$parent" != "/" ]; do
    parent="$(dirname -- "$parent")"
  done
  [ -w "$parent" ] || die "répertoire non inscriptible : ${dir}"
done

if [ "$FROM_RELEASE" -eq 1 ]; then
  TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/noklyr-relay.XXXXXX")"
  ASSET_URL="${RELEASE_BASE}/${ASSET}"
  SUMS_URL="${RELEASE_BASE}/RELAY_SHA256SUMS"
  info "Téléchargement de ${ASSET}"
  fetch "$ASSET_URL" "${TMP_DIR}/${ASSET}" || die "impossible de télécharger ${ASSET_URL}"
  [ -s "${TMP_DIR}/${ASSET}" ] || die "binaire téléchargé vide : ${ASSET_URL}"
  info "Vérification SHA-256"
  fetch "$SUMS_URL" "${TMP_DIR}/RELAY_SHA256SUMS" || die "RELAY_SHA256SUMS introuvable : ${SUMS_URL}"
  EXPECTED="$(expected_sum_for "$ASSET" "${TMP_DIR}/RELAY_SHA256SUMS")"
  [ -n "$EXPECTED" ] || die "aucune somme pour ${ASSET} dans RELAY_SHA256SUMS"
  ACTUAL="$(sha256_of "${TMP_DIR}/${ASSET}" | tr 'A-F' 'a-f')"
  [ "$EXPECTED" = "$ACTUAL" ] || die "somme SHA-256 invalide (attendu ${EXPECTED}, obtenu ${ACTUAL})"
  ok "somme SHA-256 vérifiée"
  BINARY_PATH="${TMP_DIR}/${ASSET}"
elif [ -z "$BINARY_PATH" ] || ([ "$NO_BUILD" -eq 0 ] && [[ "$BUILD_MODE" == cargo* ]]); then
  command -v cargo >/dev/null 2>&1 || die "cargo est requis pour compiler ${BIN_NAME} (ou passez --from-release / --binary)"
  info "Compilation release de ${BIN_NAME}"
  (cd "$SERVER_DIR" && cargo build --release --package "$BIN_NAME")
fi

[ -f "$BINARY_PATH" ] || die "binaire introuvable : ${BINARY_PATH}"

info "Installation du binaire dans ${TARGET_BIN}"
mkdir -p "$BIN_DIR"
TMP_BIN="${TARGET_BIN}.new.$$"
install -m 0755 "$BINARY_PATH" "$TMP_BIN"
mv -f "$TMP_BIN" "$TARGET_BIN"
ok "binaire installé : ${TARGET_BIN}"

info "Configuration dans ${ETC_DIR}"
mkdir -p "$ETC_DIR"
chmod 0755 "$ETC_DIR"
if [ -f "$TARGET_ENV" ]; then
  ok "configuration existante préservée : ${TARGET_ENV}"
  if grep -q '^RELAY_MAX_PAGE_BYTES=524288$' "$TARGET_ENV" 2>/dev/null; then
    upsert_env_key "$TARGET_ENV" "RELAY_MAX_PAGE_BYTES" "2097152"
    ok "RELAY_MAX_PAGE_BYTES relevé à 2097152 (2 Mio)"
  fi
else
  if [ -n "$ENV_TEMPLATE" ] && [ -f "$ENV_TEMPLATE" ]; then
    install -m 0644 "$ENV_TEMPLATE" "$TARGET_ENV"
  else
    write_default_env > "$TARGET_ENV"
    chmod 0644 "$TARGET_ENV"
  fi
  ok "configuration initialisée : ${TARGET_ENV}"
fi

if [ "$HAS_BIND" -eq 1 ]; then
  upsert_env_key "$TARGET_ENV" "RELAY_BIND" "$BIND_ADDR"
  ok "RELAY_BIND=${BIND_ADDR}"
fi
if [ "$HAS_PUBLIC_URL" -eq 1 ]; then
  upsert_env_key "$TARGET_ENV" "RELAY_PUBLIC_BASE_URL" "$PUBLIC_URL"
  ok "RELAY_PUBLIC_BASE_URL=${PUBLIC_URL}"
fi

info "Installation de l'unité systemd dans ${TARGET_UNIT}"
mkdir -p "$UNIT_DIR"
if [ "$USER_MODE" -eq 1 ]; then
  write_user_unit > "${TARGET_UNIT}.new.$$"
elif [ -n "$UNIT_TEMPLATE" ] && [ -f "$UNIT_TEMPLATE" ]; then
  sed \
    -e "s|^ExecStart=.*|ExecStart=${TARGET_BIN}|" \
    -e "s|^EnvironmentFile=.*|EnvironmentFile=-${TARGET_ENV}|" \
    "$UNIT_TEMPLATE" > "${TARGET_UNIT}.new.$$"
else
  write_system_unit | sed \
    -e "s|^ExecStart=.*|ExecStart=${TARGET_BIN}|" \
    -e "s|^EnvironmentFile=.*|EnvironmentFile=-${TARGET_ENV}|" \
    > "${TARGET_UNIT}.new.$$"
fi
chmod 0644 "${TARGET_UNIT}.new.$$"
mv -f "${TARGET_UNIT}.new.$$" "$TARGET_UNIT"
ok "unité écrite : ${TARGET_UNIT}"

if [ "$NO_SYSTEMD" -eq 1 ]; then
  info "Systemd ignoré (--no-systemd)"
  exit 0
fi

command -v systemctl >/dev/null 2>&1 || die "systemctl introuvable"
if [ "$USER_MODE" -eq 1 ]; then
  if [ -z "${XDG_RUNTIME_DIR:-}" ] && [ -d "/run/user/$(id -u)" ]; then
    XDG_RUNTIME_DIR="/run/user/$(id -u)"; export XDG_RUNTIME_DIR
  fi
  if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -S "/run/user/$(id -u)/bus" ]; then
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"; export DBUS_SESSION_BUS_ADDRESS
  fi
  systemctl --user daemon-reload
  systemctl --user enable "$UNIT_NAME" >/dev/null
  systemctl --user restart "$UNIT_NAME"
  if command -v loginctl >/dev/null 2>&1; then
    loginctl enable-linger "$(id -un)" >/dev/null 2>&1 || true
  fi
  ok "service systemd --user actif (${UNIT_NAME})"
else
  info "Activation et redémarrage de ${UNIT_NAME}"
  systemctl daemon-reload
  systemctl enable "$UNIT_NAME" >/dev/null
  systemctl restart "$UNIT_NAME"
  ok "service ${UNIT_NAME} actif"
fi

if command -v curl >/dev/null 2>&1; then
  bind_val="$(awk -F= '/^[[:space:]]*RELAY_BIND=/{sub(/^[[:space:]]*/,"",$2); print $2; exit}' "$TARGET_ENV" 2>/dev/null || true)"
  port_val="$(awk -F= '/^[[:space:]]*RELAY_PORT=/{sub(/^[[:space:]]*/,"",$2); print $2; exit}' "$TARGET_ENV" 2>/dev/null || true)"
  health_host="${bind_val:-127.0.0.1:8099}"
  case "$health_host" in
    0.0.0.0:*) health_host="127.0.0.1:${health_host#0.0.0.0:}" ;;
    0.0.0.0)   health_host="127.0.0.1" ;;
    \[::\]:*)  health_host="127.0.0.1:${health_host#\[::\]:}" ;;
    ::)        health_host="127.0.0.1" ;;
  esac
  if [[ "$health_host" != *:* ]] || [[ "$health_host" == \[*\] ]]; then
    health_host="${health_host}:${port_val:-8099}"
  elif [ -n "$port_val" ]; then
    health_host="${health_host%:*}:${port_val}"
  fi
  sleep 0.5
  if curl -fsS "http://${health_host}/health" >/dev/null 2>&1; then
    ok "sonde http://${health_host}/health OK"
  else
    warn "la sonde http://${health_host}/health n'a pas encore répondu"
  fi
fi
