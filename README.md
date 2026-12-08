# omarchy-familiar

A layer for [Omarchy](https://omarchy.org) that makes it look and work like
Windows, so people coming from Windows feel at home on day one. It keeps what
makes Omarchy good (a fast, private, well-built Arch Linux desktop with no
telemetry or ads) and swaps the tiling-first workflow for a familiar one.

It installs on top of a normal Omarchy install, keeps Omarchy's own updates,
and uninstalls cleanly.

![Dragging windows to the screen edges, with an outline showing where each will snap, then opening the Start menu and the tray pop-up](docs/demo.gif)

| Snap preview | Snapped |
|---|---|
| ![An outline showing where a dragged window will snap](docs/preview.jpg) | ![Three windows snapped to a half and two quarters](docs/snapped.jpg) |
| **Start menu** | **Tray pop-up** |
| ![The Start menu open over the taskbar](docs/start.jpg) | ![The hidden-icons pop-up above the taskbar](docs/tray.jpg) |

## What you get

- **Taskbar at the bottom**: pinned apps plus one icon per open window. Click
  to switch, click the active one to minimize, right-click for pin, minimize
  and close.
- **Start menu**: tap the Windows (Super) key or click the Start button. It has
  pinned apps, *All apps*, search, Omarchy settings, and power options.
- **System tray with a pop-up**: hidden icons live behind the **^** arrow
  in a pop-up grid, like Windows.
- **Quick Settings**: one button for Wi-Fi, Bluetooth, sound, brightness,
  night light, do-not-disturb and battery.
- **Windows the Windows way**: floating and resizable, with title bars that
  show the app name at the top left and minimize/maximize/close at the right.
  There is one desktop instead of workspaces.
- **Drag to snap**: drag a window by its title bar to the left or right edge
  for half the screen, to a corner for a quarter, or to the top to maximize.
  An outline shows where it will land before you let go. Drag it away again
  and it gets its old size back.
- **Familiar keys**:

  | Key | Does |
  |---|---|
  | Super (tap) | Start menu |
  | Super + ← / → | Snap to the left / right half |
  | Super + ↑ / ↓ | Maximize / restore, then minimize |
  | Super + D | Show the desktop (again to bring windows back) |
  | Super + E | Files |
  | Super + M | Minimize |

- **Enterprise theme**: dark, flat and square, with a Windows-blue accent,
  Fluent-style animations, a sans-serif UI font and optional flat Fluent icons.

## Install

On an Omarchy 4.6+ desktop, in a terminal:

```bash
git clone https://github.com/swperb/omarchy-familiar
cd omarchy-familiar
./install.sh
```

Run it as yourself, not with `sudo`. It asks for your password only if you
choose the Fluent icons, which come from the AUR. Options:
`--yes` (no questions), `--no-icons`, `--icons`.

Run `./install.sh` again to update.

## Uninstall

```bash
./uninstall.sh
```

This puts back the bar, theme, icons and window settings you had before.

## Turning parts off

Each of these goes in `~/.config/hypr/hyprland.lua`, above the
`require("hypr.familiar")` line at the end:

```lua
familiar_bindings = false   -- keep Omarchy's keyboard shortcuts
familiar_gestures = false   -- keep Omarchy's workspace swipes
familiar_look = false       -- keep Omarchy's gaps, borders and animations
familiar_titlebars = false  -- keep Omarchy's title bars
familiar_snap_drag = false  -- no snapping when a window is dragged to an edge
```

Bar widgets can be moved, added or removed like any other Omarchy widget.

## What it changes

| Where | What |
|---|---|
| `~/.config/hypr/familiar.lua` | Shortcuts, snapping, gestures, look, title bars. Loaded by one line at the end of `hyprland.lua` |
| `~/.config/omarchy/shell.json` | Bar at the bottom, taskbar layout, dock off |
| `~/.config/omarchy/plugins/familiar.*` | Start button, Start menu, taskbar, tray, Quick Settings, snap preview |
| `~/.config/omarchy/themes/enterprise` | The theme. Its wallpapers are downloaded from Wallhaven at install time |
| `~/.config/fontconfig/conf.d/40-familiar-shell-sans.conf` | Sans-serif font for the shell only |
| `~/.local/share/omarchy-familiar` | Window helper scripts |
| `~/.local/state/omarchy-familiar` | What you had before, for uninstall |

Nothing in `/usr/share/omarchy` is touched.

## Known gaps

- The tray and Start button are adapted from Omarchy's own widgets. A big
  Omarchy update can need a matching update here.

## License

MIT. Parts are derived from Omarchy (MIT). Not affiliated with Omarchy,
Basecamp or Microsoft. "Windows" is a trademark of Microsoft.
