# How to try HAScS

Never start the normal app to try something: its panel takes the number keys at once and runs real
scenes. The focus demo below has the same panel and keys with made-up scenes.

## 1. Start and stop

- `swift run HAScS --scene-focus-demo` (not run: it opens a window on the screen). It uses preferences
  and credentials in memory and a mock server inside the process. There is no configuration to prepare and
  nothing to remove. Close the window to quit.
- `swift run HAScS --scene-focus-demo=nine/reorder-ordinary/dark` starts with one state (not run).
  `BOBUKKIT_LANGUAGE=ru` or `uk` before it changes the language.
- `Scripts/check_scene_focus.sh` (ran) shows no window. It leaves 160 pictures in `.build/hascs-focus`;
  `rm -rf .build/hascs-focus` removes them.
- `BOBUKKIT_PREVIEW_DIR="$TMPDIR/hascs" swift test --filter SharedFooterTests` (ran) shows no window and
  draws the panel in 7 modes, light and dark: `ready`, `busy`, `activation-error`, `last-request`,
  `reordering`, `loading`, `offline`. `BOBUKKIT_LANGUAGE=ru` or `uk` works here too (ran).

## 2. What a person can see and do in the demo

- Choose the number of scenes, the state and the theme at the top. `POST` counts the requests to the mock
  server.
- Keys 1–9 run a scene, arrows select, Return runs the selected one, Escape starts the state again.
- **Reorder**: drag a tile, or move it with Shift + arrows; **Done** or Return keeps the order, **Cancel** or
  Escape drops it.
- The footer names the keys of the current mode. After a request it starts with "Last request · …".

`docs/testing-scene-focus.md` has every state and the steps for VoiceOver.

## 3. Limits

- The demo exists only in debug builds. Its settings buttons do nothing, and it has no menu bar icon.
- The demo has no state for a home that cannot be reached; the pictures `loading` and `offline` show it.
- A real Home Assistant, the Keychain item and the Settings window are not part of the demo.
- The picture of a successful request has an even background: the system material is only on the screen.
