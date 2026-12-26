---
name: sideboard
description: Add, change or remove widgets in Sideboard, the side panel on this Omarchy desktop, and change the panel itself (side, width, delays). Use when the user asks for something in their sideboard, side panel or sidebar - a web app that opens on hover (X, YouTube, Spotify, a dashboard), a terminal or agent that opens on hover, or a live card (T3 Code threads, builds, weather, system load, anything a command can print).
---

# Sideboard

Sideboard is a panel at the edge of the screen that stays across workspaces. Everything in it comes from one file:

    ~/.config/omarchy/sideboard/config.json

Saving the file updates the panel at once. Edit it in place and keep what the user already has.

## A widget

A widget shows something, opens something, or both.

```json
{ "id": "x", "title": "X", "icon": "𝕏", "url": "https://x.com/", "width": 520, "height": 0, "quitAfter": 10 }
```

| Setting | Meaning |
|---|---|
| `id` | Required and unique: lowercase letters, digits and dashes, starting with a letter |
| `title`, `icon` | Its row in the panel. `icon` is one Nerd Font glyph |
| `enabled` | `false` leaves it out without deleting it |

**To open a window**, use one of:

| Setting | Opens |
|---|---|
| `url` | A web app, in the user's own browser profile, so they stay signed in |
| `terminal` | A shell command in their terminal, with `cwd` as its folder if given. The window closes when the command ends |
| `app` | Any other program. Also needs `match`, a regular expression for its window class: start it once and read the class from `hyprctl clients` |

and, if the defaults don't fit:

| Setting | Default | Meaning |
|---|---|---|
| `width`, `height` | 480 (terminal: 760), 900 | In pixels. Height `0` is the full height |
| `openOn` | `hover` | `click` opens only on a click. Clicking always holds the window open until the next click |
| `keep` | `opened` | What happens to a hidden window. `opened`: starts on first use and stays running. `always`: starts with the desktop, so the first hover is instant. `never`: closes when hidden |
| `quitAfter` | 0 | Minutes a window may stay hidden before it closes to free its memory. The next hover starts it again. `0` leaves it running |

A hidden web app holds a few hundred MB, so give pages that are only read, like X or a dashboard, a `quitAfter` of 10. Leave it out for anything that plays sound or holds work in progress, such as Spotify, YouTube or an agent. Use `always` only when the user wants that one ready.

**To show something**, use one of `command` or `qml`.

`command` runs in bash every `interval` seconds (default 30), in the config folder, for at most 30 seconds. What it prints is the card. Plain text is one row per line. JSON gives more:

```json
{
  "value": "3 open",
  "alert": true,
  "rows": [
    { "text": "Fix login", "detail": "webshop · 5m", "tone": "warning", "arg": "142" }
  ],
  "empty": "Nothing to review",
  "hidden": false
}
```

- `value` sits at the right of the heading. `alert` colors it and the icon.
- `tone` is `accent`, `warning`, `urgent` or `muted`.
- `hidden` takes the whole widget out of the panel for now.
- With `rowCommand` in the config, clicking a row runs that command with the row's `arg` as `"$1"`. Always quote it. Never build a command from output any other way.
- At most 40 rows. A failing command shows the last line it wrote to stderr.

Put anything longer than a line in a script in `~/.config/omarchy/sideboard/widgets/`, make it executable, and call it as `./widgets/name`. Fetch over HTTPS with a timeout (`curl -fsS --max-time 10`), and pick an interval the service is fine with. Never write a key or password into the config or a script: read it from where the user already keeps it.

`qml` is the path of a QML file, from the config folder, for what rows can't show: a graph, album art, buttons. Prefer `command`. The file runs inside the desktop shell, so an endless loop in it freezes the bar.

```qml
import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons

Text {
  property var widget: null // its entry in the config, set after loading
  SystemClock { id: clock; precision: SystemClock.Minutes }
  textFormat: Text.PlainText
  text: Qt.formatTime(clock.date, "HH:mm")
  color: Commons.Color.foreground
  font.family: Style.font.family
  font.pixelSize: Style.font.displayLarge
}
```

It gets the panel's width and sets its own height. Colors come from `Commons.Color` (with the prefix: a bare `Color` is something else in QtQuick) and sizes from `Style`, so it follows the theme. Use `Text.PlainText` for anything that isn't your own text. It can't take keyboard input; use a `terminal` or `url` window for that.

## The panel

| Setting | Default | Meaning |
|---|---|---|
| `side` | `left` | or `right` |
| `width` | 320 | 200 to 900. The user can also drag the edge |
| `collapsed` | `false` | Icons only |
| `reserve` | `true` | Windows tile beside the panel. `false` lets it float over them |
| `opacity` | 1 | Below 1, the wallpaper shows through, blurred if blur is on |
| `monitor` | first | A name from `hyprctl monitors` |
| `gap` | 10 | Between the panel and an opened window |
| `openDelay`, `closeDelay` | 180, 400 | Milliseconds of hovering, and of having left |

## Check your work

Always run this after a change:

    omarchy-shell sideboard status

`errors` names every setting that was wrong; a widget with a mistake is left out. Each entry in `widgets` has its row count and its own `error`. Run a new command by hand first, and look at its output.

Other calls: `peek <id>` holds a window open or closes it, `close`, `quit <id>` ends a hidden window to free its memory, `refresh <id>`, `collapse`, `toggle`.

For a keyboard shortcut, add a line to `~/.config/hypr/bindings.lua`, on keys that `omarchy menu keybindings --print` shows are free:

    o.bind("SUPER + ALT + X", "X", "omarchy-shell sideboard peek x")

Glyphs by name:

    curl -s https://raw.githubusercontent.com/ryanoasis/nerd-fonts/master/glyphnames.json | jq -r 'to_entries[] | select(.key | test("^md-.*music")) | "\(.key) \(.value.char)"'

## Recipes

```json
{ "id": "youtube", "title": "YouTube", "icon": "󰗃", "url": "https://www.youtube.com/", "width": 900, "height": 700 }
{ "id": "spotify", "title": "Spotify", "icon": "󰓇", "url": "https://open.spotify.com/", "width": 900, "height": 800, "keep": "always" }
{ "id": "agent", "title": "Agent", "icon": "󰚩", "terminal": "omarchy-agent --inline", "cwd": "~/Work", "width": 820, "height": 1000 }
{ "id": "system", "title": "System", "icon": "󰍛", "command": "uptime -p; free -h | awk '/^Mem/ {print \"Memory \" $3 \" of \" $2}'", "interval": 10, "terminal": "btop", "width": 1100 }
```

Audio keeps playing while a window is hidden, so YouTube and Spotify work as background players. The last recipe does both: it shows a card, and hovering it opens btop.
