# DaVinci Resolve on Omarchy

The fixes DaVinci Resolve Studio still needs on Omarchy 4.6 when it's installed
from the AUR. Most of them fail **silently**: Resolve starts and looks fine,
but a feature is quietly missing.

Tested on Omarchy 4.6.1 and Hyprland 0.57.2, on two machines:

| Machine | GPU | Resolve Studio | Notes |
| --- | --- | --- | --- |
| Desktop | RTX 4070 Ti SUPER | 21.2.1 | Three monitors, DaVinci Resolve Mini Panel |
| Laptop (ROG Zephyrus G14 GA402XV) | RTX 4060 + Radeon 780M | 21.2.2 | Hybrid graphics, single screen at 1.25 |

The full debugging history behind each fix is in this repo's git log.

## What it fixes

| Symptom | Cause | Fix |
| --- | --- | --- |
| Mini/Micro panel never detected ("Unsupported DaVinci Panel API Version (0.0)") | Resolve `dlopen`s the panel API from the hardcoded `/usr/lib64/`, and the AUR package never links it there | Symlink `libDaVinciPanelAPI.so` and `libFairlightPanelAPI.so` into `/usr/lib64` and `/usr/lib` |
| No AI features; nothing downloads | The DaVinci Download Manager can't create `/opt/resolve/Extras` | Create it, owned by you |
| Fairlight errors on every launch | `/opt/resolve/Fairlight` can't be created | Create it, owned by you |
| Studio re-asks for the licence key | `/opt/resolve/.license` stays root-owned | Own it |
| UI wildly over- or undersized | Qt5 picks an integer scale from physical DPI | The launcher sets `QT_SCALE_FACTOR` from Hyprland's scale |
| On a hybrid laptop, Resolve's OpenGL can land on the integrated GPU while CUDA runs on the NVIDIA card | The desktop session runs on the integrated GPU | The launcher offloads OpenGL and Vulkan to NVIDIA when both kinds of GPU are present |
| Right-click menus never appear, then flash for a frame on the next click | On a workspace using the scrolling layout, Hyprland hides everything above a *floating* fullscreen window, and Omarchy floats Resolve | Window rule: `float = false` on the main window (still fullscreen) |
| With Dual Screen on, no other app can be clicked; nested dialogs fight over focus | Omarchy sets `stay_focused` on every Resolve window except a short title list | Window rule: `stay_focused = false` |
| Fusion pick whip blurs and darkens the screen, with a stray title bar | Blur, border and 4.6 title bar on Resolve's transparent drag overlays | Window rules: no blur; no border, shadow or bar on untitled windows |

The AUR package only unpacks Blackmagic's archive, so the first four come back
on **every** upgrade. A pacman hook re-applies them automatically.

## Install

Install Resolve first (see [`aur/README.md`](aur/README.md)): the desktop entry
is only set up once the package is there. On NVIDIA, install the OpenCL driver
explicitly so pacman doesn't pick another `opencl-driver` provider:

```sh
sudo pacman -S --needed opencl-nvidia
sudo pacman -U davinci-resolve-studio-<version>-x86_64.pkg.tar.zst
sudo bash install.sh
```

That installs `/usr/local/bin/omarchy-resolve-fix` and the pacman hook
`/etc/pacman.d/hooks/99-davinci-resolve-fix.hook`, applies the packaging fixes,
then runs `install-user.sh` as you. That half installs:

| Installed to | What |
| --- | --- |
| `~/.local/bin/davinci-resolve` | Launcher wrapper: pins Qt to `xcb`, sets `QT_SCALE_FACTOR`, drops `GDK_SCALE`, offloads to NVIDIA on hybrid laptops |
| `~/.local/share/applications/DaVinciResolve.desktop` | Launcher entry pointed at the wrapper |
| `~/.config/hypr/davinci-resolve.lua` | The window rules, loaded by one `require` line at the end of `hyprland.lua` |

