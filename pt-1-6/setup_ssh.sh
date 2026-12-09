#!/usr/bin/env bash
###############################################################################
# Pt1.6 - setup_ssh.sh
#
# Configuració local automàtica de les claus SSH i del ProxyJump després de
# l'execució de "terraform apply". Aquest script:
#   1. Crea el directori ~/.ssh si no existeix (permisos 700).
#   2. Mou totes les claus .pem generades (bastion.pem i private-N.pem) a ~/.ssh
#      i els assigna permisos 400.
#   3. Afegeix el contingut de ssh_config_per_connectar.txt a ~/.ssh/config
#      dins d'un bloc marcat, de manera idempotent (no duplica entrades si
#      l'script s'executa més d'una vegada).
###############################################################################

set -euo pipefail

SSH_DIR="$HOME/.ssh"
CONFIG_FILE="$SSH_DIR/config"
GENERATED_CONFIG="ssh_config_per_connectar.txt"

# Marques que delimiten el bloc generat dins de ~/.ssh/config.
MARKER_START="# >>> pt1-6 terraform (inici)"
MARKER_END="# >>> pt1-6 terraform (fi)"

# 1. Crear ~/.ssh si no existeix, amb els permisos correctes.
mkdir -p "$SSH_DIR"
chmod 700 "$SSH_DIR"

# 2. Moure totes les claus .pem al directori ~/.ssh i assignar-los permisos 400.
for key in bastion.pem private-*.pem; do
  [ -e "$key" ] || continue
  mv -f "$key" "$SSH_DIR/"
  chmod 400 "$SSH_DIR/$key"
  echo "✅ Clau moguda a $SSH_DIR/$key (permisos 400)"
done

# 3. Afegir la configuració ProxyJump a ~/.ssh/config (idempotent).
if [ -f "$GENERATED_CONFIG" ]; then
  # Elimina el bloc anterior si ja existeix (evita duplicats).
  if [ -f "$CONFIG_FILE" ] && grep -qF "$MARKER_START" "$CONFIG_FILE"; then
    sed -i "/$MARKER_START/,/$MARKER_END/d" "$CONFIG_FILE"
  fi

  # Afegeix el nou bloc al final del fitxer de configuració.
  {
    echo "$MARKER_START"
    cat "$GENERATED_CONFIG"
    echo "$MARKER_END"
  } >> "$CONFIG_FILE"

  chmod 600 "$CONFIG_FILE"
  echo "✅ Configuració SSH actualitzada a $CONFIG_FILE"
else
  echo "⚠️  No s'ha trobat el fitxer $GENERATED_CONFIG al directori actual."
fi

echo "✅ Configuració local completada. Prova: ssh bastion / ssh private-1"
