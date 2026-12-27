#!/bin/zsh
# Madori.app をビルドする入口。中身は scripts/build-app.sh（引数・環境変数もそのまま渡す）
#   ./build_app.sh
#   ./build_app.sh dev      # 動作確認用の Madori_dev.app
#   SIGN_IDENTITY="Apple Development: ..." ./build_app.sh
exec "$(dirname "$0")/scripts/build-app.sh" "$@"
