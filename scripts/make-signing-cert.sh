#!/bin/zsh
# Creates the self-signed "Sokiable Self-Signed" Code Signing certificate in your login keychain.
#
# Why: an ad-hoc signature is tied to the binary's hash, so macOS drops the Accessibility permission
# after every rebuild. A signature made with a fixed certificate gives a stable designated
# requirement, and the permission survives rebuilds. The certificate is free and local.
#
#   scripts/make-signing-cert.sh                 # create it (does nothing if it already exists)
#   SOKIABLE_KEYCHAIN=/path/to/x.keychain-db scripts/make-signing-cert.sh   # use another keychain
#   SOKIABLE_EXPORT_P12=/path/out.p12 scripts/make-signing-cert.sh          # maintainer: also write a .p12
#       (only when the certificate is created now; asks for the .p12 password. For an existing one,
#        export it from Keychain Access: right-click the certificate, Export, format .p12)
#
# This script does not call `security add-trusted-cert`: trust is not needed for signing,
# and it would change a system-wide setting.
set -euo pipefail

NAME="Sokiable Self-Signed"
KEYCHAIN="${SOKIABLE_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"
OPENSSL=/usr/bin/openssl

if [[ ! -f "$KEYCHAIN" ]]; then
  echo "Keychain not found: $KEYCHAIN" >&2
  exit 1
fi

# Not -v: a self-signed certificate is "not trusted", and -v hides those.
if security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "\"$NAME\""; then
  echo "\"$NAME\" already exists in $KEYCHAIN. Nothing to do."
else
  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  PASS="$(uuidgen)"   # only protects the temporary .p12 that exists for a moment

  cat > "$WORK/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF

  "$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 -sha256 \
    -config "$WORK/cert.cnf" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
  "$OPENSSL" pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
    -name "$NAME" -out "$WORK/cert.p12" -passout "pass:$PASS"
  if [[ -n "${SOKIABLE_EXPORT_P12:-}" ]]; then
    read -rs "OUTPASS?Password for $SOKIABLE_EXPORT_P12: "; echo
    "$OPENSSL" pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
      -name "$NAME" -out "$SOKIABLE_EXPORT_P12" -passout "pass:$OUTPASS"
    echo "Wrote $SOKIABLE_EXPORT_P12. Next: base64 -i \"$SOKIABLE_EXPORT_P12\" | pbcopy"
  fi
  # -T: let codesign use the key without a keychain prompt on every build.
  security import "$WORK/cert.p12" -k "$KEYCHAIN" -f pkcs12 -P "$PASS" -T /usr/bin/codesign >/dev/null
  echo "Created \"$NAME\" (valid 10 years) in $KEYCHAIN."
  echo "To remove it: security delete-identity -c \"$NAME\" \"$KEYCHAIN\""
fi

FPR="$(security find-certificate -c "$NAME" -p "$KEYCHAIN" | "$OPENSSL" x509 -noout -fingerprint -sha256 | cut -d= -f2)"
echo "SHA-256 fingerprint: $FPR"
