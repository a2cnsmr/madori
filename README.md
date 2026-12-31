# Madori（間取り）

[![release](https://img.shields.io/github/v/release/a2cnsmr/madori?label=release)](https://github.com/a2cnsmr/madori/releases/latest)
[![license](https://img.shields.io/github/license/a2cnsmr/madori)](LICENSE)
![macOS](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)

日本語 | [English](README.en.md)

モニター上のウィンドウ配置（位置・サイズ・どのモニターか・どの Space か）を「間取り」として保存し、
元どおりに並べ直す macOS 用のメニューバーアプリ。仕様は [SPEC.md](SPEC.md)、技術検証の結果は
[spike/RESULTS.md](spike/RESULTS.md)。

- 対象: macOS 26（Tahoe）以降、「ディスプレイごとに個別の操作スペース」がオン
- 間取りは「内蔵／外部＋論理解像度」の組み合わせごとに1つ（同じ解像度なら別のモニターでも同じ間取り）

## 動作環境

- macOS 26（Tahoe）以降（macOS 26 の実機での動作は未確認）
- 配布版は Apple シリコンの Mac 用

## インストール

[Releases](https://github.com/a2cnsmr/madori/releases) から `Madori-x.y.z.zip` をダウンロードして展開し、
`Madori.app` を「アプリケーション」フォルダに移す。

Apple の公証を受けていないため、ダウンロードした版を初めて開くときは macOS にブロックされる。
次のどちらかで開く。**新しい版に更新するたびに、この手順が必要。**

- 一度開こうとした後、「システム設定」→「プライバシーとセキュリティ」→「このまま開く」を選ぶ
- ターミナルで `xattr -dr com.apple.quarantine /Applications/Madori.app` を実行する

配布版はすべて同じ証明書で署名しているので、更新してもアクセシビリティの許可は外れない。

## 自分でビルドする

必要なもの:

- Xcode（または Command Line Tools）。ビルドに Swift 6 が要る
  （Command Line Tools だけの環境でのビルドは未確認）
- openssl（署名用の証明書を作るため）。macOS 標準の LibreSSL でも動くようにしてあるが未確認。
  うまくいかなければ `brew install openssl`

```sh
git clone https://github.com/a2cnsmr/madori.git
cd madori
./build_app.sh                  # build/Madori.app を作って署名する（中身は scripts/build-app.sh）
open build/Madori.app
swift test                      # MadoriCore の単体テスト
```

- 初回だけ、`scripts/setup-signing.sh` がプロジェクト専用のキーチェーン（`.signing/`、Git 管理外）に
  自己署名の証明書を作る。ログインキーチェーンには触れない。証明書は Mac ごとに別々に作られる
- 署名の要件が証明書に結び付くので、同じ Mac でビルドし直してもアクセシビリティ許可は外れない
  （ad-hoc 署名だと外れる。`spike/RESULTS.md`）
- ログインキーチェーンの証明書（Xcode の Apple Development 証明書など）で署名したいときは、
  `SIGN_IDENTITY="証明書名" ./build_app.sh`。証明書を変えると署名の要件も変わるので、
  アクセシビリティの許可を付け直す必要がある
- `./build_app.sh debug` で debug ビルド
- `./build_app.sh dev` で、動作確認用の別アプリ `build/Madori_dev.app`（[CONTRIBUTING.md](CONTRIBUTING.md)）
- 配布版とは証明書が違う。配布版と手元のビルドを切り替えるときは、アクセシビリティの許可を付け直す
  （メニューの「許可の記録をリセットして付け直す…」）

## 初めて使うとき

1. 初回起動時にアクセシビリティの許可を求められる。システム設定の「プライバシーとセキュリティ」→
   「アクセシビリティ」で Madori をオンにする
2. システム設定の「デスクトップと Dock」で「ディスプレイごとに個別の操作スペース」がオンか確かめる
   （オフだと Spaces に対応しない）
3. 普段の配置に並べて、メニューの「すべてのウィンドウを保存」を実行する。
   モニター構成（自宅・職場など）ごとに、その構成につないだ状態で保存する
4. 必要なら「設定…」で「ログイン時に起動」をオンにする

補足:

- 間取りは Mac ごとに保存され、Mac 間では共有しない。別の Mac では改めて保存する
- 会社などで管理されている Mac では、アクセシビリティの許可や、自分でビルドしたアプリの利用が
  管理ポリシーで制限されている場合がある。許可のスイッチをオンにできないときは、管理者に確認する

## 更新

配布版: Madori を終了し、新しい zip の `Madori.app` で置き換える（初回と同じく、ブロックの解除が必要）。

自分でビルドしている場合:

```sh
git pull
./build_app.sh
```

Madori を終了してから、`open build/Madori.app` で起動し直す。

## 使い方

メニューバーのアイコンから:

- **すべてのウィンドウを保存** / **（アプリ名）のウィンドウを保存** / **アクティブなウィンドウを保存**
- **ウィンドウを復元**: 今の構成の間取りへ戻す。表示されていない Space が関わるものは待機リストに入り、
  その Space が表示された時点で戻る
- **未復元 n件**: 待機中の一覧。「今すぐ戻す（Space を切り替えて）」「戻すのをやめる」。
  モニターが1台のときの「今すぐ戻す」は、ウィンドウをマウスでつかんで別の Space へ運ぶ。1枚に数秒かかるので、
  終わるまでマウスとキーボードに触らない
- **ウィンドウをタイル状に並べる**: フォーカスのあるウィンドウが載っている画面で、表示中のウィンドウを
  手前にあるものから順に、左上から格子状に並べる。間取りは書き換えない（次の復元で間取りに戻る）
- **直前の配置変更を取り消す**: モニター構成の変化・スリープ復帰による自動復元、またはタイル配置の直前の配置へ戻す
- **直近の復元結果**: ウィンドウごとに、戻したか・戻せなかった理由
- **アップデートを確認…**: GitHub の最新のリリースと今のバージョンを比べる。新しい版があれば、
  上の「更新」の手順で更新する

自動復元（設定でそれぞれ ON/OFF、デフォルトはすべて ON）:
モニターの接続・切断・解像度の変更、スリープからの復帰、アプリの起動。

### Finder などのウィンドウが、どの Space にも表示される場合

Dock でアプリの割り当て先が「すべてのデスクトップ」になっていると、そのアプリのウィンドウはすべての Space に
表示されます（Madori ではなく macOS の設定による動作）。タイル状に並べると、並べた後の位置とサイズのまま、
切り替えた先の Space にも表示されます。

1つの Space だけに表示したいときは、Dock のアプリのアイコンを右クリックし、「オプション」→「割り当て先」を
「なし」にします。割り当てが「すべてのデスクトップ」の間は、Madori はそのアプリの Space を記録せず、
モニターと位置・サイズだけを保存します。設定を変えたら、間取りを保存し直してください。

### URL で操作する

ショートカット.app やスクリプトから:

```sh
open "madori://store?scope=all"     # scope=all|app|window（app・window は前面のアプリ）
open "madori://restore"
open "madori://tile"                # アクティブな画面のウィンドウをタイル状に並べる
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
| `Sources/Madori/Engine/` | 保存・復元・待機リスト・取り消し・自動復元・タイル配置 |
| `Sources/Madori/UI/` | メニュー、設定、間取りの編集 |
| `spike/` | 技術検証用アプリと結果 |

## 免責事項

- 本ソフトウェアは個人が趣味で開発したものであり、無保証です（[MIT License](LICENSE)）。
  本ソフトウェアの利用によって生じたいかなる損害・不利益についても、作者は一切の責任を負いません。
  ご自身の判断と責任でご利用ください。
- 本ソフトウェアは Claude Code（AI）を用いて開発されています。
- 本ソフトウェアは、アクセシビリティの許可を使って他のアプリのウィンドウを移動します。
  また、Space の情報を得るために Apple の非公開APIを使用しており、macOS の更新により
  予告なく動作しなくなる可能性があります。
- Space の自動切り替えを有効にすると、キー操作の合成やマウスカーソルの移動を行います。
- ログ（`~/Library/Logs/Madori/madori.log`）には、ウィンドウのタイトルが記録されます。
  ログを他者と共有する際は内容にご注意ください。
- 本ソフトウェアは Apple Inc. とは関係ありません。

## ライセンスと開発方針

- [MIT License](LICENSE)
- 個人のプロジェクトのため、外部からのプルリクエストは受け付けていません。
  フォークして自由に改変するのは歓迎します（MIT ライセンスの範囲で）
