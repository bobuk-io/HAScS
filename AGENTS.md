# HAScS project rules

- HAScS stands for **Home Assistant Scenes Selector**.
- Use `io.bobuk.HAScS` for the app. Old `com.bobuk` identifiers are only for backward-compatible migration.
- The GitHub repository is `bobuk-io/HAScS` and is **public**. Do not change its visibility unless the user explicitly asks. Never publish credentials.
- Shared UI and infrastructure come from BobukKit, a SwiftPM package pinned in `Package.resolved`;
  read `README.md` and `COOKBOOK.md` in `.build/checkouts/BobukKit/` (read-only; there after
  `Scripts/check.sh --locked`) before adding windows, panels, controls, hotkeys, file stores,
  processes or update code here, and follow the Project rules in your Handoff (the root `AGENTS.md`
  of the bobuk-io workspace). The release kit in `Scripts/release/` is a managed copy of BobukKit's
  `ReleaseKit` at the same revision; never edit it here. A new kit comes in with `Scripts/check.sh`;
  repeat checks with `Scripts/check.sh --locked`.
- Every word a person reads goes through `L("…")` with one plain literal (English is the key), a number with its
  word through `L(n, "%@ scene|%@ scenes")`; uk and ru stand in `Sources/HAScSCore/Resources`. After a change of
  texts run `Scripts/release/localize.py`. `BOBUKKIT_LANGUAGE=ru` draws previews in one language.
- Releases use the shared release kit (`Scripts/release/README.md`); app facts live in `release.env`.
- The app's Deploy makes a release: signed with Developer ID, notarized and stapled, published to GitHub Releases, **installed at `/Applications/HAScS.app` and restarted**. The site is then published with `cm deploy landing`. The user wants installation and restart as part of every release.
- A release is a work Ticket «Release HAScS <version>»: it runs `Scripts/release/prepare.sh`
  (raises `version.env` and the Swift version file; no git), writes `docs/releases/v<version>.md`
  and, when the release needs it, the landing copy (a Ticket in landing). It lands through the
  Merge train; then the app's Deploy only publishes and installs it; then `cm deploy landing`.
  `release_next.sh` does not raise the version, commit or push. Never run `Scripts/release_next.sh`, `Scripts/release.sh`, `Scripts/publish.sh`
  or `Scripts/install.sh` in a Ticket; `Scripts/release/doctor.sh` and the offline
  `Scripts/release/test_kit.sh` are safe checks.
- Never activate real Home Assistant scenes during validation. Use a local mock server. Do not open the real scene panel for unattended testing: it immediately accepts number keys.
- Keep HA credentials in Keychain (BobukKit's `KeychainItem`). Never commit or upload `.env`. Release artifacts must also pass `Scripts/check_bundle.swift`.
- A release Ticket includes the HAScS pages on the landing site (a Ticket in landing) when the release changes what they say.
