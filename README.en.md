# Madori

[![release](https://img.shields.io/github/v/release/a2cnsmr/madori?label=release)](https://github.com/a2cnsmr/madori/releases/latest)
[![license](https://img.shields.io/github/license/a2cnsmr/madori)](LICENSE)
![macOS](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)

[日本語](README.md) | English

A macOS menu bar app that saves your window arrangement — position, size, which display, and which Space —
as a "layout" (*madori*, Japanese for "floor plan") and puts windows back where they were.
The specification ([SPEC.md](SPEC.md)) and the technical verification results
([spike/RESULTS.md](spike/RESULTS.md)) are written in Japanese.

- Requires macOS 26 (Tahoe) or later, with "Displays have separate Spaces" turned on
- One layout per combination of "built-in / external + logical resolution". Monitors with the same
  resolution share a layout, even if they are different physical monitors (e.g. a 4K monitor at the
  office and another 4K monitor in a meeting room)
- The app's menus and settings are in Japanese only. The menu items are listed below with translations

## Requirements

- macOS 26 (Tahoe) or later (not yet tested on an actual macOS 26 machine)
- The prebuilt app is for Apple silicon Macs

## Install

Download `Madori-x.y.z.zip` from [Releases](https://github.com/a2cnsmr/madori/releases), unzip it, and move
`Madori.app` to the Applications folder.

The app is not notarized by Apple, so macOS blocks a downloaded copy the first time you open it.
Open it in one of these ways. **You need to do this again after every update.**

- Try to open it once, then choose System Settings → Privacy & Security → Open Anyway
- Run `xattr -dr com.apple.quarantine /Applications/Madori.app` in Terminal

Every release is signed with the same certificate, so updating does not revoke the Accessibility permission.

## Build it yourself

You need:

- Xcode (or Command Line Tools). Building requires Swift 6
  (building with Command Line Tools only has not been tested)
- openssl (to create the signing certificate). The script is meant to work with the LibreSSL that ships
  with macOS, but this has not been tested. If it fails, run `brew install openssl`

```sh
git clone https://github.com/a2cnsmr/madori.git
cd madori
./build_app.sh                  # builds and signs build/Madori.app (wraps scripts/build-app.sh)
open build/Madori.app
swift test                      # unit tests for MadoriCore
```

- On the first build, `scripts/setup-signing.sh` creates a self-signed certificate in a project-only
  keychain (`.signing/`, not tracked by Git). Your login keychain is not touched. Each Mac gets its
  own certificate
- Because the code signing requirement is bound to that certificate, rebuilding on the same Mac does
  not revoke the Accessibility permission (with ad-hoc signing it would; see `spike/RESULTS.md`)
- To sign with a certificate in your login keychain (e.g. an Apple Development certificate from Xcode),
  run `SIGN_IDENTITY="certificate name" ./build_app.sh`. Changing the certificate changes the signing
  requirement, so you will need to grant the Accessibility permission again
- `./build_app.sh debug` makes a debug build
- `./build_app.sh dev` makes `build/Madori_dev.app`, a separate app for testing changes ([CONTRIBUTING.md](CONTRIBUTING.md), in Japanese)
- Local builds and releases use different certificates. When you switch between them, grant the
  Accessibility permission again

## First run

1. On first launch, Madori asks for the Accessibility permission. Turn Madori on in
   System Settings → Privacy & Security → Accessibility
2. In System Settings → Desktop & Dock, make sure "Displays have separate Spaces" is on
   (Spaces support is disabled when it is off)
3. Arrange your windows as usual and choose "すべてのウィンドウを保存" (Save all windows) from the menu.
   Save once for each display setup (home, office, etc.) while connected to that setup
4. Optionally, turn on "ログイン時に起動" (Launch at login) in "設定…" (Settings…)

Notes:

- Layouts are stored per Mac and are not shared between Macs. Save them again on each Mac
- On Macs managed by an organization, the Accessibility permission or running self-built apps may be
  restricted by policy. If you cannot turn the permission on, ask your administrator

## Updating

Prebuilt app: quit Madori and replace it with the `Madori.app` from the new zip (macOS blocks it again, as on first install).

If you build it yourself:

```sh
git pull
./build_app.sh
```

Quit Madori, then relaunch it with `open build/Madori.app`.

## Usage

From the menu bar icon:

| Menu item | Meaning |
|---|---|
| すべてのウィンドウを保存 / （アプリ名）のウィンドウを保存 / アクティブなウィンドウを保存 | Save all windows / the windows of the frontmost app / the active window |
| ウィンドウを復元 | Restore windows to the layout for the current display setup. Windows involving a Space that is not currently shown go into a waiting list and are restored as soon as that Space is shown |
| 未復元 n件 | The waiting list. Each item offers "今すぐ戻す（Space を切り替えて）" (Restore now by switching Spaces) and "戻すのをやめる" (Stop restoring). With a single display, "Restore now" drags each window to its Space with the mouse; this takes a few seconds per window, so leave the mouse and keyboard alone until it finishes |
| ウィンドウをタイル状に並べる | Tile the visible windows on the display that has the focused window in a grid, frontmost first from the top left. The saved layout is not changed (the next restore returns to it) |
| 直前の配置変更を取り消す | Undo the last tiling, or the last automatic restore triggered by a display change or wake from sleep |
| 直近の復元結果 | Per-window results of the last restore, including why a window could not be restored |
| アップデートを確認… | Check for updates: compare this version with the latest release on GitHub. If a newer version exists, update with the steps in "Updating" above |

Automatic restore (each trigger can be turned on/off in Settings; all are on by default):
connecting/disconnecting a display or changing its resolution, waking from sleep, and launching an app.

### If Finder (or another app) shows up on every Space

When an app is assigned to "All Desktops" in the Dock, its windows appear on every Space. This is a macOS setting,
not something Madori does. If you tile such a window, it keeps its tiled position and size on the other Spaces too.

To keep the window on a single Space, right-click the app's Dock icon and set Options > Assign To > None.
While an app is assigned to All Desktops, Madori does not record a Space for it and saves only the display, position
and size, so save your layout again after changing the setting.

### URL scheme

From Shortcuts.app or scripts:

```sh
open "madori://store?scope=all"     # scope=all|app|window (app and window refer to the frontmost app)
open "madori://restore"
open "madori://tile"                # tile the windows on the active display
open "madori://undo"
open "madori://force-pending"       # restore waiting windows now by switching Spaces
open "madori://cancel-pending"
```

## Files

| Location | Contents |
|---|---|
| `~/Library/Application Support/Madori/layouts.json` | Saved layouts (human-editable) |
| `~/Library/Logs/Madori/madori.log` | Log of saves and restores, including why windows could not be restored |

## Project structure

| Path | Contents |
|---|---|
| `Sources/MadoriCore/` | Logic independent of macOS APIs (data format, configuration key, window matching, Space mapping, settle timing) |
| `Sources/MadoriEngine/` | Save, restore, waiting list, undo, automatic restore, tiling, and the macOS integration they need (Accessibility API, SkyLight private API, displays, Spaces, permissions). A library other apps can use |
| `Sources/Madori/UI/` | Menu, settings, layout editor |
| `spike/` | Technical verification app and results |

## Disclaimer

- This software is a personal hobby project and is provided without warranty ([MIT License](LICENSE)).
  The author accepts no responsibility for any damage or disadvantage arising from its use.
  Use it at your own discretion and risk.
- This software was developed with Claude Code (AI).
- This software uses the Accessibility permission to move other apps' windows. It also uses Apple's
  private APIs to read Space information, so it may stop working without notice after a macOS update.
- When automatic Space switching is enabled, it synthesizes keystrokes and moves the mouse cursor.
- The log (`~/Library/Logs/Madori/madori.log`) records window titles. Be careful about its contents
  if you share it with others.
- This software is not affiliated with Apple Inc.

## License and contributions

- [MIT License](LICENSE)
- This is a personal project, so external pull requests are not accepted.
  You are welcome to fork and modify it freely (within the terms of the MIT License).
