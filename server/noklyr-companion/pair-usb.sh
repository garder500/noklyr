#!/usr/bin/env bash
# Noklyr — appairage du compagnon par USB (setup « adb oblige »).
#
# Sans ouvrir de port sur le pare-feu : adb redirige le port du téléphone vers
# le PC, puis l'app reçoit le lien d'appairage par intent et s'appaire seule.
#
#   ./pair-usb.sh                 # reverse + ouverture de l'app sur l'appairage
#   ./pair-usb.sh --print         # affiche seulement le lien (à coller à la main)
#   ./pair-usb.sh --port 8799     # autre port que celui de la config
#
# Le jeton reste dans ~/.config/noklyr/companion.token (0600) : il ne transite
# que par le canal adb, jamais par un réseau.

set -euo pipefail

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/noklyr"
TOKEN_FILE="$CONFIG_DIR/companion.token"
CONFIG_FILE="$CONFIG_DIR/companion.toml"
PACKAGE="com.noklyr.app"
PRINT_ONLY=0
PORT=""

usage() {
  sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --print) PRINT_ONLY=1 ;;
    --port)
      [ $# -ge 2 ] || { echo "erreur : --port attend un numéro" >&2; exit 1; }
      PORT="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "argument inconnu : $1" >&2; exit 1 ;;
  esac
  shift
done

command -v adb >/dev/null 2>&1 || {
  echo "erreur : adb introuvable (NixOS : programs.adb.enable = true)" >&2
  exit 1
}
[ -r "$TOKEN_FILE" ] || {
  echo "erreur : $TOKEN_FILE absent — lance d'abord « noklyr-companion pair »." >&2
  exit 1
}

# Le serveur doit écouter : on le signale plutôt que de laisser un lien mort.
if command -v systemctl >/dev/null 2>&1; then
  systemctl --user is-active --quiet noklyr-companion.service \
    || echo "attention : le service noklyr-companion n'est pas actif" >&2
fi

if [ -z "$PORT" ]; then
  PORT="$(awk -F'= *' '/^port/{gsub(/[^0-9]/,"",$2); print $2; exit}' "$CONFIG_FILE" 2>/dev/null || true)"
  PORT="${PORT:-8765}"
fi

TOKEN="$(tr -d '[:space:]' < "$TOKEN_FILE")"
[ -n "$TOKEN" ] || { echo "erreur : jeton vide" >&2; exit 1; }

HOSTNAME_SHORT="$(uname -n)"
LINK="noklyr://pair?h=127.0.0.1&p=${PORT}&t=${TOKEN}&n=${HOSTNAME_SHORT}&os=linux"

if [ "$PRINT_ONLY" -eq 1 ]; then
  printf '%s\n' "$LINK"
  exit 0
fi

DEVICE="$(adb devices | awk 'NR>1 && $2=="device" {print $1; exit}')"
[ -n "$DEVICE" ] || {
  echo "erreur : aucun téléphone autorisé sur adb (adb devices)" >&2
  exit 1
}

adb -s "$DEVICE" reverse "tcp:${PORT}" "tcp:${PORT}" >/dev/null
echo "→ adb reverse tcp:${PORT} → tcp:${PORT} ($DEVICE)"

# `am start` avec -d : l'app reçoit ACTION_VIEW et s'appaire sans saisie.
adb -s "$DEVICE" shell am start \
  -a android.intent.action.VIEW \
  -d "$LINK" \
  -p "$PACKAGE" >/dev/null 2>&1 || {
    echo "attention : « am start » a échoué, ouvre l'app et colle ce lien :" >&2
    printf '%s\n' "$LINK"
    exit 1
  }

echo "→ lien envoyé à $PACKAGE : le PC apparaît dans Infra › Companion."
echo "  (le reverse tient jusqu'au débranchement ; pair-usb.sh le refait)"
