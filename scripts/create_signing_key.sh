#!/usr/bin/env bash
# Creates the key that signs the Android releases and stores it in the secrets
# of the GitHub repository, where .github/workflows/build.yml reads it.
#
# Run it once. Running it again with the same key file only uploads it again.
#
# Usage: bash scripts/create_signing_key.sh [key file]
set -euo pipefail

key_file="${1:-$HOME/tvmax-release.jks}"
[[ "$key_file" = /* ]] || key_file="$PWD/$key_file"
cd "$(dirname "$0")/.."

fail() {
  echo "Error: $*" >&2
  exit 1
}

command -v keytool > /dev/null || fail "falta keytool, que viene con Java."
command -v gh > /dev/null || fail "falta gh, la herramienta de GitHub."
repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner)" || fail "gh no puede leer el repositorio."
secrets="$(gh secret list --repo "$repo" --json name --jq '.[].name')" || fail "gh no puede leer los secretos de $repo."

# A different key would leave everyone unable to update again.
if [ ! -e "$key_file" ] && grep -qx ANDROID_KEYSTORE_BASE64 <<< "$secrets"; then
  fail "$repo ya tiene una clave, y no está en $key_file. Indica dónde la guardaste:
  bash scripts/create_signing_key.sh RUTA"
fi

# Passed to keytool through the environment: arguments are visible to other users.
read -rsp "Contraseña de la clave (mínimo 6 caracteres): " KEY_PASSWORD
echo
export KEY_PASSWORD

if [ -e "$key_file" ]; then
  echo "Se usa la clave que ya existe en $key_file"
else
  [ "${#KEY_PASSWORD}" -ge 6 ] || fail "la contraseña es demasiado corta."
  # Other characters can be read differently on this computer and on GitHub.
  if LC_ALL=C grep -q '[^ -~]' <<< "$KEY_PASSWORD"; then
    fail "usa solo letras sin tildes ni ñ, números y símbolos corrientes."
  fi
  read -rsp "Repite la contraseña: " repeated
  echo
  [ "$KEY_PASSWORD" = "$repeated" ] || fail "las contraseñas no coinciden."
  (umask 077 && keytool -genkeypair -storetype PKCS12 -keystore "$key_file" -storepass:env KEY_PASSWORD \
    -alias tvmax -keyalg RSA -keysize 4096 -validity 18250 -dname "CN=TVMax")
fi

# Without -v: in Spanish, keytool from Java 25 crashes while printing the details.
details="$(keytool -list -keystore "$key_file" -storepass:env KEY_PASSWORD -alias tvmax)" ||
  fail "no se puede abrir la clave con esa contraseña."

base64 < "$key_file" | tr -d '\n' | gh secret set ANDROID_KEYSTORE_BASE64 --repo "$repo"
printf '%s' "$KEY_PASSWORD" | gh secret set ANDROID_KEYSTORE_PASSWORD --repo "$repo"

echo
echo "Clave guardada en los secretos de $repo."
grep -m1 'SHA-256' <<< "$details" || true
echo
echo "Haz una copia de $key_file y de la contraseña en un sitio seguro."
echo "GitHub no deja recuperarlas, y sin ellas no se podrá actualizar la app sin desinstalarla."
