# Madori（間取り）

モニター上のウィンドウ配置（位置・サイズ・どのモニターか・どの Space か）を「間取り」として保存し、
元どおりに並べ直す macOS 用のメニューバーアプリ。仕様は [SPEC.md](SPEC.md)、技術検証の結果は
[spike/RESULTS.md](spike/RESULTS.md)。

- 対象: macOS 27 以降、「ディスプレイごとに個別の操作スペース」がオン
- 間取りは「内蔵／外部＋論理解像度」の組み合わせごとに1つ（同じ解像度なら別のモニターでも同じ間取り）

## ビルドと起動

```sh
./scripts/build-app.sh          # build/Madori.app を作って署名する
open build/Madori.app
swift test                      # MadoriCore の単体テスト
```

- 初回だけ、`scripts/setup-signing.sh` がプロジェクト専用のキーチェーン（`.signing/`、Git 管理外）に
  自己署名の証明書を作る。ログインキーチェーンには触れない
- 署名の要件が証明書に結び付くので、ビルドし直してもアクセシビリティ許可は外れない
  （ad-hoc 署名だと外れる。`spike/RESULTS.md`）
- 初回起動時にアクセシビリティの許可を求める。システム設定でオンにする

## 使い方

メニューバーのアイコンから:

- **すべてのウィンドウを保存** / **（アプリ名）のウィンドウを保存** / **アクティブなウィンドウを保存**
- **ウィンドウを復元**: 今の構成の間取りへ戻す。表示されていない Space が関わるものは待機リストに入り、
  その Space が表示された時点で戻る
- **未復元 n件**: 待機中の一覧。「今すぐ戻す（Space を切り替えて）」「戻すのをやめる」
- **直前の自動復元を取り消す**: モニター構成の変化・スリープ復帰による自動復元の直前の配置へ戻す
- **直近の復元結果**: ウィンドウごとに、戻したか・戻せなかった理由

自動復元（設定でそれぞれ ON/OFF、デフォルトはすべて ON）:
モニターの接続・切断・解像度の変更、スリープからの復帰、アプリの起動。

### URL で操作する

ショートカット.app やスクリプトから:

```sh
open "madori://store?scope=all"     # scope=all|app|window（app・window は前面のアプリ）
open "madori://restore"
open "madori://undo"
open "madori://force-pending"       # 待機中を Space を切り替えて今すぐ戻す
open "madori://cancel-pending"
```

## ファイル

| 場所 | 内容 |
|---|---|
| `~/Library/Application Support/Madori/layouts.json` | 保存した間取り（手編集可） |
| `~/Library/Logs/Madori/madori.log` | 保存・復元の記録（復元できなかった理由を含む） |

## 構成

| パス | 内容 |
|---|---|
| `Sources/MadoriCore/` | macOS に依存しないロジック（データ形式、構成キー、照合、Space の対応付け、待ち時間） |
| `Sources/Madori/System/` | macOS とのやり取り（AX、SkyLight＝非公開API、モニター、Space、権限、Space の切り替え） |
| `Sources/Madori/Engine/` | 保存・復元・待機リスト・取り消し・自動復元 |
| `Sources/Madori/UI/` | メニュー、設定、間取りの編集 |
| `spike/` | 技術検証用アプリと結果 |

## ライセンスと開発方針

- [MIT License](LICENSE)
- 個人のプロジェクトのため、外部からのプルリクエストは受け付けていません。
  フォークして自由に改変するのは歓迎します（MIT ライセンスの範囲で）
