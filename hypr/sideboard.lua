-- Sideboard's peek engine. It runs inside Hyprland, which knows where the
-- pointer and every window are without a process per question.
--
-- A peek is an ordinary window. While hidden it is parked on a special
-- workspace nobody opens; while shown it floats, pinned, beside the panel.
-- The shell plugin installs this file with `hyprctl eval` and again after every
-- config reload, since a reload starts Hyprland's Lua afresh. Windows carry a
-- tag, so a fresh engine finds the ones an earlier one left.

local PARK = "special:sideboard"
local TAG = "sideboard-" -- on a peek's window for as long as it is one
local ARRIVING = "arriving-sideboard-" -- put there by the rule of the launch it belongs to
local TICK = 60 -- ms between looks at the pointer while a peek is open
local QUIT_CHECK = 30000 -- ms between looks for peeks hidden long enough to close
local LAUNCH_TIMEOUT = 25000 -- ms to wait for a peek's window

if type(rawget(_G, "sideboard")) == "table" and sideboard.stop then
  sideboard.stop()
end

local S = {}
sideboard = S

local conf = { peeks = {}, order = {}, side = "left", gap = 10, close_delay = 400, monitor = "" }
local windows = {} -- peek id -> window address
local rules = {} -- peek id -> the window rule that is on only while it launches
local launching = {} -- peek id -> ms since its command ran
local hidden_since = {} -- peek id -> when it was hidden, in seconds
local busy = {} -- peek ids that are playing something, which quit_after leaves alone
local open = nil -- { id, held, top, bottom, away, shown, beside }
local subscriptions = {}
local tick_timer, launch_timer, quit_timer, detach_timer

local function dispatch(dispatcher)
  hl.dispatch(dispatcher)
end

local function selector(address)
  return "address:" .. address
end

local function has_tag(window, name)
  for _, tag in ipairs(window.tags or {}) do
    -- One that a rule put there ends in a star.
    if tag:gsub("%*$", "") == name then
      return true
    end
  end
  return false
end

