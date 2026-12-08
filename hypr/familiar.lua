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
