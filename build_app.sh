#!/bin/zsh
# Madori.app をビルドする入口。中身は scripts/build-app.sh（引数・環境変数もそのまま渡す）
#   ./build_app.sh
#   SIGN_IDENTITY="Apple Development: ..." ./build_app.sh
exec "$(dirname "$0")/scripts/build-app.sh" "$@"
