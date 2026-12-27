#!/bin/zsh
# Madori.app を手元用にビルドして署名する。出力: build/Madori.app
# （配布版は scripts/build-release.sh。証明書が違う）
#
# 使い方:
#   ./scripts/build-app.sh                 # release ビルド
#   ./scripts/build-app.sh debug           # debug ビルド
#   ./scripts/build-app.sh dev             # 動作確認用の build/Madori_dev.app を作る（debug も併せて指定できる）
#   SIGN_IDENTITY="Apple Development: ..." ./scripts/build-app.sh
#                                          # ログインキーチェーンの証明書で署名する
#
# 署名について:
#   - SIGN_IDENTITY を指定しなければ、プロジェクト専用のキーチェーン（.signing/）に
#     自己署名の証明書を自動で作り、それで署名する（ログインキーチェーンには触れない）
#   - ad-hoc 署名は使わない。ビルドのたびに署名が変わり、アクセシビリティの許可が外れるため
#     （spike/RESULTS.md）
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/sign.zsh

CONFIG=release
NAME=Madori
for arg in "$@"; do
    case "$arg" in
        release|debug) CONFIG=$arg ;;
        dev) NAME=Madori_dev ;;
        *) echo "不明な引数: $arg（使えるのは release・debug・dev）" >&2; exit 1 ;;
    esac
done
APP="build/$NAME.app"
LOCAL_KC="$PWD/.signing/madori-dev.keychain-db"
LOCAL_IDENTITY="Madori Local Signing"

echo "▶ ビルド中（$CONFIG）..."
swift build -c "$CONFIG" --product Madori
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Madori"

echo "▶ $NAME.app を組み立て中..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Madori"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
if [[ "$NAME" == Madori_dev ]]; then
    # 別のアプリとして扱われるように識別子を変える（アクセシビリティの許可と設定が分かれる）。
    # madori:// は通常版が受け取るので、登録しない
    /usr/libexec/PlistBuddy \
        -c "Set :CFBundleIdentifier dev.madori.app.dev" \
        -c "Set :CFBundleName $NAME" \
        -c "Set :CFBundleDisplayName $NAME" \
        -c "Delete :CFBundleURLTypes" \
        "$APP/Contents/Info.plist"
fi

echo "▶ 署名中..."
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    codesign --force --options runtime --sign "$SIGN_IDENTITY" "$APP"
    SIGNED_WITH="$SIGN_IDENTITY（ログインキーチェーン）"
else
    if [[ ! -f "$LOCAL_KC" ]]; then
        echo "  初回のため、署名用の証明書を作ります（.signing/）"
        ./scripts/setup-signing.sh
    fi
    security unlock-keychain -p madori-dev "$LOCAL_KC"
    sign_app "$LOCAL_IDENTITY" "$LOCAL_KC" "$APP"
    SIGNED_WITH="$LOCAL_IDENTITY（.signing/ の自己署名の証明書）"
fi
REQ=$(codesign -dr - "$APP" 2>&1 | grep -o 'designated => .*' || true)

echo ""
echo "✅ 完成: $PWD/$APP"
echo "   署名: $SIGNED_WITH"
echo "   $REQ"
echo ""
echo "起動: open $APP"
echo "（すでに起動している場合は、メニューの「終了」で終了してから起動し直してください）"
echo ""
echo "初めて起動するとき、または署名に使う証明書を変えたときは、アクセシビリティの許可が必要です。"
echo "  システム設定 > プライバシーとセキュリティ > アクセシビリティ で $NAME をオンにしてください。"
echo "  許可済みのはずなのに効かない場合は、メニューの「許可の記録をリセットして付け直す…」を使います。"
echo "同じ証明書でビルドし直すだけなら、許可は外れません。"
if [[ "$NAME" == Madori_dev ]]; then
    echo ""
    echo "⚠️  通常版の Madori は終了してから起動してください（両方がウィンドウを動かします）。"
    echo "   間取りとログは通常版と共通です。$NAME で保存すると、通常版の間取りも変わります。"
fi
