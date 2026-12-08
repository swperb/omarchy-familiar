-- omarchy-familiar: a Windows-like layer on top of Omarchy.
--
-- Installed as ~/.config/hypr/familiar.lua and loaded by one line at the end
-- of ~/.config/hypr/hyprland.lua:  require("hypr.familiar")
-- It must stay last: Omarchy sets its title bar options while loading its
-- toggles, and this file overrides some of them.
--
-- Turn parts off by setting these globals in hyprland.lua before the require:
--   familiar_bindings = false   -- keep Omarchy's keyboard shortcuts
--   familiar_gestures = false   -- keep Omarchy's workspace swipes
--   familiar_look     = false   -- keep Omarchy's gaps, borders and animations
--   familiar_titlebars = false  -- keep Omarchy's title bars
--   familiar_snap_drag = false  -- no snapping when a window is dragged to an edge

local HOME = os.getenv("HOME")
local FAM = HOME .. "/.local/share/omarchy-familiar"
local BIN = FAM .. "/bin/"

local function on(flag) return flag == nil or flag == true end

-- ── Command overrides ────────────────────────────────────────────────
-- Commands in FAM/shims win over Omarchy's own. Today that's
-- omarchy-hyprland-window-minimize (the title bar's "–" button), which
-- otherwise refuses to minimize while the dock is off; the taskbar plays the
-- dock's part and brings minimized windows back.
do
  local shims = FAM .. "/shims"
  local kept = {}
  for entry in (os.getenv("PATH") or "/usr/local/bin:/usr/bin"):gmatch("[^:]+") do
    if entry ~= shims then table.insert(kept, entry) end
  end
  table.insert(kept, 1, shims)
  hl.env("PATH", table.concat(kept, ":"))
end

-- Snap and minimize remember a window's old size by its address, and
-- Hyprland hands addresses out again, so forget them when a window goes.
hl.on("window.destroy", function(win)
  if not win or not win.address then return end
  local run = (os.getenv("XDG_RUNTIME_DIR") or "/tmp")
  os.remove(run .. "/win-snap/" .. win.address .. ".slot")
  os.remove(run .. "/win-snap/" .. win.address .. ".geom")
  os.remove(run .. "/win-minimize/" .. win.address)
end)

-- ── Keyboard: Windows shortcuts ──────────────────────────────────────
if on(familiar_bindings) then
  -- Snap: Super+Left/Right = halves, Super+Up = maximize / top quarter,
  -- Super+Down = restore / bottom quarter / minimize.
  o.rebind("SUPER + LEFT", "Snap window left", BIN .. "win-snap left")
  o.rebind("SUPER + RIGHT", "Snap window right", BIN .. "win-snap right")
  o.rebind("SUPER + UP", "Maximize / snap up", BIN .. "win-snap up")
  o.rebind("SUPER + DOWN", "Restore / snap down / minimize", BIN .. "win-snap down")

  -- One desktop: drop workspace switching and moving.
  for workspace = 1, 10 do
    local key = "code:" .. tostring(workspace + 9)
    hl.unbind("SUPER + " .. key)
    hl.unbind("SUPER + SHIFT + " .. key)
    hl.unbind("SUPER + SHIFT + ALT + " .. key)
  end
  hl.unbind("SUPER + TAB")
  hl.unbind("SUPER + SHIFT + TAB")
  hl.unbind("SUPER + CTRL + TAB")
  hl.unbind("SUPER + mouse_down")
  hl.unbind("SUPER + mouse_up")

  -- Tap Super alone for Start, Super+E for files, Super+D for the desktop,
  -- Super+M to minimize.
  o.bind("SUPER + SUPER_L", "Start menu", "omarchy-shell shell toggle familiar.start '{}'", { release = true })
  o.bind("SUPER + E", "File explorer", { omarchy = "files" })
  o.bind("SUPER + D", "Show desktop", BIN .. "win-show-desktop")
  o.rebind("SUPER + M", "Minimize window", BIN .. "win-minimize")
end

-- ── Drag to an edge to snap ──────────────────────────────────────────
-- Hyprland has no "drag ended" event, and the title bar keeps its clicks
-- to itself. But it focuses the window when a drag starts and again when
-- it ends, so a focus change starts a short watch: a timer notices the
-- window moving (same size, new place), and the next focus of it (or a
-- left-button release, for drags that don't start on the title bar) ends
-- the drag. Let go against a screen edge and the window snaps: left/right
-- edge for that half, top edge to maximize, near a corner for a quarter.
-- Dragging a snapped window away gives it back its old size, as on Windows.
if on(familiar_snap_drag) then
  local EDGE = 6          -- px from the screen edge that counts as "at the edge"
  local CORNER = 100      -- px along an edge from a corner that counts as the corner
  local TICK = 40         -- ms between checks while watching
  local IDLE_MS = 1500    -- stop watching a focused window that hasn't moved
  local STALL_MS = 20000  -- stop watching a drag whose end we missed
  local STATE = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/win-snap/"
  local watch = nil
  local timer

  local function xy(v)
    if type(v) ~= "table" then return nil end
    return v.x or v[1], v.y or v[2]
  end

  local function slot_of(addr)
    local f = io.open(STATE .. addr .. ".slot", "r")
    if not f then return "none" end
    local s = f:read("*l") or "none"
    f:close()
    return s
  end

  -- The snap zone under the pointer, or nil.
  local function zone_at(cx, cy)
    local m = hl.get_monitor_at_cursor()
    if not m then return nil end
    local scale = m.scale or 1
    local w, h = m.width / scale, m.height / scale
    if m.transform and m.transform % 2 == 1 then w, h = h, w end
    local left, top = m.x, m.y
    local right, bottom = left + w, top + h
    local atL, atR, atT = cx <= left + EDGE, cx >= right - 1 - EDGE, cy <= top + EDGE
    if atL or atR then
      local side = atL and "l" or "r"
      if cy <= top + CORNER then return "t" .. side end
      if cy >= bottom - CORNER then return "b" .. side end
      return atL and "left" or "right"
    end
    if atT then
      if cx <= left + CORNER then return "tl" end
      if cx >= right - CORNER then return "tr" end
      return "max"
    end
    return nil
  end

  -- The work area a zone covers on the monitor under the pointer, for the
  -- preview outline (the snap itself is placed by win-snap).
  local function zone_rect(zone)
    local m = hl.get_monitor_at_cursor()
    if not m then return nil end
    local scale = m.scale or 1
    local w, h = m.width / scale, m.height / scale
    if m.transform and m.transform % 2 == 1 then w, h = h, w end
    local r = type(m.reserved) == "table" and m.reserved or {}
    local rl, rt = r.left or r[1] or 0, r.top or r[2] or 0
    local rr, rb = r.right or r[3] or 0, r.bottom or r[4] or 0
    local ax, ay, aw, ah = m.x + rl, m.y + rt, w - rl - rr, h - rt - rb
    local hw, hh = aw / 2, ah / 2
    local rects = {
      left = { ax, ay, hw, ah }, right = { ax + hw, ay, hw, ah }, max = { ax, ay, aw, ah },
      tl = { ax, ay, hw, hh }, tr = { ax + hw, ay, hw, hh },
      bl = { ax, ay + hh, hw, hh }, br = { ax + hw, ay + hh, hw, hh },
    }
    return rects[zone]
  end

  -- Show the outline for a zone, or hide it for nil. Only on a change.
  local function preview(zone)
    if not watch or watch.zone == zone then return end
    watch.zone = zone
    local rect = zone and zone_rect(zone)
    if rect then
      hl.exec_cmd(string.format("omarchy-shell -q familiar.snap show %d %d %d %d",
        math.floor(rect[1]), math.floor(rect[2]), math.floor(rect[3]), math.floor(rect[4])))
    else
      hl.exec_cmd("omarchy-shell -q familiar.snap hide")
    end
  end

  local function geometry(win)
    if not win or not win.floating or (win.fullscreen and win.fullscreen ~= 0) then return nil end
    local x, y = xy(win.at)
    local w, h = xy(win.size)
    if not x or not w then return nil end
    return x, y, w, h
  end

  local function stop()
    if watch and watch.zone then hl.exec_cmd("omarchy-shell -q familiar.snap hide") end
    watch = nil
    if timer then timer:set_enabled(false) end
  end

  local function finish()
    local w = watch
    stop()
    if not w or not w.moving then return end
    local win = hl.get_active_window()
    if not win or win.address ~= w.addr or not geometry(win) then return end
    local cx, cy = xy(hl.get_cursor_pos())
    if not cx then return end
    local zone = zone_at(cx, cy)
    -- Remember where the drag started, for Super+Down to go back to.
    if zone then
      hl.exec_cmd(string.format("%swin-snap zone %s %d %d %d %d", BIN, zone, w.sx, w.sy, w.w, w.h))
    end
  end

  local function tick()
    if not watch then return stop() end
    local win = hl.get_active_window()
    if not win or win.address ~= watch.addr then return stop() end
    local x, y, w, h = geometry(win)
    if not x then return stop() end
    watch.quiet = watch.quiet + TICK
    if math.abs(x - watch.x) > 2 or math.abs(y - watch.y) > 2 then
      if w == watch.w and h == watch.h and not watch.moving then
        watch.moving = true
        local slot = slot_of(win.address)
        if slot ~= "none" and slot ~= "max" then
          local cx, cy = xy(hl.get_cursor_pos())
          if cx then hl.exec_cmd(BIN .. "win-snap unsnap " .. math.floor(cx) .. " " .. math.floor(cy)) end
        end
      end
      watch.x, watch.y, watch.w, watch.h = x, y, w, h
      watch.quiet = 0
    end
    if watch.moving then
      local cx, cy = xy(hl.get_cursor_pos())
      if cx then preview(zone_at(cx, cy)) end
    end
    if watch.quiet >= (watch.moving and STALL_MS or IDLE_MS) then stop() end
  end

  timer = hl.timer(tick, { timeout = TICK, type = "repeat" })
  timer:set_enabled(false)

  hl.on("window.active", function(win)
    if watch and watch.moving and win and win.address == watch.addr then return finish() end
    local x, y, w, h = geometry(win)
    if not x then return stop() end
    watch = { addr = win.address, x = x, y = y, w = w, h = h, sx = x, sy = y, moving = false, quiet = 0 }
    timer:set_enabled(true)
  end)

  -- Drags that don't start on the title bar (Super + drag) end on a release.
  hl.bind("mouse:272", function()
    if watch and watch.moving then finish() end
  end, { release = true, non_consuming = true, ignore_mods = true })
end

-- ── Touchpad: no workspace swipes on a one-desktop setup ─────────────
-- Hyprland refuses to unset a gesture twice, so skip any the user's own
-- input.lua already unsets.
if on(familiar_gestures) and omarchy_default_gestures ~= false then
  local mine = ""
  local f = io.open(HOME .. "/.config/hypr/input.lua", "r")
  if f then mine = f:read("*a"); f:close() end
  local function unset(fingers, direction)
    local pattern = "fingers%s*=%s*" .. fingers .. "%s*,%s*direction%s*=%s*\"" .. direction .. "\"%s*,%s*action%s*=%s*\"unset\""
    for line in mine:gmatch("[^\n]+") do
      if not line:match("^%s*%-%-") and line:match(pattern) then return end
    end
    hl.gesture({ fingers = fingers, direction = direction, action = "unset" })
  end
  unset(3, "left")
  unset(3, "right")
  unset(4, "left")
  unset(4, "right")
end

-- ── Look: flat, square, Fluent motion ────────────────────────────────
if on(familiar_look) then
  hl.config({
    general = {
      gaps_in = 0,
      gaps_out = 0,
      border_size = 0,
      resize_on_border = true,          -- drag any edge to resize
      extend_border_grab_area = 10,
      hover_icon_on_border = true,
      -- Floating windows stick to screen edges and to each other.
      snap = { enabled = true, window_gap = 8, monitor_gap = 12, border_overlap = false },
    },
    decoration = {
      rounding = 0,
      blur = { enabled = false },
      dim_inactive = false,
    },
  })

  -- Fluent's curves: arrive fast and settle softly, leave by speeding up.
  hl.curve("fluentDecel", { type = "bezier", points = { { 0.1, 0.9 }, { 0.2, 1.0 } } })
  hl.curve("fluentAccel", { type = "bezier", points = { { 0.7, 0.0 }, { 1.0, 0.5 } } })
  hl.curve("fluentStandard", { type = "bezier", points = { { 0.8, 0.0 }, { 0.2, 1.0 } } })

  hl.animation({ leaf = "windowsIn", enabled = true, speed = 2.5, bezier = "fluentDecel", style = "popin 92%" })
  hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.5, bezier = "fluentAccel", style = "popin 92%" })
  hl.animation({ leaf = "fadeIn", enabled = true, speed = 2.0, bezier = "fluentDecel" })
  hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.3, bezier = "fluentAccel" })
  hl.animation({ leaf = "windowsMove", enabled = true, speed = 2.8, bezier = "fluentStandard" })
  hl.animation({ leaf = "border", enabled = true, speed = 2.0, bezier = "fluentDecel" })
  hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 1.8, bezier = "fluentDecel" })
  hl.animation({ leaf = "layersIn", enabled = true, speed = 2.5, bezier = "fluentDecel", style = "fade" })
  hl.animation({ leaf = "layersOut", enabled = true, speed = 1.5, bezier = "fluentAccel", style = "fade" })
  hl.layer_rule({ match = { namespace = "^omarchy-menu$" }, animation = "slide bottom" })
end

-- ── Title bars: app icon and title top left, buttons right ───────────
if on(familiar_titlebars) and hl.plugin and hl.plugin.hyprbars then
  hl.config({
    plugin = {
      hyprbars = {
        bar_height = 32,
        bar_title_enabled = true,
        bar_app_icon = hl.get_config("plugin.hyprbars.bar_app_icon") ~= nil and true or nil,
        bar_text_font = "Noto Sans",
        bar_text_size = 11,
        bar_text_weight = "normal",
        bar_text_align = "left",
        bar_padding = 12,
        bar_button_padding = 14,
        bar_buttons_alignment = "right",
        bar_color = "rgb(2b2b2b)",
        bar_color_inactive = "rgb(202020)",
        col = { text = "rgb(f3f3f3)" },
      },
    },
  })
end
