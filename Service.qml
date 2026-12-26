import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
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
    sendBusy()
  }
  onScreenChanged: configure()

  function rowOf(id) {
    return panel ? panel.rowOf(id) : { top: 0, bottom: 0 }
  }
  function peek(id) {
    // Hovering doesn't pull windows from elsewhere, or start a second copy.
    if (elsewhere(id)) return
    var row = rowOf(id)
    lua("sideboard.peek(" + Config.toLua(id) + "," + row.top + "," + row.bottom + ",false)")
  }
  function togglePeek(id) {
    if (elsewhere(id)) {
      finder.widgetId = id
      finder.command = [pluginDir + "/bin/sideboard-window", playerOf(widgetsById[id]).dbusName]
      finder.running = true
    } else {
      toggleOwn(id)
    }
  }
  function toggleOwn(id) {
    var row = rowOf(id)
    lua("sideboard.toggle(" + Config.toLua(id) + "," + row.top + "," + row.bottom + ")")
  }

  // Whether a widget's player runs somewhere other than in the widget's own
  // window, as when the user started it themselves.
  function elsewhere(id) {
    var widget = widgetsById[id]
    return !!widget && widget.player !== "any" && !!playerOf(widget)
      && running.indexOf(id) === -1 && launching.indexOf(id) === -1
  }
  Process {
    id: finder
    property string widgetId: ""
    // A player without a window, such as a music daemon: open its widget's.
    onExited: function(code) { if (code !== 0) root.toggleOwn(widgetId) }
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

  // ------------------------------------------------------------- players

  function playerOf(widget) {
    return Config.pickPlayer(Mpris.players.values, widget ? widget.player : "")
  }

  // The widget whose window was started for its player, until that plays.
  property string starting: ""
  property bool playWhenReady: false
  readonly property var startingPlayer: starting !== "" ? playerOf(widgetsById[starting]) : null
  // It is on the bus before it has loaded what to play.
  readonly property bool startingReady: !!startingPlayer && startingPlayer.trackTitle !== "" && startingPlayer.canPlay
  readonly property bool startingDone: !!startingPlayer && startingPlayer.isPlaying
  onStartingReadyChanged: if (startingReady && playWhenReady) Qt.callLater(function() { if (root.startingReady) root.startingPlayer.play() })
  onStartingDoneChanged: if (startingDone) Qt.callLater(function() { root.starting = "" })
  Timer {
    interval: 20000
    running: root.starting !== ""
    onTriggered: root.starting = ""
  }

  // Starts a widget's window without showing it.
  function start(id, thenPlay) {
    playWhenReady = thenPlay
    starting = id
    lua("sideboard.start(" + Config.toLua(id) + ")")
  }
  // Plays what a widget's player has loaded, starting it first if need be.
  function play(id) {
    var widget = widgetsById[id]
    var player = playerOf(widget)
    if (player) player.play()
    else if (widget && widget.opens) start(id, true)
  }

  // A window that is playing isn't idle, however long it has been hidden.
  readonly property string busy: {
    var ids = []
    for (var id in widgetsById) {
      var player = widgetsById[id].player !== "any" ? playerOf(widgetsById[id]) : null
      if (player && player.isPlaying) ids.push(id)
    }
    return ids.join(" ")
  }
  property var sentBusy: []
  onBusyChanged: sendBusy()
  function sendBusy() {
    var ids = busy === "" ? [] : busy.split(" ")
    var code = sentBusy.filter(function(id) { return ids.indexOf(id) === -1 }).map(function(id) { return "sideboard.set_busy(" + Config.toLua(id) + ",false)" })
      .concat(ids.map(function(id) { return "sideboard.set_busy(" + Config.toLua(id) + ",true)" }))
    sentBusy = ids
    if (code.length > 0) lua("if sideboard then " + code.join(" ") + " end")
  }

  // ------------------------------------------------------------- commands

  // Runs a line from the config. `arg` came from a card's output, so it is
  // only ever "$1", never part of the line.
  function runLine(id, line, arg) {
    Quickshell.execDetached({
      command: ["env", "-u", "MALLOC_CONF", "PATH=" + commandPath, "SIDEBOARD_WIDGET=" + id, "bash", "-c", line, "sideboard", arg],
      workingDirectory: configDir
    })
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
    function start(id: string): string {
      if (!root.widgetsById[id] || !root.widgetsById[id].opens) return "no peek called " + id
      root.start(id, false)
      return "ok"
    }
    function play(id: string): string {
      if (!root.widgetsById[id] || !root.widgetsById[id].player) return "no player called " + id
      root.play(id)
      return "ok"
    }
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