local function id_list(map)
  local ids = {}
  for id in pairs(map) do
    ids[#ids + 1] = '"' .. id .. '"'
  end
  table.sort(ids)
  return "[" .. table.concat(ids, ",") .. "]"
end

-- Everything the panel draws about peeks, sent whole on every change.
local function announce()
  dispatch(hl.dsp.event(string.format(
    'sideboard>>{"open":"%s","held":%s,"launching":%s,"running":%s}',
    open and open.id or "", tostring(open ~= nil and open.held), id_list(launching), id_list(windows)
  )))
end

local function find(address)
  for _, window in ipairs(hl.get_windows()) do
    if window.address == address then
      return window
    end
  end
end

local function window_of(id)
  local address = windows[id]
  return address and find(address) or nil
end

local function panel_monitor()
  return (conf.monitor ~= "" and hl.get_monitor(conf.monitor)) or hl.get_active_monitor() or hl.get_monitors()[1]
end

local function size_of(monitor)
  local width, height = monitor.width / monitor.scale, monitor.height / monitor.scale
  if monitor.transform % 2 == 1 then
    width, height = height, width
  end
  return width, height
end

-- The panel's own surface: how far it reaches in from the edge of the screen,
-- and where its rows start counting from. Nothing while it is hidden.
local function panel(monitor)
  for _, layer in ipairs(hl.get_layers({ namespace = "sideboard" })) do
    if layer.mapped and layer.monitor and layer.monitor.id == monitor.id then
      return layer.w, layer.y
    end
  end
  return 0, monitor.y + monitor.reserved.top
end

-- Changes whenever the panel moves, so that an open peek can follow it.
local function panel_place()
  local monitor = panel_monitor()
  local edge, rows_y = panel(monitor)
  return string.format("%s %d %d", monitor.name, edge, rows_y)
end

-- Where a peek goes: against the panel, level with its row, and always whole
-- on the screen.
local function place(peek, top, bottom)
  local monitor = panel_monitor()
  local width, height = size_of(monitor)
  local edge, rows_y = panel(monitor)
  local gap = conf.gap
  local min_y = monitor.y + monitor.reserved.top + gap
  local max_y = monitor.y + height - monitor.reserved.bottom - gap
  local w = math.min(peek.width, width - edge - 2 * gap)
  local h = math.min(peek.height > 0 and peek.height or max_y - min_y, max_y - min_y)
  local x = conf.side == "right" and monitor.x + width - edge - gap - w or monitor.x + edge + gap
  local y = math.max(min_y, math.min(rows_y + (top + bottom) / 2 - h / 2, max_y - h))
  return math.floor(x), math.floor(y), math.floor(w), math.floor(h), monitor
end

-- Seconds a peek may stay hidden before it is closed, or 0 for as long as it likes.
local function quit_after(id)
  return conf.peeks[id] and conf.peeks[id].quit_after or 0
end

local function start_quit_clock(id)
  if quit_after(id) > 0 then
    hidden_since[id] = os.time()
    quit_timer:set_enabled(true)
  end
end

local function park(id)
  local window = window_of(id)
  if not window then
    return
  end
  local target = selector(window.address)
  if window.pinned then
    dispatch(hl.dsp.window.pin({ window = target, action = "off" }))
  end
  if conf.peeks[id] and conf.peeks[id].keep == "never" then
    windows[id] = nil
    dispatch(hl.dsp.window.close({ window = target }))
  else
    dispatch(hl.dsp.window.move({ window = target, workspace = PARK, follow = false }))
    start_quit_clock(id)
  end
end

local function reveal(focus)
  local peek, window = conf.peeks[open.id], window_of(open.id)
  if not (peek and window) then
    return
  end
  local target = selector(window.address)
  local x, y, w, h, monitor = place(peek, open.top, open.bottom)
  dispatch(hl.dsp.window.float({ window = target, action = "on" }))
  dispatch(hl.dsp.window.move({ window = target, workspace = monitor.active_workspace, follow = false }))
  dispatch(hl.dsp.window.resize({ window = target, x = w, y = h }))
  dispatch(hl.dsp.window.move({ window = target, x = x, y = y }))
  dispatch(hl.dsp.window.pin({ window = target, action = "on" }))
  dispatch(hl.dsp.window.alter_zorder({ window = target, mode = "top" }))
  hidden_since[open.id] = nil
  open.shown = true
  open.beside = panel_place()
  if focus then
    dispatch(hl.dsp.focus({ window = target }))
  end
end

local function finish_launch(id)
  launching[id] = nil
  if rules[id] then
    rules[id]:set_enabled(false)
  end
  if not next(launching) then
    launch_timer:set_enabled(false)
  end
end

local function launch(id)
  if launching[id] then
    return
  end
  local peek = conf.peeks[id]
  launching[id] = 0
  -- On only until the window arrives, so the same web app opened the usual way
  -- stays an ordinary window.
  rules[id] = hl.window_rule({
    name = "sideboard-" .. id,
    match = { class = peek.match },
    tag = "+" .. ARRIVING .. id,
    float = true,
    workspace = PARK .. " silent",
    no_initial_focus = true,
    suppress_event = "maximize fullscreen activate activatefocus",
  })
  rules[id]:set_enabled(true)
  launch_timer:set_enabled(true)
  hl.exec_cmd(peek.command)
end

local function adopt(id, window)
  windows[id] = window.address
  dispatch(hl.dsp.window.tag({ window = selector(window.address), tag = "+" .. TAG .. id }))
  finish_launch(id)
  if open and open.id == id then
    reveal(open.held)
  else
    start_quit_clock(id)
  end
  announce()
end

local function shut()
  if not open then
    return
  end
  local id = open.id
  open = nil
  tick_timer:set_enabled(false)
  park(id)
end

-- A peek the user took elsewhere (tiled it, unpinned it, sent it to a
-- workspace) is theirs: it becomes an ordinary window again.
local function let_go(id)
  local address = windows[id]
  windows[id] = nil
  if address and find(address) then
    dispatch(hl.dsp.window.tag({ window = selector(address), tag = "-" .. TAG .. id }))
  end
  if open and open.id == id then
    open = nil
    tick_timer:set_enabled(false)
  end
  announce()
end

local function pointer_near(window)
  local pointer = hl.get_cursor_pos()
  if not pointer then
    return true
  end
  local monitor = panel_monitor()
  local edge, rows_y = panel(monitor)
  local from_edge = conf.side == "right" and monitor.x + size_of(monitor) - pointer.x or pointer.x - monitor.x
  local y = pointer.y - rows_y
  if from_edge >= 0 and from_edge <= edge and y >= open.top and y <= open.bottom then
    return true
  end
  if not (window and open.shown) then
    return false
  end
  -- The gap beside the panel counts, or crossing it would close the peek.
  local slack = conf.gap + 4
  return pointer.x >= window.at.x - slack and pointer.x <= window.at.x + window.size.x + slack
    and pointer.y >= window.at.y - slack and pointer.y <= window.at.y + window.size.y + slack
end

local function tick()
  if not open then
    return
  end
  local window = window_of(open.id)
  if open.shown and window and not (window.pinned and window.floating) then
    return let_go(open.id)
  end
  if open.shown and open.beside ~= panel_place() then
    reveal(false)
  end
  if open.held or pointer_near(window) then
    open.away = 0
    return
  end
  open.away = open.away + TICK
  if open.away >= conf.close_delay then
    shut()
    announce()
  end
end

function S.configure(next_conf)
  conf = next_conf
  detach_timer:set_enabled(false)
  for id in pairs(windows) do
    if not conf.peeks[id] then
      -- Taken out of the config: nothing would ever show it again.
      local window = window_of(id)
      if open and open.id == id then
        shut()
      end
      windows[id] = nil
      if window then
        dispatch(hl.dsp.window.close({ window = selector(window.address) }))
      end
    end
  end
  if open and open.shown then
    reveal(false)
  end
  for id in pairs(windows) do
    if not (open and open.id == id) and not hidden_since[id] then
      start_quit_clock(id)
    end
  end
  for _, id in ipairs(conf.order) do
    -- Omarchy gives floating windows a titlebar, which peeks have no use for.
    -- One rule each, since a rule only matches a tag by its whole name.
    if hl.plugin and hl.plugin.hyprbars then
      hl.window_rule({ name = "sideboard-bare-" .. id, match = { tag = TAG .. id }, ["hyprbars:no_bar"] = true })
    end
    if conf.peeks[id].keep == "always" and not windows[id] then
      launch(id)
    end
  end
  announce()
end

-- Shows a peek beside the row that spans top..bottom of the panel. A held one stays until it is closed; hovering can't replace it.
function S.peek(id, top, bottom, held)
  if not conf.peeks[id] then
    return
  end
  if open and open.held and not held then
    return
  end
  if open and open.id == id then
    open.top, open.bottom, open.away = top, bottom, 0
    if held and not open.held then
      open.held = true
      if open.shown then
        dispatch(hl.dsp.focus({ window = selector(windows[id]) }))
      end
      announce()
    end
    return
  end
  shut()
  open = { id = id, held = held, top = top, bottom = bottom, away = 0, shown = false }
  tick_timer:set_enabled(true)
  if window_of(id) then
    reveal(held)
  else
    windows[id] = nil
    launch(id)
  end
  announce()
end

function S.close()
  shut()
  announce()
end

-- A click or a shortcut: holds the peek open, or closes the one it holds.
function S.toggle(id, top, bottom)
  if open and open.id == id and open.held then
    S.close()
  else
    S.peek(id, top, bottom, true)
  end
end

-- Starts a peek's window without showing it.
function S.start(id)
  if conf.peeks[id] and not window_of(id) then
    windows[id] = nil
    launch(id)
    announce()
  end
end

function S.set_busy(id, is_busy)
  busy[id] = is_busy or nil
end

-- Closes a peek's window for good, freeing its memory until the next peek.
function S.quit(id)
  local window = window_of(id)
  if open and open.id == id then
    open = nil
    tick_timer:set_enabled(false)
  end
  windows[id] = nil
  if window then
    dispatch(hl.dsp.window.close({ window = selector(window.address) }))
  end
  announce()
end

function S.stop()
  tick_timer:set_enabled(false)
  launch_timer:set_enabled(false)
  quit_timer:set_enabled(false)
  detach_timer:set_enabled(false)
  for _, rule in pairs(rules) do
    rule:set_enabled(false)
  end
  for _, subscription in ipairs(subscriptions) do
    subscription:remove()
  end
end

-- Hands every window back as an ordinary one on the current workspace.
local function release()
  S.stop()
  open = nil
  local workspace = panel_monitor().active_workspace
  for id, address in pairs(windows) do
    local window = find(address)
    if window then
      local target = selector(address)
      dispatch(hl.dsp.window.tag({ window = target, tag = "-" .. TAG .. id }))
      if window.pinned then
        dispatch(hl.dsp.window.pin({ window = target, action = "off" }))
      end
      dispatch(hl.dsp.window.move({ window = target, workspace = workspace, follow = false }))
    end
  end
  windows = {}
end

-- The panel is going away. It may be back in a moment, as when the shell
-- restarts; if it isn't, no window may stay hidden where nobody can reach it.
function S.detach()
  S.close()
  detach_timer:set_enabled(true)
end

tick_timer = hl.timer(tick, { timeout = TICK, type = "repeat" })
tick_timer:set_enabled(false)
launch_timer = hl.timer(function()
  for id, waited in pairs(launching) do
    launching[id] = waited + 500
    if launching[id] >= LAUNCH_TIMEOUT then
      finish_launch(id)
      if open and open.id == id then
        open = nil
        tick_timer:set_enabled(false)
      end
      announce()
    end
  end
end, { timeout = 500, type = "repeat" })
launch_timer:set_enabled(false)
quit_timer = hl.timer(function()
  for id, since in pairs(hidden_since) do
    if quit_after(id) == 0 or not windows[id] then
      hidden_since[id] = nil
    elseif busy[id] then
      hidden_since[id] = os.time()
    elseif os.time() - since >= quit_after(id) then
      hidden_since[id] = nil
      S.quit(id)
    end
  end
  if not next(hidden_since) then
    quit_timer:set_enabled(false)
  end
end, { timeout = QUIT_CHECK, type = "repeat" })
quit_timer:set_enabled(false)
detach_timer = hl.timer(release, { timeout = 10000, type = "repeat" })
detach_timer:set_enabled(false)

subscriptions[#subscriptions + 1] = hl.on("window.open", function(window)
  -- Two peeks can share a match, as two pages of one site do. Either window
  -- then serves either of them.
  for id in pairs(launching) do
    if window and has_tag(window, ARRIVING .. id) then
      return adopt(id, window)
    end
  end
end)

subscriptions[#subscriptions + 1] = hl.on("window.close", function(window)
  for id, address in pairs(windows) do
    if window and window.address == address then
      windows[id] = nil
      if open and open.id == id then
        open = nil
        tick_timer:set_enabled(false)
      end
      announce()
      return
    end
  end
end)

hl.layer_rule({ name = "sideboard", match = { namespace = "^sideboard$" }, no_anim = true, blur = true, ignore_alpha = 0.05 })

for _, window in ipairs(hl.get_windows()) do
  for _, tag in ipairs(window.tags or {}) do
    local id = tag:match("^sideboard%-(.+)$")
    if id then
      windows[id] = window.address
      if window.pinned then
        open = { id = id, held = false, top = -1, bottom = -1, away = 0, shown = true }
        tick_timer:set_enabled(true)
      end
    end
  end
end
