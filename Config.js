.pragma library

// Everything about config.json that needs no QML: reading it, saying what is
// wrong with it, and turning it into what Hyprland and the cards need. Pure, so
// tests/config.test.mjs can run it in Node.

var TONES = ["accent", "warning", "urgent", "muted"]
var KEEP = ["always", "opened", "never"]
var MAX_ROWS = 40
var MAX_TEXT = 300

var PANEL_KEYS = ["$schema", "side", "width", "collapsed", "reserve", "opacity", "monitor", "gap", "openDelay", "closeDelay", "widgets"]
var WIDGET_KEYS = ["id", "title", "icon", "command", "interval", "rowCommand", "player", "qml", "url", "terminal", "cwd", "app", "match", "width", "height", "keep", "quitAfter", "openOn", "enabled"]

function isObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value)
}

function parse(text) {
  var errors = []
  var raw
  try {
    raw = JSON.parse(text)
  } catch (e) {
    return { ok: false, raw: null, config: null, errors: ["config.json is not valid JSON: " + e.message] }
  }
  if (!isObject(raw)) return { ok: false, raw: null, config: null, errors: ["config.json must be an object"] }

  function number(source, key, fallback, min, max, where) {
    var value = source[key]
    if (value === undefined) return fallback
    if (typeof value !== "number" || !isFinite(value) || value < min || value > max) {
      errors.push(where + key + " must be a number from " + min + " to " + max)
      return fallback
    }
    return value
  }
  function flag(source, key, fallback, where) {
    var value = source[key]
    if (value === undefined) return fallback
    if (typeof value !== "boolean") {
      errors.push(where + key + " must be true or false")
      return fallback
    }
    return value
  }
  function choice(source, key, options, where) {
    var value = source[key]
    if (value === undefined) return options[0]
    if (options.indexOf(value) === -1) {
      errors.push(where + key + " must be one of " + options.join(", "))
      return options[0]
    }
    return value
  }
  function string(source, key, where) {
    var value = source[key]
    if (value === undefined) return ""
    if (typeof value !== "string") {
      errors.push(where + key + " must be a string")
      return ""
    }
    return value.trim()
  }
  function unknown(source, known, where) {
    for (var key in source)
      if (known.indexOf(key) === -1) errors.push(where + "unknown setting " + key)
  }

  unknown(raw, PANEL_KEYS, "")
  var config = {
    side: choice(raw, "side", ["left", "right"], ""),
    width: Math.round(number(raw, "width", 320, 200, 900, "")),
    collapsed: flag(raw, "collapsed", false, ""),
    reserve: flag(raw, "reserve", true, ""),
    opacity: number(raw, "opacity", 1, 0, 1, ""),
    monitor: string(raw, "monitor", ""),
    gap: Math.round(number(raw, "gap", 10, 0, 100, "")),
    openDelay: Math.round(number(raw, "openDelay", 180, 0, 5000, "")),
    closeDelay: Math.round(number(raw, "closeDelay", 400, 0, 10000, "")),
    widgets: []
  }

  var list = raw.widgets === undefined ? [] : raw.widgets
  if (!Array.isArray(list)) {
    errors.push("widgets must be a list")
    list = []
  }
  var seen = {}
  for (var i = 0; i < list.length; i++) {
    var source = list[i]
    if (!isObject(source)) {
      errors.push("widget " + (i + 1) + " must be an object")
      continue
    }
    var id = source.id
    // Also part of an app id, a window tag and a Lua string.
    if (typeof id !== "string" || !/^[a-z][a-z0-9-]{0,39}$/.test(id)) {
      errors.push("widget " + (i + 1) + " needs an id of lowercase letters, digits and dashes, starting with a letter")
      continue
    }
    if (seen[id]) {
      errors.push(id + ": another widget has the same id")
      continue
    }
    seen[id] = true
    var where = id + ": "
    if (!flag(source, "enabled", true, where)) continue
    unknown(source, WIDGET_KEYS, where)

    var widget = {
      id: id,
      title: string(source, "title", where) || id.charAt(0).toUpperCase() + id.slice(1),
      icon: string(source, "icon", where),
      command: string(source, "command", where),
      interval: number(source, "interval", 30, 1, 86400, where),
      rowCommand: string(source, "rowCommand", where),
      player: string(source, "player", where).toLowerCase(),
      qml: string(source, "qml", where),
      url: string(source, "url", where),
      terminal: string(source, "terminal", where),
      cwd: string(source, "cwd", where),
      app: string(source, "app", where),
      match: string(source, "match", where),
      width: Math.round(number(source, "width", source.terminal ? 760 : 480, 160, 4000, where)),
      height: Math.round(number(source, "height", 900, 0, 4000, where)),
      keep: choice(source, "keep", ["opened", "always", "never"], where),
      quitAfter: number(source, "quitAfter", 0, 0, 1440, where),
      openOn: choice(source, "openOn", source.command || source.player || source.qml ? ["click", "hover"] : ["hover", "click"], where)
    }
    var opens = [widget.url, widget.terminal, widget.app].filter(function(value) { return value !== "" })
    if (opens.length > 1) {
      errors.push(where + "use only one of url, terminal and app")
      continue
    }
    if (widget.command && widget.qml) {
      errors.push(where + "use either command or qml, not both")
      continue
    }
    if (opens.length === 0 && !widget.command && !widget.player && !widget.qml) {
      errors.push(where + "needs something to show (command, player or qml) or to open (url, terminal or app)")
      continue
    }
    if (widget.url && !hostOf(widget.url)) {
      errors.push(where + "url must be a full http or https address")
      continue
    }
    if (widget.app && !widget.match) {
      errors.push(where + "app needs match, a regular expression for its window class (see hyprctl clients)")
      continue
    }
    if (widget.qml && !/\.qml$/.test(widget.qml)) {
      errors.push(where + "qml must be the path of a .qml file")
      continue
    }
    widget.opens = opens.length === 1
    config.widgets.push(widget)
  }
  return { ok: true, raw: raw, config: config, errors: errors }
}

