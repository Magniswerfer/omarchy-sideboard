import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "Config.js" as Config

// Owns the config, the engine inside Hyprland and the IPC target. Panel.qml
// draws what this knows.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string home: Quickshell.env("HOME")
  readonly property string pluginDir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/$/, ""))
  readonly property string configDir: (Quickshell.env("XDG_CONFIG_HOME") || home + "/.config") + "/omarchy/sideboard"
  readonly property string configPath: configDir + "/config.json"
  readonly property string commandPath: pluginDir + "/bin:" + Quickshell.env("PATH")
  readonly property bool locked: !!shell && shell.sessionLocked === true

  property var rawConfig: null
  property var config: null
  property var errors: []
  property bool shown: true

  // What the engine last said about peeks.
  property string openPeek: ""
  property bool held: false
  property var launching: []
  property var running: []

  readonly property var widgetsById: {
    var map = ({})
    var list = config ? config.widgets : []
    for (var i = 0; i < list.length; i++) map[list[i].id] = list[i]
    return map
  }
  readonly property var screen: {
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++)
      if (config && screens[i].name === config.monitor) return screens[i]
    return screens.length > 0 ? screens[0] : null
  }

  // ------------------------------------------------------------- config

  function load(text) {
    var parsed = Config.parse(text)
    errors = parsed.errors
    // A file caught half-written or with a typo keeps the last good panel up.
    if (!parsed.ok) return
    rawConfig = parsed.raw
    config = parsed.config
    configure()
  }

  // Changes settings from the panel itself, keeping everything else in the file.
  function saveSettings(changes) {
    if (!rawConfig) return
    var next = JSON.parse(JSON.stringify(rawConfig))
    for (var key in changes) next[key] = changes[key]
    configFile.setText(JSON.stringify(next, null, 2) + "\n")
    load(JSON.stringify(next))
  }

  FileView {
    id: configFile
    path: root.configPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.load(text())
    onLoadFailed: function(error) {
      if (error === FileViewError.FileNotFound) firstConfig.running = true
      else root.errors = ["Can't read " + root.configPath]
    }
  }
  Process {
    id: firstConfig
    command: ["bash", "-c", "mkdir -p \"$2/widgets\" && cp -n \"$1/examples/config.json\" \"$2/config.json\"", "sideboard", root.pluginDir, root.configDir]
    onExited: configFile.reload()
  }

  // ------------------------------------------------------------- engine

  function lua(code) {
    Hyprland.dispatch("function() " + code + " end")
  }

  function configure() {
    if (!config || !screen) return
    var values = Config.toLua(Config.engineConfig(config, screen.name))
    lua("if not sideboard then dofile(" + Config.toLua(pluginDir + "/hypr/sideboard.lua") + ") end sideboard.configure(" + values + ")")
  }
  onScreenChanged: configure()

  function rowOf(id) {
    return panel ? panel.rowOf(id) : { top: 0, bottom: 0 }
  }
  function peek(id) {
    var row = rowOf(id)
    lua("sideboard.peek(" + Config.toLua(id) + "," + row.top + "," + row.bottom + ",false)")
  }
  function togglePeek(id) {
    var row = rowOf(id)
    lua("sideboard.toggle(" + Config.toLua(id) + "," + row.top + "," + row.bottom + ")")
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      // A reload starts Hyprland's Lua afresh, without the engine.
      if (event.name === "configreloaded") root.configure()
      if (event.name !== "custom" || event.data.indexOf("sideboard>>") !== 0) return
      try {
        var state = JSON.parse(event.data.slice("sideboard>>".length))
        root.openPeek = state.open
        root.held = state.held
        root.launching = state.launching
        root.running = state.running
      } catch (e) {
        console.warn("sideboard: unreadable engine state", event.data)
      }
    }
  }

  Component.onCompleted: {
    // Always the engine this version ships, even over one still running.
    lua("dofile(" + Config.toLua(pluginDir + "/hypr/sideboard.lua") + ")")
    configure()
  }
  Component.onDestruction: lua("if sideboard then sideboard.detach() end")

  // ------------------------------------------------------------- commands

  // Runs a line from the config. `arg` came from a card's output, so it is
  // only ever "$1", never part of the line.
  function runLine(line, arg) {
    Quickshell.execDetached(["env", "-u", "MALLOC_CONF", "PATH=" + commandPath, "bash", "-c", line, "sideboard", arg])
  }

  function changeWithAgent() {
    Quickshell.execDetached(["omarchy-agent-prompt",
      "Read " + pluginDir + "/skills/sideboard/SKILL.md, then ask me what I want to add or change in my Sideboard panel."])
  }

  signal refreshRequested(string id)

  ShellIpc {
    target: "sideboard"

    function toggle(): void { root.shown = !root.shown }
    function collapse(): void { if (root.config) root.saveSettings({ collapsed: !root.config.collapsed }) }
    function peek(id: string): string {
      if (!root.widgetsById[id] || !root.widgetsById[id].opens) return "no peek called " + id
      root.togglePeek(id)
      return "ok"
    }
    function close(): void { root.lua("sideboard.close()") }
    function quit(id: string): void { root.lua("sideboard.quit(" + Config.toLua(id) + ")") }
    function refresh(id: string): void { root.refreshRequested(id) }
    function status(): string {
      return JSON.stringify({
        config: root.configPath,
        errors: root.errors,
        shown: root.shown,
        open: root.openPeek,
        held: root.held,
        launching: root.launching,
        running: root.running,
        widgets: root.panel ? root.panel.report() : []
      }, null, 2)
    }
  }

  // One panel, made anew for the screen it is on: unplugging a screen, or
  // turning it off, closes its windows for good.
  readonly property var panel: panels.instances.length > 0 ? panels.instances[0] : null
  Variants {
    id: panels
    model: root.shown && root.config !== null && root.screen !== null ? [root.screen] : []
    Panel {
      required property var modelData
      service: root
      screen: modelData
    }
  }
}
