# Testing the scene focus

The selected scene tile has a solid outline 5 points inside its edge: the focus outline of BobukKit's
`PickerRow`, driven only by `SceneStore.selectedNumber`. A drop target has dashes on the edge, hover
changes the fill, an unavailable or busy tile fades. None of this changes the grid or the wide first tile.

Everything here is offline. It uses made-up scenes, preferences and credentials in memory and a mock
server inside the process. It needs no Home Assistant and does not touch `/Applications/HAScS.app`,
which may keep running.

## Automatic checks

```sh
Scripts/check_scene_focus.sh
```

It builds the package, then runs at the same time:

- `SceneFocusTests`, `SceneAccessibilityTests` and `SceneFocusDemoTests`. They render the production panel
  in windows that are never shown. A suite with a missing or skipped test is a failure.
- The demo program with `--check`: its normal startup and all presets, without a window. Calls to the
  Keychain (`SecItem…`) or `RegisterEventHotKey` and network connections stop the program. The script
  first proves with a small control program that each of these traps works.

The result is in `.build/hascs-focus/`: 160 pictures and `manifest.json` with the case, size and SHA-256 of
each. The names are `<count>_<state>_<theme>_<variant>.png`:

| Part | Values |
| --- | --- |
| count | `five`, `nine` |
| state | `idle-first`, `idle-ordinary`, `idle-last`, `hover-first`, `hover-ordinary`, `unavailable-first`, `unavailable-ordinary`, `reorder-first`, `reorder-ordinary`, `reorder-unavailable-first`, `reorder-unavailable-ordinary`, `drop-first`, `drop-ordinary`, `drop-selected`, `busy-first`, `busy-ordinary`, `success-first`, `success-ordinary`, `error-first`, `error-ordinary` |
| theme | `light`, `dark` |
| variant | `color`, `gray` |

`…-first` and `…-ordinary` name the selected tile; for `unavailable-…` they name the unavailable one. The
pictures of `success-…` show an even background: an offscreen picture does not have the system material
that covers the grid on the screen.

## Demo

```sh
swift run HAScS --scene-focus-demo                          # five or nine scenes, any state and theme
swift run HAScS --scene-focus-demo=nine/reorder-ordinary/dark   # start with one preset
BOBUKKIT_LANGUAGE=ru swift run HAScS --scene-focus-demo     # the panel in one language: en, uk, ru
```

The window has the production panel under three controls for the count, the state and the theme. The
controls use the preset names of the pictures, so they are not translated. `POST` counts the activation
requests that the mock server got since the preset started.

The keys work as in the app. Escape outside reordering starts the preset again, as if the panel was closed
and opened. A successful activation shows its confirmation for the usual time. In the `busy-…` presets the
request never ends; choose another preset. Settings do nothing. Closing the window quits the demo.

The demo exists only in debug builds. It is chosen before the normal app delegate, so the status item, the
real preferences, the Keychain, the import of old credentials and the network client are never created. A
wrong argument prints the list of presets and exits; it never starts the app. A release build refuses the
argument.

### What to look at

- The focus is clear at once on the wide first tile and on the others, in both themes, also with
  **System Settings → Accessibility → Display → Color filters → Grayscale**.
- It cannot be confused with hover, an unavailable scene, a drop target or the feedback of an activation.

### VoiceOver

1. Start `--scene-focus-demo=nine/unavailable-ordinary/light` and turn VoiceOver on (Command-F5).
2. Move through the tiles with Control-Option-arrows. Each says its name and number; scene 4 says that it is
   unavailable, and the scene with the outline that it is selected. `POST` stays 0.
3. Choose `reorder-unavailable-ordinary`. On a tile open the actions (Control-Option-Command-Space) and use
   "Move earlier" and "Move later". The number changes, the tile becomes the selected one, `POST` stays 0.
4. Choose `idle-first` and press Control-Option-Space on a tile. `POST` becomes 1 and the confirmation says
   that the request was sent, not that a device changed.

## Cleanup

The demo and the checks write no preferences. Only the pictures stay, in the ignored build folder:

```sh
rm -rf .build/hascs-focus
```