Re-run `bash install-user.sh` after editing anything here; it's safe to repeat.
Edit the copies in this repo, not the installed ones.

The wrapper scales Resolve for the monitor in `RESOLVE_MONITOR` (default
`DP-2`). Override that per launch with `RESOLVE_MONITOR=<name>` or set the
factor outright with `RESOLVE_SCALE=<n>`. Qt applies one scale to every
screen, so a session spanning monitors of different scales can only be exact
on one of them. If `RESOLVE_MONITOR` isn't connected, it uses the focused
monitor's scale, so a laptop needs no configuration.

GPU offload is automatic, and does nothing on an NVIDIA-only machine. Set
`RESOLVE_OFFLOAD=0` to turn it off or `RESOLVE_OFFLOAD=1` to force it.

## Check

```sh
omarchy-resolve-fix --check
```

This changes nothing and needs no privileges. It exits non-zero if anything is
broken, including a missing pacman hook. Run it after every Resolve upgrade.

To see which GPU Resolve is using, look in its log for `Selected compute API`
(should be CUDA) and `Initialized OpenGL` (should name the NVIDIA card):

```sh
grep -E 'Selected compute API|Initialized OpenGL' ~/.local/share/DaVinciResolve/logs/ResolveDebug.txt
```

## Upgrading Resolve

Blackmagic's download sits behind a registration form, and the AUR PKGBUILD
often lags a release. See [`aur/README.md`](aur/README.md) for the by-hand
build, the PKGBUILD patch and verified checksums. Install the built package
with Resolve closed; the hook re-applies the fixes during the install.

## Known limits

- **MP4s with AAC sound import with no audio and no waveform.** Resolve on Linux
  can't decode AAC; the log fills with `Failed to decode the audio samples`.
  Convert the sound to PCM, leaving the picture untouched, and import the copy:

  ```sh
  ffmpeg -i in.mp4 -map 0:v:0 -map 0:a -c:v copy -c:a pcm_s16le out.mov
  ```

- **Leaving fullscreen (SUPER+F) tiles Resolve** rather than floating it, a
  side effect of the right-click menu fix. That fix hasn't been tried with
  Dual Screen on yet.
- **Dragging files from Folio (or any Wayland app) into the Media Pool does
  nothing.** Use Resolve's own Media browser. Hyprland builds the X11 drop
  offer for the *keyboard*-focused window, and Omarchy's `no_follow_mouse`
  keeps focus on the file manager, so Resolve never receives the drag. Even
  when it does, Hyprland swaps the dragged data for the clipboard
  ([hyprwm/Hyprland#11179](https://github.com/hyprwm/Hyprland/discussions/11179)).
- **The dual-screen window has no title bar.** It shares the generic title
  `resolve` with the pick-whip overlays, so the rule that hides their bar hides
  its bar too. Move it with **SUPER + drag** or tile it with **SUPER+T**.
- **Dragging the floating dual-screen window to the right-hand monitor** can
  snap it back. XWayland orders the outputs differently from Hyprland, and
  Hyprland honours Resolve's own reposition requests for floating X11 windows.
  Tile it, or move it with the keyboard.
- **Video Clean Feed** may open on the wrong monitor at the wrong size, for
  the same output-order reason. Older versions shipped `resolve-cleanfeed` to
  move it; it's in the git history if needed.
- The panel daemon sometimes aborts during shutdown
  (`HIDLinuxManager::Stop` → `udev_monitor_unref`). It happens after teardown
  and is harmless.

## Upstream

- [omarchy PR #9508](https://github.com/omacom/omarchy/pull/9508) drops
  `stay_focused` from Resolve. Once a release ships it, delete that rule.
- [omarchy PR #10110](https://github.com/omacom/omarchy/pull/10110) adds an
  `omarchy install davinci-resolve` entry. It doesn't create `Extras` or
  `Fairlight` or link the panel libraries, so the packaging fixes here would
  still be needed.