function hostOf(url) {
  var match = /^https?:\/\/([a-z0-9.-]+)(:\d+)?([\/?#][^\s]*)?$/i.exec(url)
  return match ? match[1].toLowerCase() : ""
}

function escapeRegex(text) {
  return text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
}

function shellQuote(text) {
  return "'" + String(text).replace(/'/g, "'\\''") + "'"
}

// "~/x" with the home left for the shell to fill in, the rest quoted.
function shellPath(path) {
  if (path === "~") return '"$HOME"'
  if (path.indexOf("~/") === 0) return '"$HOME"/' + shellQuote(path.slice(2))
  return shellQuote(path)
}

// How to start a widget's window and how to know it when it arrives.
function peekOf(widget) {
  var command, match = widget.match
  if (widget.url) {
    command = "omarchy-launch-webapp " + shellQuote(widget.url)
    // Chromium names a web app's window <browser>-<host>_<path>-<profile>.
    match = match || "^[a-z]+-" + escapeRegex(hostOf(widget.url)) + "_.*$"
  } else if (widget.terminal) {
    var appId = "org.omarchy.sideboard." + widget.id
    command = (widget.cwd ? "cd " + shellPath(widget.cwd) + " && " : "")
      + "omarchy-launch-tui --app-id=" + appId + " --title=" + shellQuote(widget.title)
      + " bash -c " + shellQuote(widget.terminal)
    match = match || "^" + escapeRegex(appId) + "$"
  } else {
    command = (widget.cwd ? "cd " + shellPath(widget.cwd) + " && " : "") + widget.app
  }
  return { command: command, match: match, width: widget.width, height: widget.height, keep: widget.keep, quit_after: widget.quitAfter * 60 }
}

function engineConfig(config, monitor) {
  var peeks = {}, order = []
  for (var i = 0; i < config.widgets.length; i++) {
    var widget = config.widgets[i]
    if (!widget.opens) continue
    peeks[widget.id] = peekOf(widget)
    order.push(widget.id)
  }
  return { side: config.side, gap: config.gap, close_delay: config.closeDelay, monitor: monitor, order: order, peeks: peeks }
}

// Lua source for a JSON-like value. Strings escape every byte that could end
// or change the literal.
function toLua(value) {
  if (typeof value === "string")
    return '"' + value.replace(/["\\\x00-\x1f\x7f]/g, function(c) {
      return "\\" + ("00" + c.charCodeAt(0)).slice(-3)
    }) + '"'
  if (typeof value === "number") return isFinite(value) ? String(value) : "0"
  if (typeof value === "boolean") return String(value)
  if (Array.isArray(value)) return "{" + value.map(toLua).join(",") + "}"
  if (isObject(value))
    return "{" + Object.keys(value).map(function(key) { return "[" + toLua(key) + "]=" + toLua(value[key]) }).join(",") + "}"
  return "nil"
}

function clip(value) {
  if (typeof value === "number") value = String(value)
  if (typeof value !== "string") return ""
  // Control characters could break out of a one-line label.
  value = value.replace(/[\x00-\x1f\x7f]+/g, " ").trim()
  return value.length > MAX_TEXT ? value.slice(0, MAX_TEXT - 1) + "…" : value
}

function seconds(value) {
  return typeof value === "number" && isFinite(value) && value > 0 ? value : 0
}

// 75 -> "1:15", 3675 -> "1:01:15"
function clock(value) {
  var total = Math.floor(seconds(value))
  var parts = [Math.floor(total / 3600), Math.floor(total / 60) % 60, total % 60]
  if (parts[0] === 0) parts.shift()
  return parts.map(function(part, i) { return i > 0 && part < 10 ? "0" + part : String(part) }).join(":")
}

// The media player a widget is about, from its names on the session bus. "any"
// is whichever plays, or else the first there is.
function pickPlayer(players, wanted) {
  if (!wanted) return null
  var found = players.filter(function(player) {
    // playerctld and the like repeat what another player already says.
    if (/\.playerctld$/.test(player.dbusName || "")) return false
    if (wanted === "any") return true
    return [player.dbusName, player.desktopEntry, player.identity].some(function(name) {
      return String(name || "").toLowerCase().indexOf(wanted) !== -1
    })
  })
  for (var i = 0; i < found.length; i++) if (found[i].isPlaying) return found[i]
  return found.length > 0 ? found[0] : null
}

// What a card shows, from what its command printed: JSON, or plain lines.
function card(output) {
  var text = String(output || "").trim()
  var out = { value: "", alert: false, hidden: false, empty: "", rows: [], resume: null }
  var data = null
  if (text.charAt(0) === "{") {
    try {
      data = JSON.parse(text)
    } catch (e) {
      // Not JSON after all: shown as it is.
    }
  }
  if (!isObject(data)) {
    out.rows = text === "" ? [] : text.split("\n").slice(0, MAX_ROWS).map(function(line) {
      return { text: clip(line), detail: "", tone: "", arg: "" }
    })
    return out
  }
  out.value = clip(data.value)
  out.alert = data.alert === true
  out.hidden = data.hidden === true
  out.empty = clip(data.empty)
  if (isObject(data.resume) && clip(data.resume.text)) {
    out.resume = {
      text: clip(data.resume.text),
      detail: clip(data.resume.detail),
      position: seconds(data.resume.position),
      length: seconds(data.resume.length),
      arg: typeof data.resume.arg === "string" ? data.resume.arg.slice(0, 2000) : ""
    }
  }
  var rows = Array.isArray(data.rows) ? data.rows.slice(0, MAX_ROWS) : []
  for (var i = 0; i < rows.length; i++) {
    var row = isObject(rows[i]) ? rows[i] : { text: rows[i] }
    out.rows.push({
      text: clip(row.text),
      detail: clip(row.detail),
      tone: TONES.indexOf(row.tone) === -1 ? "" : row.tone,
      arg: typeof row.arg === "string" ? row.arg.slice(0, 2000) : ""
    })
  }
  return out
}
