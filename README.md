# HAScS — Home Assistant Scenes Selector

A native macOS menu-bar remote for Home Assistant scenes. Open a compact floating
panel, press a number, and get back to what you were doing.

Requires **macOS 14 or later**. Official releases support **Apple Silicon and Intel**.

## Install

With Homebrew (update with `brew upgrade --cask bobuk-io/tap/hascs`):

```sh
brew install --cask bobuk-io/tap/hascs
```

If Homebrew asks you to trust the cask, run `brew trust --cask bobuk-io/tap/hascs`,
then repeat the install command. Then continue with step 3 below.

Or install by hand:

1. Download the universal ZIP from [Releases](https://github.com/bobuk-io/HAScS/releases/latest).
2. Unzip it and move `HAScS.app` to `/Applications`.
3. Open the app. It starts in the menu bar without opening a window.
4. Right-click the house icon, choose **Settings**, and enter your Home Assistant
   URL and a long-lived access token.

Official release builds are signed with Developer ID, notarized by Apple, and
include a stapled notarization ticket. Each release includes a SHA-256 checksum.

## Use

- **Click the house icon:** show or hide the remote.
- **Right-click:** open Settings or quit HAScS.
- **1–9:** activate the corresponding scene, including numeric-keypad keys.
- **Arrow keys:** select a scene spatially: left/right within a row, up/down
  between rows. A solid outline inside the tile marks the selected scene. **Return:**
  activate it. **Escape:** hide the panel.
- **Command-comma** or the gear button: open Settings from the remote.
- **Deep link:** open the remote without activating a scene:

  ```sh
  open 'hascs://scenes'
  ```

The panel appears on the display containing the pointer and accepts number keys
immediately. After a successful response from Home Assistant, it briefly shows a
confirmation and hides. This confirms the request, not the final state of every
device. A Home Assistant scene is an action, not an on/off switch.

Scene numbers are saved by entity ID and remain stable when HA changes the order
of its response or adds scenes. Removing a scene can free its number for another
one. Up to **nine scenes** are available; additional rows scroll into view during
keyboard navigation. If HA has more than nine scenes, the panel displays a limit
notice. Global-hotkey registration and launch at login are not implemented yet.
An external shortcut tool can run the deep-link command above.

### Reorder scenes

Click **Reorder** and drag a tile onto the position it should occupy. The other
tiles shift; numbers, keyboard shortcuts, and tile positions stay in sync. Click
**Done** (or press Return) to save, or **Cancel** (Escape) to discard changes.
Closing the panel also discards unsaved changes. The order survives app restarts
and Home Assistant response-order changes.

Scenes cannot run while reordering. Click a tile to select it, then use
**Shift + arrow keys** to move it without dragging; plain arrows change selection.
Up/down moves between rows, preserving the intended column through the wide first
tile and incomplete rows; left/right stays within the current row. Movement stops
at the grid edges. Normal selection skips unavailable scenes; reordering includes
them. Each tile's context menu and VoiceOver actions also offer earlier/later moves.

## Languages

The interface supports **English, Ukrainian, and Russian**. By default it follows
macOS, with English as the fallback. Choose a language in Settings and relaunch
HAScS to apply it. Scene names remain exactly as configured in Home Assistant.

## Privacy and security

The HA URL and token are stored in **macOS Keychain**, not in UserDefaults or the
app bundle. The token is hidden in Settings; leave the field empty to keep the
saved value. Use HTTPS and a dedicated, non-administrator HA user where practical.
An HTTP connection sends the token without transport encryption.

Earlier local versions can migrate a legacy `.env` once. After successful
migration, connections use Keychain only. Old plaintext files and old Keychain
records are not automatically deleted. Remove redundant copies yourself when
safe. A local `.env` is excluded from git; protect it with `chmod 600 .env` if you
still need it. See [SECURITY.md](SECURITY.md) for the security model and private
vulnerability reporting.

The app identifier is `io.bobuk.HAScS`. Existing settings and scene-number
assignments are migrated from earlier local identifiers without changing them.

## Develop

HAScS uses [BobukKit](https://github.com/bobuk-io/BobukKit) for the floating scene
panel (`BobukPanel`: focus loss, Escape and Command-W close it), its placement on the
screen under the pointer, the Settings window (`ChromeWindow` with `HostedWindowController`,
which releases the token field on close and routes Command-C/V/X/A/Z to its fields without
an Edit menu), layout-independent digit keys (`VirtualKey`), app activation, Keychain access
(`KeychainItem`), the localization bundle lookup without `Bundle.module` (`AppBundle`) and
the localized shortcut hints in the footer and the simple buttons of the panel (`ShortcutFooter`,
`QuietButtonStyle`, `GlyphButton`, in the HAScS colors). Scene tiles, grid navigation, digit hotkeys, reordering, the status-item clicks
and scene activation remain app-owned. English, Ukrainian and Russian are retained.

BobukKit is a public SwiftPM dependency on its `main` branch; no GitHub account or sibling
checkout is needed. The tracked `Package.resolved` pins one exact revision for both the Swift
package and the managed scripts: `Scripts/release/` and the entry points listed in
`Scripts/release/ENTRIES`.

```sh
Scripts/check.sh --locked              # swift build, swift test and the kit's tests at the pinned revision
Scripts/check.sh                       # a new cycle: pin the kit's current main, copy its scripts, then the same checks
Scripts/update_bobukkit.sh --check     # read-only: compare the lock, the checkout and the managed scripts
Scripts/release/test_spm_consumer.sh   # the dependency contract, offline, under a minute
Scripts/release/verify_spm_build.sh    # clean isolated builds, all tests and a universal ad-hoc app; several minutes
```

Only `Scripts/check.sh` without arguments moves to a newer kit. Reviews, landing, packaging and
releases stay at the pinned revision. After a new cycle passes, commit `Package.resolved` and
`Scripts/` together; if it fails, fix HAScS or restore both from git.

The component catalog and the recipes of the pinned revision are in `.build/checkouts/BobukKit/`
(`README.md`, `AGENTS.md`, `COOKBOOK.md`) after `Scripts/check.sh --locked` or
`swift package resolve`. Read them before adding windows, panels or controls. Never edit that
checkout or the managed scripts: change shared code in the BobukKit repository, then start a new
cycle here. For errors, see "Recovery" in [Scripts/release/README.md](Scripts/release/README.md).

Use Xcode or Command Line Tools with **Swift 6.2 or later** on macOS:

```sh
swift build
swift test
./Scripts/run.sh
```

The keyboard focus of the scene tiles has its own offline checks, pictures and demo:
see [docs/testing-scene-focus.md](docs/testing-scene-focus.md).

`run.sh` builds a local app in `build/` and starts it. It refuses to overwrite a
running development copy. Local builds use ad-hoc signing by default and are not
notarized; macOS may ask for Keychain permission after rebuilding.

The SwiftUI interface and AppKit window/menu wiring live in `Sources/HAScS`.
Networking, configuration, Keychain storage, localization resources and scene
assignments live in `Sources/HAScSCore`. Tests use fake credentials and mock
transports; do not activate real scenes while validating changes.

### App icon

The selected **Scene Dial** artwork lives in `Assets/AppIcon.svg`; its
1024×1024 transparent PNG master is `Assets/AppIcon.png`. Packaging runs
`Scripts/build_icon.sh` to generate `Icon.icns` with all standard and Retina
sizes using macOS `sips` and `iconutil`. No external tools are needed for builds.
If the vector artwork changes, re-render the PNG master before packaging.

## Release

Releases use the shared bobuk.io release kit in [`Scripts/release`](Scripts/release/README.md),
the same scheme as Ting and Splash Finish; app facts live in `release.env`. A release goes in
three steps, and none of them commits or pushes from the release script:

1. A Release Ticket writes `docs/releases/v<next version>.md` (and the landing copy, when the
   release needs it) and runs `Scripts/release/prepare.sh [X.Y.Z]`. It raises the version
   (default: the next patch), `BUILD_NUMBER` and the Swift version file, with no git and no network.
2. The Ticket lands through the Merge train.
3. The app's Deploy runs `./Scripts/release_next.sh` on a trusted maintainer workstation, with
   `APP_IDENTITY='Developer ID Application: Your Name (TEAMID)'` and `NOTARY_PROFILE=your-notary-profile`.
   It only publishes: it runs the tests in the background while it builds a universal app,
   removes debug-map paths, checks embedded resources and local-path leakage, signs, notarizes
   and staples it, writes the ZIP and `SHA256SUMS.txt` to `dist/`, **installs the release at
   `/Applications/HAScS.app` and restarts it**, and publishes the GitHub release with the ZIP
   and `SHA256SUMS.txt`, then the Homebrew cask `bobuk-io/tap/hascs` from
   `Scripts/homebrew_cask.rb` (retry with `Scripts/release/homebrew.sh --publish`). HAScS has
   no in-app updater: updates are new downloads from
   [Releases](https://github.com/bobuk-io/HAScS/releases/latest) or `brew upgrade`. The site is
   published afterwards with `cm deploy landing`.

The previous installation is retained until the replacement starts successfully; an app that
refuses to quit is not force-killed. Existing credentials remain in Keychain. Signing keys,
`.env` and notarization credentials are never bundled. After a failure, run the Deploy again.
`./Scripts/release/doctor.sh` checks readiness without changing anything.

Install an already prepared notarized build without rebuilding:

```sh
./Scripts/install.sh dist/HAScS.app
```

Validate the app without launching it or contacting HA:

```sh
swift Scripts/check_bundle.swift dist/HAScS.app
swift Scripts/release/check_privacy.swift dist/HAScS.app
```

## License

Original HAScS code is licensed under [0BSD](LICENSE): use, modify and redistribute
it for any purpose, with no attribution requirement. Adapted build/release
scripts retain their upstream MIT license; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
