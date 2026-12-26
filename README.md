# Sideboard

A bar of widgets at the side of your [Omarchy](https://omarchy.org) desktop, the same on every workspace. Play your podcasts, follow your agents, see your builds, and open the full program from its widget when you need more.

![The panel with podcasts, agent threads and builds, and the podcast player opened from its widget](docs/widgets.png)

- **Widgets** show whatever a command prints, and control anything that plays: music, podcasts, a video in the browser.
- **Terminal programs** get a small widget of their own. The program itself runs out of sight until you click the widget's heading.
- **Web apps, agents and other programs** can sit there as a plain row. Hover it and its window opens beside the panel; move away and it hides, still running.
- **Click** a heading or a row to hold its window open, also when you switch workspace. Click again to close it.
- **Ask your agent** to change it. The **+** button starts the agent you set up in Omarchy with instructions for Sideboard.

Web apps open in your own browser profile, so you stay signed in. Everything follows your Omarchy theme.

## Install

    omarchy plugin add https://github.com/Magniswerfer/omarchy-sideboard.git --enable

Built and tested on Omarchy 4.6 with Hyprland 0.57 and its Lua config. Web apps need a Chromium-based browser.

It starts with three widgets: [T3 Code](https://t3.codes) threads, your agent, and X. The T3 Code card hides itself if you don't use T3 Code.

To remove it:

    omarchy plugin remove magniswerfer.sideboard

Your settings stay in `~/.config/omarchy/sideboard`.

## Make it yours

Drag the panel's edge to resize it, and use the arrow at the bottom to collapse it to icons. Hovering an icon then shows its widget.

![The panel collapsed to icons, with a widget shown beside it](docs/collapsed.png)

Everything else is in `~/.config/omarchy/sideboard/config.json`. Saving the file updates the panel at once, and mistakes are named at the bottom of the panel.

```json
{
  "side": "left",
  "width": 320,
  "widgets": [
    { "id": "x", "title": "X", "icon": "𝕏", "url": "https://x.com/", "width": 520, "height": 0 },
    { "id": "youtube", "title": "YouTube", "icon": "󰗃", "url": "https://www.youtube.com/", "width": 900, "height": 700 },
    { "id": "agent", "title": "Agent", "icon": "󰚩", "terminal": "omarchy-agent --inline", "cwd": "~/Work" },
    { "id": "disk", "title": "Disk", "icon": "󰋊", "command": "df -h --output=avail / | tail -1", "interval": 60 }
  ]
}
```

A widget shows the output of a `command`, the controls of a media `player`, or a `qml` file of your own. It opens a `url`, a `terminal` command or an `app`. It can do both: system load that opens btop, for example.

[skills/sideboard/SKILL.md](skills/sideboard/SKILL.md) documents every setting, with recipes. It is written for coding agents and reads fine for people. To let your agent find it without the **+** button:

    ln -s ~/.config/omarchy/plugins/magniswerfer.sideboard/skills/sideboard ~/.agents/skills/

Claude Code looks in `~/.claude/skills/` instead.

## Podcasts with hedgehog

[hedgehog](https://github.com/poletaevvlad/Hedgehog) is a podcast player for the terminal. Its widget has what you are listening to, the controls, and what to hear next:

```json
{ "id": "podcasts", "title": "Podcasts", "icon": "󰦔", "player": "hedgehog", "command": "sideboard-hedgehog", "interval": 60, "rowCommand": "sideboard-hedgehog play \"$1\"", "terminal": "hedgehog", "width": 900, "height": 700, "quitAfter": 10 }
```

Press play and hedgehog starts out of sight and goes on where you left it. `quitAfter` closes it ten minutes after you pause. Clicking another episode restarts hedgehog, since it can't be told to switch.

Other terminal programs work the same way. If one can be controlled with media keys, `"player": "its-name"` is all it takes. For the rest, write a `command` that prints what the widget should say, or have your agent write it.

## Shortcuts

    omarchy-shell sideboard peek x        # hold X open, or close it
    omarchy-shell sideboard play podcasts # play, starting the player out of sight
    omarchy-shell sideboard close
    omarchy-shell sideboard collapse      # icons only, and back
    omarchy-shell sideboard toggle        # hide the panel, and show it
    omarchy-shell sideboard quit x        # end a hidden window
    omarchy-shell sideboard status        # settings with mistakes, failing commands

Put one on a key in `~/.config/hypr/bindings.lua`:

    o.bind("SUPER + ALT + X", "X", "omarchy-shell sideboard peek x")

## Good to know

- Hidden windows keep running, so music keeps playing. Each web app also holds a few hundred MB. `"quitAfter": 10` closes a window once it has been hidden for ten minutes, as the X widget does from the start, and `"keep": "never"` closes it at once. A window whose `player` is playing is left alone.
- The panel itself costs next to nothing: it only does work when a card refreshes or a window is open.
- A window you tile yourself becomes an ordinary window. The next hover starts a new one.
- If you disable the plugin, windows it was hiding come back to your workspace after about ten seconds.
- `command`, `rowCommand`, `terminal`, `app` and `qml` run with your permissions. Read a config from someone else before you use it.
- The T3 Code and hedgehog widgets read those programs' local databases, read-only, and send nothing anywhere. Those are not public interfaces, so an update can break the widget. To switch episode, the hedgehog widget also changes the file where hedgehog keeps which one it had open.

## How it works

The panel is a plugin for the Omarchy shell, written in QML. The part that opens, places and hides windows is [a small Lua engine](hypr/sideboard.lua) that runs inside Hyprland, where it knows the pointer and every window without starting processes. Hidden windows sit on a special workspace and are tagged, so they survive a shell restart or a config reload.

To work on it, clone the repo and link it in place of an installed copy:

    ln -s "$PWD" ~/.config/omarchy/plugins/magniswerfer.sideboard
    omarchy-shell shell rescanPlugins
    omarchy plugin enable magniswerfer.sideboard
    node --test tests/

## License

[MIT](LICENSE)
