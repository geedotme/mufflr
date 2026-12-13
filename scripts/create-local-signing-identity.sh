#!/usr/bin/env bash
# Creates a self-signed code-signing certificate, "Mufflr Local Signing", in your login keychain.
#
# Ad-hoc signed builds get a new identity on every build, so macOS asks for Bluetooth permission
# again after each rebuild. Signing with a stable certificate keeps the permission. The certificate
# only works on this Mac; releases are signed with a Developer ID instead.
#
# scripts/build-app.sh uses it automatically when it exists. To remove it, delete
# "Mufflr Local Signing" in Keychain Access.
set -euo pipefail

name="Mufflr Local Signing"
keychain="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$name" "$keychain" >/dev/null 2>&1; then
  echo "\"$name\" already exists."
  exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
password="$(uuidgen)"

cat >"$work/cert.conf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -config "$work/cert.conf" -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" \
  -name "$name" -out "$work/identity.p12" -passout "pass:$password" 2>/dev/null
# -T lets codesign use the key without a keychain prompt.
security import "$work/identity.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign >/dev/null

echo "Created \"$name\". Rebuild with scripts/build-app.sh to use it."
