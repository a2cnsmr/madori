#!/bin/zsh
# 開発用の自己署名証明書を、プロジェクト専用のキーチェーン（.signing/）に作る。
# ログインキーチェーンには触れない。
# 署名の要件が「この証明書」に結び付くので、ビルドし直してもアクセシビリティ許可が外れない（SPEC 5.1）。
set -euo pipefail
cd "$(dirname "$0")/.."
DIR=.signing
KC="$PWD/$DIR/madori-dev.keychain-db"
PASS=madori-dev
NAME="Madori Local Signing"
if [[ -f "$KC" ]]; then echo "already set up: $KC"; exit 0; fi
mkdir -p "$DIR"; chmod 700 "$DIR"
cat > "$DIR/cert.cnf" <<'CNF'
[req]
distinguished_name=dn
prompt=no
x509_extensions=ext
[dn]
CN=Madori Local Signing
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$DIR/key.pem" -out "$DIR/cert.pem" -days 3650 -config "$DIR/cert.cnf" 2>/dev/null
openssl pkcs12 -export -inkey "$DIR/key.pem" -in "$DIR/cert.pem" -out "$DIR/id.p12" -passout pass:$PASS -legacy 2>/dev/null \
  || openssl pkcs12 -export -inkey "$DIR/key.pem" -in "$DIR/cert.pem" -out "$DIR/id.p12" -passout pass:$PASS
security create-keychain -p $PASS "$KC"
security set-keychain-settings "$KC"   # 自動ロックしない
security unlock-keychain -p $PASS "$KC"
security import "$DIR/id.p12" -k "$KC" -P $PASS -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k $PASS "$KC" >/dev/null
rm -f "$DIR/key.pem" "$DIR/id.p12"
echo "created: $KC ($NAME)"
