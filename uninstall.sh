#!/bin/bash
# Undo omarchy-familiar: puts back the bar, theme, icons and window settings
# saved when it was first installed, and removes everything it added.
# Your current bar config is kept beside the restored one, just in case.
set -euo pipefail

SHARE="$HOME/.local/share/omarchy-familiar"
STATE="$HOME/.local/state/omarchy-familiar"
BACKUP="$STATE/backup"
HYPR="$HOME/.config/hypr"
OMA="$HOME/.config/omarchy"
SHELL_JSON="$OMA/shell.json"

say() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m==>\033[0m %s\n' "$*" >&2; }

(( EUID != 0 )) || { echo "Run this as your own user, not root." >&2; exit 1; }
[[ -f $STATE/installed ]] || warn "omarchy-familiar doesn't look installed; cleaning up anyway."

setting() { [[ -f $BACKUP/settings ]] && sed -n "s/^$1=//p" "$BACKUP/settings" | head -1; }

# Omarchy's commands announce each setting they change with a pop-up. This
# script prints what it does, so a no-op notifier first on PATH keeps them
# quiet for this run only.
QUIET=$(mktemp -d)
trap 'rm -rf "$QUIET"' EXIT
printf '#!/bin/sh\nexit 0\n' >"$QUIET/omarchy-notification-send"
chmod +x "$QUIET/omarchy-notification-send"
PATH="$QUIET:$PATH"

say "Removing the Hyprland layer"
if [[ -f $HYPR/hyprland.lua ]]; then
  tmp=$(mktemp "$HYPR/hyprland.lua.XXXXXX")
  # Drop the require line and the blank line the installer put before it.
  awk '/^[[:space:]]*$/ { blanks++; next }
       index($0, "require(\"hypr.familiar\")") { if (blanks) blanks--; for (i = 0; i < blanks; i++) print ""; blanks = 0; next }
       { for (i = 0; i < blanks; i++) print ""; blanks = 0; print }
       END { for (i = 0; i < blanks; i++) print "" }' "$HYPR/hyprland.lua" >"$tmp" || true
  mv "$tmp" "$HYPR/hyprland.lua"
fi
rm -f "$HYPR/familiar.lua"

say "Restoring your bar"
if [[ -f $BACKUP/shell.json ]]; then
  cp -a "$SHELL_JSON" "$STATE/shell.json.at-uninstall"
  cp -a "$BACKUP/shell.json" "$SHELL_JSON"
else
  warn "No saved bar config; run 'omarchy refresh shell' if the bar looks wrong."
fi
for plugin in "$OMA"/plugins/familiar.*/; do
  [[ -d $plugin ]] && rm -rf "$plugin"
done

# The default first: it saves the current layout of busy workspaces, which
# the restored files then replace with what they had before the install.
layout=$(setting layout); [[ -n $layout ]] && omarchy hyprland workspace layout default "$layout" >/dev/null 2>&1 || true
rm -f "$HOME/.local/state/omarchy/workspace-layouts"/[0-9]*.lua
if [[ -d $BACKUP/workspace-layouts ]]; then
  rm -rf "$HOME/.local/state/omarchy/workspace-layouts"
  cp -a "$BACKUP/workspace-layouts" "$HOME/.local/state/omarchy/workspace-layouts"
  for mode_file in "$HOME/.local/state/omarchy/workspace-layouts"/[0-9]*.lua; do
    [[ -f $mode_file ]] && hyprctl eval "$(cat "$mode_file")" >/dev/null 2>&1 || true
  done
fi
corners=$(setting corners); [[ -n $corners ]] && omarchy hyprland corners "$corners" >/dev/null 2>&1 || true
transparency=$(setting transparency); [[ -n $transparency ]] && omarchy hyprland window transparency "$transparency" >/dev/null 2>&1 || true

say "Restoring icons and fonts"
icon_theme=$(setting icon_theme)
[[ -n $icon_theme ]] && gsettings set org.gnome.desktop.interface icon-theme "$icon_theme" 2>/dev/null || true
[[ -f $BACKUP/qtengine-config.json ]] && cp -a "$BACKUP/qtengine-config.json" "$HOME/.config/qtengine/config.json"
rm -f "$HOME/.config/fontconfig/conf.d/40-familiar-shell-sans.conf"
command -v fc-cache >/dev/null && fc-cache -f >/dev/null 2>&1 || true

say "Restoring your theme"
theme=$(setting theme)
if [[ -n $theme && $theme != "Enterprise" ]]; then
  omarchy theme set "$theme" >/dev/null 2>&1 || warn "Couldn't switch back to $theme."
fi
if [[ $(setting had_enterprise_theme) == 0 && $theme != "Enterprise" ]]; then
  rm -rf "$OMA/themes/enterprise"
fi

rm -rf "$SHARE"
rm -f "$STATE/installed"

say "Reloading"
hyprctl reload >/dev/null 2>&1 || true
omarchy restart shell >/dev/null 2>&1 || true
say "Removed. Your previous setup is back. (Saved copies stay in $STATE until you delete it.)"
say "The Fluent icon package, if installed, stays; remove it with: omarchy pkg drop fluent-icon-theme-git"
