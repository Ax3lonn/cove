#!/bin/zsh
# Cove için kalıcı, kendinden imzalı bir kod imzalama sertifikası oluşturur (yalnız bir kez çalıştır).
# Neden: ad-hoc imzada her derlemede uygulamanın kimliği değişir, macOS da verdiğin izinleri
# (Erişilebilirlik vb.) yeni sürüme taşımaz. Sabit sertifikayla izinler derlemeler arasında kalır.
set -euo pipefail
NAME="Cove Gelistirici"
if security find-identity -v -p codesigning | grep -q "$NAME"; then
  echo "Sertifika zaten var: $NAME"; exit 0
fi
TMP=$(mktemp -d)
cat > "$TMP/c.cnf" <<CNF
[req]
distinguished_name=dn
prompt=no
[dn]
CN=$NAME
[ext]
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
basicConstraints=critical,CA:false
CNF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout "$TMP/k.pem" -out "$TMP/c.pem" -config "$TMP/c.cnf" -extensions ext
openssl pkcs12 -export -inkey "$TMP/k.pem" -in "$TMP/c.pem" -out "$TMP/c.p12" -passout pass:cove -name "$NAME" -legacy 2>/dev/null \
  || openssl pkcs12 -export -inkey "$TMP/k.pem" -in "$TMP/c.pem" -out "$TMP/c.p12" -passout pass:cove -name "$NAME"
security import "$TMP/c.p12" -k ~/Library/Keychains/login.keychain-db -P cove -T /usr/bin/codesign
rm -rf "$TMP"
echo "Hazır: $NAME. Şimdi scripts/build-app.sh ile yeniden derle."
