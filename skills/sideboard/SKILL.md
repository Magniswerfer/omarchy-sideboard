---
name: sideboard
description: Add, change or remove widgets in Sideboard, the widget bar at the side of this Omarchy desktop, and change the panel itself (side, width, delays). Use when the user asks for something in their sideboard, side panel, sidebar or widget bar - a small widget for a terminal program (podcasts, music, btop, lazygit), media controls, a live card (T3 Code threads, builds, weather, system load, anything a command can print), or a web app, terminal or agent that opens beside the panel (X, YouTube, Spotify, a dashboard).
---

# Sideboard

Sideboard is a bar of widgets at the edge of the screen that stays across workspaces. Everything in it comes from one file:

    ~/.config/omarchy/sideboard/config.json

Saving the file updates the panel at once. Edit it in place and keep what the user already has.

## A widget

A widget shows something, opens something, or both. Showing is the point: prefer a widget that answers the question or does the job in the panel, with the full program a click away, over a row that only opens a window.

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
| `openOn` | `click` if it shows something, else `hover` | What opens the window. Clicking the heading always works, and holds the window open until the next click |
| `keep` | `opened` | What happens to a hidden window. `opened`: starts on first use and stays running. `always`: starts with the desktop, so the first hover is instant. `never`: closes when hidden |
| `quitAfter` | 0 | Minutes a window may stay hidden before it closes to free its memory. The next use starts it again. `0` leaves it running. Never closes one whose `player` is playing |

A hidden web app holds a few hundred MB, so give pages that are only read, like X or a dashboard, a `quitAfter` of 10. Leave it out for anything that plays sound or holds work in progress, such as Spotify, YouTube or an agent. Use `always` only when the user wants that one ready.

**To show something**, use `command`, `player`, both, or `qml`.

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

`player` adds what a media player is on, with a progress bar and buttons. It is part of the player's name on the session bus, in any letter case: `busctl --user list | grep mpris` while it runs. `any` follows whichever is playing, and a widget with only that hides itself when nothing is. Buttons the player doesn't support stay away. If the widget also opens the player, pressing play starts it out of sight. A `command` beside it can say what would be resumed while the player isn't running:

```json
{ "resume": { "text": "Episode title", "detail": "Feed", "position": 630, "length": 5400, "arg": "17" }, "rows": [] }
```

Times are in seconds. Play then runs `rowCommand` with that `arg`, or starts the player if there is none.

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

## A widget for a terminal program

Give it `terminal`, so the program is a click away, and then find the best way to show what matters in it, in this order:

1. It plays something and answers to media keys: `player`.
2. It has a command that prints the same data: `lazygit` shows what `git status` prints, `btop` what `free` and `sensors` print.
3. It keeps its data in files or SQLite: read them, never write them. Open SQLite with `sqlite3 -readonly` and let it do the work in one query, as `bin/sideboard-hedgehog` in the plugin's folder does. Its layout can change with an update, so let errors show.

Keep it small: one value in the heading, about five rows, and a row's click does the obvious thing with it. Keep it cheap too, since it runs for as long as the desktop does. One query or call per run is right; a Python or Node start every few seconds is not. Both `command` and `rowCommand` have the widget's id in `$SIDEBOARD_WIDGET`, for the calls below.

## Check your work

Always run this after a change:

    omarchy-shell sideboard status

`errors` names every setting that was wrong; a widget with a mistake is left out. Each entry in `widgets` has its row count and its own `error`. Run a new command by hand first, and look at its output.

Other calls: `peek <id>` holds a window open or closes it, `close`, `quit <id>` ends a hidden window to free its memory, `refresh <id>`, `play <id>`, `start <id>` starts a window out of sight, `collapse`, `toggle`.

For a keyboard shortcut, add a line to `~/.config/hypr/bindings.lua`, on keys that `omarchy menu keybindings --print` shows are free:

    o.bind("SUPER + ALT + X", "X", "omarchy-shell sideboard peek x")

Glyphs by name:

    curl -s https://raw.githubusercontent.com/ryanoasis/nerd-fonts/master/glyphnames.json | jq -r 'to_entries[] | select(.key | test("^md-.*music")) | "\(.key) \(.value.char)"'

## Recipes

```json
{ "id": "podcasts", "title": "Podcasts", "icon": "󰦔", "player": "hedgehog", "command": "sideboard-hedgehog", "interval": 60, "rowCommand": "sideboard-hedgehog play \"$1\"", "terminal": "hedgehog", "width": 900, "height": 700, "quitAfter": 10 }
{ "id": "playing", "title": "Now playing", "icon": "󰝚", "player": "any" }
{ "id": "youtube", "title": "YouTube", "icon": "󰗃", "url": "https://www.youtube.com/", "width": 900, "height": 700 }
{ "id": "spotify", "title": "Spotify", "icon": "󰓇", "url": "https://open.spotify.com/", "width": 900, "height": 800, "keep": "always" }
{ "id": "agent", "title": "Agent", "icon": "󰚩", "terminal": "omarchy-agent --inline", "cwd": "~/Work", "width": 820, "height": 1000 }
{ "id": "system", "title": "System", "icon": "󰍛", "command": "uptime -p; free -h | awk '/^Mem/ {print \"Memory \" $3 \" of \" $2}'", "interval": 10, "terminal": "btop", "width": 1100 }
```

Audio keeps playing while a window is hidden, so YouTube and Spotify work as background players. The last recipe does both: it shows a card, and clicking its heading opens btop.
