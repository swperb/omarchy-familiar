#!/bin/bash
# omarchy-familiar installer: makes a stock Omarchy desktop look and work
# like Windows. Run it as your own user (not with sudo) from a terminal:
#
#   ./install.sh            ask before optional steps
#   ./install.sh --yes      answer yes to everything
#   ./install.sh --no-icons skip the Fluent icon theme (needs the AUR)
#
# Running it again updates an earlier install. ./uninstall.sh undoes it.
set -euo pipefail

SRC=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
VERSION=$(cat "$SRC/VERSION" 2>/dev/null || echo dev)
SHARE="$HOME/.local/share/omarchy-familiar"
STATE="$HOME/.local/state/omarchy-familiar"
HYPR="$HOME/.config/hypr"
OMA="$HOME/.config/omarchy"
SHELL_JSON="$OMA/shell.json"
REQUIRE_LINE='require("hypr.familiar") -- omarchy-familiar: keep last'

ASSUME_YES=0
ICONS=ask
for arg in "$@"; do
  case $arg in
    -y|--yes) ASSUME_YES=1 ;;
    --no-icons) ICONS=no ;;
    --icons) ICONS=yes ;;
    -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

say() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m==>\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31m==>\033[0m %s\n' "$*" >&2; exit 1; }
ask() {
  (( ASSUME_YES )) && return 0
  [[ -t 0 ]] || return 1
  local reply
  read -r -p "$1 [Y/n] " reply
  [[ -z $reply || $reply =~ ^[Yy] ]]
}

# ── Preflight ────────────────────────────────────────────────────────
(( EUID != 0 )) || die "Run this as your own user, not root. It asks for your password only if it needs it."
command -v omarchy >/dev/null || die "This needs Omarchy (https://omarchy.org). 'omarchy' was not found."
for tool in jq hyprctl curl; do command -v "$tool" >/dev/null || die "Missing '$tool'."; done
[[ -f $HYPR/hyprland.lua ]] || die "No $HYPR/hyprland.lua. This layer needs Omarchy's Lua Hyprland config (Omarchy 4.6 or newer)."
[[ -f $SHELL_JSON ]] || die "No $SHELL_JSON. Is the Omarchy shell set up?"

# Omarchy's commands announce each setting they change with a pop-up. This
# script prints what it does, so a no-op notifier first on PATH keeps them
# quiet for this run only.
QUIET=$(mktemp -d)
trap 'rm -rf "$QUIET"' EXIT
printf '#!/bin/sh\nexit 0\n' >"$QUIET/omarchy-notification-send"
chmod +x "$QUIET/omarchy-notification-send"
PATH="$QUIET:$PATH"

say "Installing omarchy-familiar $VERSION"

# ── Remember how things were, once, so uninstall can put them back ───
mkdir -p "$STATE"
if [[ ! -f $STATE/installed ]]; then
  backup="$STATE/backup"
  rm -rf "$backup"; mkdir -p "$backup"
  cp -a "$SHELL_JSON" "$backup/shell.json"
  [[ -d $HOME/.local/state/omarchy/workspace-layouts ]] && cp -a "$HOME/.local/state/omarchy/workspace-layouts" "$backup/"
  [[ -f $HOME/.config/qtengine/config.json ]] && cp -a "$HOME/.config/qtengine/config.json" "$backup/qtengine-config.json"
  {
    echo "theme=$(omarchy theme current 2>/dev/null || true)"
    echo "corners=$(omarchy hyprland corners 2>/dev/null || true)"
    echo "transparency=$(omarchy hyprland window transparency 2>/dev/null || true)"
    echo "layout=$(omarchy hyprland workspace layout default 2>/dev/null || true)"
    echo "icon_theme=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null | tr -d "'" || true)"
    echo "had_enterprise_theme=$([[ -d $OMA/themes/enterprise ]] && echo 1 || echo 0)"
  } >"$backup/settings"
  say "Saved your current setup to $backup"
fi

# ── Helper commands (snap, minimize, show desktop) ───────────────────
say "Installing window helpers"
rm -rf "$SHARE"
mkdir -p "$SHARE"
cp -a "$SRC/bin" "$SRC/shims" "$SHARE/"
chmod +x "$SHARE"/bin/*

# ── Shell plugins: Start, taskbar, overflow tray, Quick Settings ─────
say "Installing taskbar, Start menu, tray, Quick Settings and snap preview"
mkdir -p "$OMA/plugins"
for plugin in "$SRC"/plugins/*/; do
  id=$(basename "$plugin")
  rm -rf "$OMA/plugins/$id"
  cp -a "$plugin" "$OMA/plugins/$id"
done

# ── Theme ────────────────────────────────────────────────────────────
say "Installing the Enterprise theme"
theme="$OMA/themes/enterprise"
mkdir -p "$theme/backgrounds"
cp "$SRC/themes/enterprise/colors.toml" "$SRC/themes/enterprise/shell.toml" "$theme/"
# Wallpapers are fetched from Wallhaven rather than redistributed.
while read -r name url; do
  [[ -z $name || $name == \#* ]] && continue
  [[ -s $theme/backgrounds/$name ]] && continue
  curl -fsSL --max-time 120 -o "$theme/backgrounds/$name.part" "$url" \
    && mv "$theme/backgrounds/$name.part" "$theme/backgrounds/$name" \
    || { rm -f "$theme/backgrounds/$name.part"; warn "Couldn't download $name; the theme works without it."; }
done <"$SRC/themes/enterprise/backgrounds.txt"
if ! compgen -G "$theme/backgrounds/*" >/dev/null; then
  # A theme needs at least one background: fall back to a stock one.
  stock=$(find "${OMARCHY_PATH:-/usr/share/omarchy}/themes" -path '*/backgrounds/*' -type f | head -1)
  [[ -n $stock ]] && cp "$stock" "$theme/backgrounds/1-$(basename "$stock")"
fi

# ── Sans-serif UI font for the shell ─────────────────────────────────
mkdir -p "$HOME/.config/fontconfig/conf.d"
cp "$SRC/fontconfig/40-familiar-shell-sans.conf" "$HOME/.config/fontconfig/conf.d/"
command -v fc-cache >/dev/null && fc-cache -f >/dev/null 2>&1 || true

# ── Hyprland: one file, loaded last ──────────────────────────────────
say "Adding Windows shortcuts, snapping, title bars and animations"
cp "$SRC/hypr/familiar.lua" "$HYPR/familiar.lua"
if ! grep -qF 'require("hypr.familiar")' "$HYPR/hyprland.lua"; then
  cp -a "$HYPR/hyprland.lua" "$STATE/hyprland.lua.before"
  printf '\n%s\n' "$REQUIRE_LINE" >>"$HYPR/hyprland.lua"
fi

# Floating, opaque, square windows on one desktop.
omarchy hyprland workspace layout default floating >/dev/null || warn "Couldn't set floating windows."
# Omarchy keeps the layout of a workspace that has windows on it (this
# terminal's, at least) as that workspace's own. Float those too: the
# backup above has the originals for uninstall.
layouts="$HOME/.local/state/omarchy/workspace-layouts"
for mode_file in "$layouts"/[0-9]*.lua; do
  [[ -f $mode_file ]] || continue
  ws=$(basename "$mode_file" .lua)
  hyprctl eval "o.workspace_mode({ workspace = \"$ws\", mode = \"floating\" })" >/dev/null 2>&1 || true
  rm -f "$mode_file"
done
omarchy hyprland window transparency opaque >/dev/null || true
omarchy hyprland corners sharp >/dev/null || true

# ── Bar layout ───────────────────────────────────────────────────────
say "Moving the bar to the bottom as a taskbar"
dock_pinned=$(jq -c '.dock.pinned // ["folio","omarchy-browser","omarchy-terminal"]' "$SHELL_JSON")
tmp=$(mktemp "$SHELL_JSON.XXXXXX")
jq --argjson pinned "$dock_pinned" -f "$SRC/lib/layout.jq" "$SHELL_JSON" >"$tmp" && mv "$tmp" "$SHELL_JSON" || { rm -f "$tmp"; die "Couldn't update $SHELL_JSON"; }

# The shell only notices new plugin folders on a rescan.
omarchy-shell -q shell rescanPlugins
sleep 1
omarchy plugin enable familiar.start >/dev/null 2>&1 || warn "Couldn't enable the Start menu plugin."
omarchy plugin enable familiar.snap >/dev/null 2>&1 || warn "Couldn't enable the snap preview."
# The Start menu opens Omarchy's own menu for settings; make sure it's on,
# unless a clone of it replaces it.
if jq -e '(.disabledPlugins // []) | index("omarchy.menu")' "$SHELL_JSON" >/dev/null \
   && ! grep -qs '"clonedFrom": *"omarchy.menu"' "$OMA"/plugins/*/manifest.json; then
  omarchy plugin enable omarchy.menu >/dev/null 2>&1 || true
fi

# ── Icons ────────────────────────────────────────────────────────────
icons_ready=0
if pacman -Q fluent-icon-theme-git >/dev/null 2>&1 || pacman -Q fluent-icon-theme >/dev/null 2>&1; then
  icons_ready=1
elif [[ $ICONS == yes ]] || { [[ $ICONS == ask ]] && ask "Install the flat Fluent icon theme from the AUR? (asks for your password)"; }; then
  omarchy pkg aur add fluent-icon-theme-git && icons_ready=1 || warn "Fluent icons weren't installed; keeping your current icons."
fi
if (( icons_ready )); then
  gsettings set org.gnome.desktop.interface icon-theme 'Fluent-dark' 2>/dev/null || true
  qt="$HOME/.config/qtengine/config.json"
  if [[ -f $qt ]]; then
    tmp=$(mktemp "$qt.XXXXXX")
    jq '.iconTheme = "Fluent-dark"' "$qt" >"$tmp" && mv "$tmp" "$qt" || rm -f "$tmp"
  fi
fi

# ── Apply ────────────────────────────────────────────────────────────
say "Applying the theme"
omarchy theme set "Enterprise" >/dev/null 2>&1 || warn "Couldn't apply the theme; pick Enterprise from Style > Theme."

say "Reloading Hyprland and the shell"
hyprctl reload >/dev/null 2>&1 || true
errors=$(hyprctl configerrors 2>/dev/null | grep -v '^$' || true)
[[ -z $errors || $errors == *"no errors"* ]] || warn "Hyprland reported config errors:"$'\n'"$errors"
omarchy restart shell >/dev/null 2>&1 || true

echo "$VERSION" >"$STATE/installed"
say "Done. Tap the Super (Windows) key for Start. Run ./uninstall.sh to undo."
