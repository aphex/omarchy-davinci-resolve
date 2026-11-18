#!/usr/bin/env bash
# Install the Resolve repair script and wire it to a pacman hook, so the fixes
# are re-applied automatically every time davinci-resolve-studio is upgraded
# or reinstalled. Run with:
#
#   sudo bash install.sh
#
# Installs:
#   /usr/local/bin/omarchy-resolve-fix
#   /etc/pacman.d/hooks/99-davinci-resolve-fix.hook
#
# then runs install-user.sh as you, for the per-user half: the launcher
# wrapper, the clean feed and dual-screen helpers, the desktop entry and the
# Hyprland window rules. See that script for what it writes.
#
# To uninstall the system half, delete those two files.

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "error: run this with sudo -- sudo bash $0" >&2
  exit 1
fi

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
target_user=${SUDO_USER:-}

if [[ -z $target_user || $target_user == root ]]; then
  echo "error: could not determine the desktop user from SUDO_USER." >&2
  echo "       run as: sudo bash $0   (not from a root shell)" >&2
  exit 2
fi

echo "Installing for user: $target_user"

install -Dm755 "$here/bin/omarchy-resolve-fix" /usr/local/bin/omarchy-resolve-fix
echo "  installed /usr/local/bin/omarchy-resolve-fix"

install -d /etc/pacman.d/hooks
cat > /etc/pacman.d/hooks/99-davinci-resolve-fix.hook <<HOOK
# Re-apply the DaVinci Resolve fixes after any package operation that would
# undo them. The AUR package leaves /opt/resolve/{Extras,Fairlight,.license}
# root-owned and does not link the panel API libraries into /usr/lib64, so
# both are lost on every upgrade. See: https://github.com/basecamp/omarchy/issues/437

[Trigger]
Operation = Install
Operation = Upgrade
Type = Package
Target = davinci-resolve
Target = davinci-resolve-studio

[Action]
Description = Re-applying DaVinci Resolve fixes (content dirs, panel API libs)...
When = PostTransaction
Exec = /usr/local/bin/omarchy-resolve-fix --user $target_user --quiet
HOOK
echo "  installed /etc/pacman.d/hooks/99-davinci-resolve-fix.hook"

echo
echo "Applying fixes now..."
/usr/local/bin/omarchy-resolve-fix --user "$target_user"

echo
echo "Installing per-user fixes for $target_user..."
# sudo strips the session environment; hand install-user.sh the running
# Hyprland instance so it can reload and check the config itself.
uid=$(id -u "$target_user")
runtime=/run/user/$uid
sig=$(ls -t "$runtime/hypr" 2>/dev/null | head -n1 || true)
sudo -H -u "$target_user" env \
  XDG_RUNTIME_DIR="$runtime" \
  ${sig:+HYPRLAND_INSTANCE_SIGNATURE="$sig"} \
  bash "$here/install-user.sh"
