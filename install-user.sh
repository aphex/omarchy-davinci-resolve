#!/usr/bin/env bash
# Install the per-user DaVinci Resolve fixes: the launcher wrapper, the clean
# feed and dual-screen helpers, the desktop entry that uses the wrapper, and
# the Hyprland window rules. Run as your own user, NOT with sudo:
#
#   bash install-user.sh
#
# install.sh runs this for you after the system-level fixes. Idempotent:
# re-run it after `git pull` to pick up changed rules or scripts.
#
# Installs:
#   ~/.local/bin/{davinci-resolve,resolve-cleanfeed,resolve-settle}
#   ~/.local/share/applications/DaVinciResolve.desktop  (Exec -> the wrapper)
#   ~/.config/hypr/davinci-resolve.lua                   (window rules)
#   one require("hypr.davinci-resolve") line at the end of ~/.config/hypr/hyprland.lua
#
# ~/.config/hypr/davinci-resolve.lua is overwritten on every run, so edit the
# copy in this repo (e.g. the monitor description), not the installed one.
# Any file that changes is backed up first as <file>.bak.<epoch>.

set -euo pipefail

if [[ $EUID -eq 0 ]]; then
  echo "error: run this as your desktop user, not root -- bash $0" >&2
  exit 1
fi

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
bin_dir=$HOME/.local/bin
apps_dir=$HOME/.local/share/applications
hypr_dir=$HOME/.config/hypr
stamp=$(date +%s)

backup() { [[ -e $1 ]] && cp -p "$1" "$1.bak.$stamp"; return 0; }

# Copy src to dest only when it differs, backing up what was there.
put() { # src dest mode
  if [[ -e $2 ]] && cmp -s "$1" "$2"; then
    echo "  ok      $2"
    return
  fi
  backup "$2"
  install -Dm"$3" "$1" "$2"
  echo "  install $2"
}

echo "Per-user Resolve fixes for $(id -un)"

# --- launcher wrapper and helpers -----------------------------------------
for f in davinci-resolve resolve-cleanfeed resolve-settle; do
  put "$here/bin/$f" "$bin_dir/$f" 755
done

# --- desktop entry --------------------------------------------------------
# A copy of the packaged entry with only Exec changed, so the launcher goes
# through the wrapper. StartupWMClass=resolve is kept so window rules match.
# ~/.local/share/applications wins over /usr/share/applications, so this
# survives package upgrades.
pkg_desktop=/usr/share/applications/DaVinciResolve.desktop
if [[ -f $pkg_desktop ]]; then
  tmp=$(mktemp)
  sed 's|^Exec=.*|Exec='"$bin_dir"'/davinci-resolve %u|' "$pkg_desktop" >"$tmp"
  put "$tmp" "$apps_dir/DaVinciResolve.desktop" 644
  rm -f "$tmp"
  command -v update-desktop-database >/dev/null && update-desktop-database "$apps_dir" 2>/dev/null || true
else
  echo "  skip    desktop entry ($pkg_desktop not found -- is Resolve installed?)"
fi

# --- Hyprland window rules ------------------------------------------------
# Loaded with require() from the end of hyprland.lua: user config runs after
# Omarchy's defaults, and a later rule of the same type wins, which is what
# lets these override Omarchy's own Resolve rules.
put "$here/hypr/davinci-resolve.lua" "$hypr_dir/davinci-resolve.lua" 644

hyprland_lua=$hypr_dir/hyprland.lua
require_line='require("hypr.davinci-resolve")'
if [[ ! -f $hyprland_lua ]]; then
  echo "  skip    $hyprland_lua not found -- add: $require_line"
elif grep -qF "$require_line" "$hyprland_lua"; then
  echo "  ok      $hyprland_lua loads the Resolve rules"
else
  backup "$hyprland_lua"
  printf '\n-- DaVinci Resolve window rules (installed by omarchy-davinci-resolve).\n%s\n' \
    "$require_line" >>"$hyprland_lua"
  echo "  update  $hyprland_lua (+ $require_line)"
fi

# Rules pasted in by hand from an older version of this repo would now apply
# twice, and the SUPER+ALT+R binding would be declared twice. Point them out
# rather than editing them away.
if [[ -f $hyprland_lua ]] && grep -q 'resolve_main_monitor\|stay_focused = false' "$hyprland_lua"; then
  echo "  WARN    $hyprland_lua still has Resolve rules pasted in; delete them,"
  echo "          they are now loaded from $hypr_dir/davinci-resolve.lua"
fi
if grep -qs '"resolve-settle"' "$hypr_dir/bindings.lua"; then
  echo "  WARN    $hypr_dir/bindings.lua binds resolve-settle; the rules file now"
  echo "          binds SUPER+ALT+R itself, so delete that line"
fi

# --- apply ----------------------------------------------------------------
if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && command -v hyprctl >/dev/null; then
  hyprctl reload >/dev/null
  sleep 1
  errors=$(hyprctl configerrors)
  if [[ -n ${errors//[[:space:]]/} ]]; then
    echo "  ERROR   hyprctl configerrors:" >&2
    echo "$errors" >&2
    exit 1
  fi
  echo "  ok      Hyprland reloaded, no config errors"
else
  echo "  note    Hyprland not running here; rules apply on next login"
fi

echo
echo "Edit the monitor description in hypr/davinci-resolve.lua (resolve_main_monitor)"
echo "and in bin/resolve-settle (MAIN_DESC / SECOND_DESC) to match:"
echo "  hyprctl monitors -j | jq -r '.[] | \"\\(.name)  \\(.description)\"'"
