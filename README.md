# DaVinci Resolve on Omarchy

Fixes for DaVinci Resolve Studio installed from the AUR on Omarchy / Arch +
Hyprland. Everything here came out of debugging a working install that had
four separate problems, three of which fail **silently** — Resolve starts,
looks fine, and simply never tells you that a feature is missing.

Tested on Omarchy 4.6.1, Hyprland 0.57.2, DaVinci Resolve Studio 21.2.1
(`davinci-resolve-studio` built by hand from the AUR PKGBUILD), RTX 4070 Ti
SUPER, with a DaVinci Resolve Mini Panel. Originally written against Omarchy
4.0.1 / Resolve 21.0.4 and re-verified on the 21.1, 21.2 and 21.2.1 upgrades. See
[Upgrading](#upgrading) for what changed.

## What it fixes

| Symptom | Cause |
| --- | --- |
| Micro/Mini panel never detected | Panel API libraries missing from the hardcoded `dlopen` path |
| No AI features; nothing downloads | DDM cannot create `/opt/resolve/Extras` |
| Repeated Fairlight errors on every launch | `/opt/resolve/Fairlight` cannot be created |
| Studio re-asks for the licence key | `/opt/resolve/.license` stays root-owned |
| Dialogs steal focus / swallow clicks; with Dual Screen on, no other app can be clicked | Omarchy pins `stay_focused` on *every* Resolve window |
| UI wildly over/undersized on HiDPI | Qt5 picks an integer scale from physical DPI |
| Fusion pick whip blurs and darkens the whole screen, with a stray title bar or gray rectangle | Hyprland blur, border and Omarchy 4.6's title bar on Resolve's transparent drag overlay |

## Quick start

```sh
git clone <this repo> && cd omarchy-davinci-resolve
sudo bash install.sh
```

That installs `/usr/local/bin/omarchy-resolve-fix` and a **pacman hook** that
re-applies the fixes automatically on every `davinci-resolve-studio` upgrade —
the packaging problems below come back every time the package is reinstalled,
so a one-shot fix is not enough.

That hook is the whole point — without it every upgrade silently undoes the
packaging fixes. Verify it landed rather than assuming:

```sh
ls -l /etc/pacman.d/hooks/99-davinci-resolve-fix.hook
```

Check status at any time (changes nothing, needs no privileges, exits non-zero
if anything is broken):

```sh
omarchy-resolve-fix --check
```

`install.sh` then runs [`install-user.sh`](install-user.sh) as you, for the
per-user half:

| Installed to | What |
| --- | --- |
| `~/.local/bin/davinci-resolve` | Launcher wrapper ([HiDPI scaling](#hidpi-scaling)) |
| `~/.local/share/applications/DaVinciResolve.desktop` | Launcher entry pointed at the wrapper |
| `~/.config/hypr/davinci-resolve.lua` | [Window rules](#window-rules) |

It also adds a single `require("hypr.davinci-resolve")` line at the end of
`~/.config/hypr/hyprland.lua`, then reloads Hyprland and fails if
`hyprctl configerrors` reports anything. Changed files are backed up as
`<file>.bak.<epoch>`.

**To pick up changes later**, `git pull` and re-run the per-user half. No sudo
needed, and it is safe to repeat:

```sh
bash install-user.sh
```

Edit the copies in this repo, not the installed ones; `install-user.sh`
overwrites `~/.config/hypr/davinci-resolve.lua` and the wrapper. If you pasted
Resolve rules into `hyprland.lua` by hand from an older version of this repo,
it warns, because they would now apply twice. Delete the pasted copies. It
also removes `resolve-settle` and `resolve-cleanfeed` left behind by versions
before Omarchy 4.6.

---

## Root causes

### 1. Micro / Mini panel is never detected

The most damaging one, and the least obvious. `DaVinciPanelDaemon` and
`libDaVinciPanels.so` load the panel API library by **absolute hardcoded
path**:

```
/usr/lib64/libDaVinciPanelAPI.so
/usr/lib64/libFairlightPanelAPI.so
```

Blackmagic's official `.run` installer puts them there. The AUR package ships
them only inside `/opt/resolve/libs`, so the `dlopen` fails. The API version
then falls back to its `0.0` default and the daemon gives up **before it ever
enumerates hardware**:

```
Unsupported DaVinci Panel API Version (0.0), please update
```

That message is misleading — nothing needs updating, and the panel firmware is
irrelevant. Because the path is absolute, `LD_LIBRARY_PATH` cannot help; the
files must exist at that path. On Arch `/usr/lib64` is a symlink to `/usr/lib`,
so linking into `/usr/lib` is what makes it resolve.

Confirmed by intercepting that single `dlopen` with an `LD_PRELOAD` shim:

```
before:  Unsupported DaVinci Panel API Version (0.0), please update
after:   DaVinci Panel API Version: 1.0
         Panel arrived
         DVPB panel: DaVinci Resolve Panel Mini
```

Worth ruling out first, since they look like the obvious suspects and are not:
udev permissions are already correct (the package's `99-BlackmagicDevices.rules`
sets `MODE="0666"` for vendor `1edb`), and no kernel driver claims any of the
panel's six interfaces.

### 2. DDM is dead, so no AI features

`/opt/resolve/Extras` must be writable by your user, and the package leaves it
root-owned. Older AUR builds did not create it at all; since 21.1.1 the
package creates it, but owned by root. Either way Resolve, running as your
user, cannot write there:

```
Failed to initialize DDM: failed to create storage dir '/opt/resolve/Extras'
  (error 'Permission denied')
DDM init failed.
```

DDM is the DaVinci Download Manager, which fetches Resolve's downloadable
content packages. With it dead, Resolve never even reports that anything is
missing. On the machine this was found on, fixing it immediately pulled:

- **Tensor RT Engines — 2.23 GiB.** The NVIDIA inference engines behind the
  whole DaVinci Neural Engine feature set: Magic Mask, Voice Isolation, Super
  Scale, Depth Map, Object Removal, Smart Reframe, Text-Based Editing.
- **AI Motion Deblur — 18.5 MiB.**

If you have an NVIDIA GPU and Resolve's AI features have felt absent or slow,
check this before anything else:

```sh
grep -i ddm ~/.local/share/DaVinciResolve/logs/ddm.log | tail
```

Healthy output names installed packages; broken output repeats the permission
error once per launch.

Fixing this also silences a *third* unrelated-looking warning, which turns out
to be collateral from the same cause:

```
The DaVinci Control Panels Setup application is not compatible with this
version of Resolve. Please re-install Resolve with the DaVinci Control Panels
Setup application option enabled in the installer.
```

### 3. Fairlight scratch directory

Same shape, smaller blast radius. `/opt/resolve/Fairlight` is missing or
root-owned:

```
mkdir failed for directory '/opt/resolve/Fairlight' (errno 13)
```

### 4. Studio forgets its licence key

`/opt/resolve/.license` *is* shipped by the package, but root-owned. Resolve
Studio writes its activation there, so on a clean install the key cannot be
saved and Studio asks for it again on every launch. Omarchy's own installer PR
([#10110](https://github.com/omacom/omarchy/pull/10110)) chowns this directory
for the same reason; `omarchy-resolve-fix` now handles it too.

### Window rules

Omarchy 4.6 handles most of Resolve's window management itself: the main
window, dialogs, the modal pointer warp (`no_follow_mouse`, from
[omarchy PR #6919](https://github.com/omacom/omarchy/pull/6919)), and a
draggable, floating dual-screen window with the new title bars. Earlier
versions of this repo pinned monitors, tiled the big windows, suppressed
Resolve's X11 events and ran a `resolve-settle` watcher for dual-screen
placement. Tested without any of that on 4.6.1, none of it was needed. Three
problems remain, and [`hypr/davinci-resolve.lua`](hypr/davinci-resolve.lua)
fixes them with three rules. `install-user.sh` loads it from the end of
`~/.config/hypr/hyprland.lua`. User config loads after Omarchy's defaults, and
a later rule of the same type wins.

**`stay_focused` traps focus.** Omarchy applies `stay_focused = true` to
*every* Resolve window, then exempts a short allowlist of titles: the main
window, Project Manager, Preferences, Find Directory and `Dialog`. Everything
else pins the focus:

- **Project Settings** is not on the list. Open a file picker from inside it
  and the two windows fight over focus, so clicks land on the wrong window or
  do nothing.
- Resolve's popups, file pickers and the **dual-screen window** all map with
  the generic title `resolve`. With Dual Screen on, no other application
  could be clicked at all until Dual Screen was turned off again.

`no_follow_mouse` already stops the pointer warping back into a modal, so
`stay_focused` buys nothing; the rule sets it to false on every Resolve
window. Dropping it upstream is
[omarchy PR #9508](https://github.com/omacom/omarchy/pull/9508). Delete the
rule once a release ships that. To see which titles Resolve uses:

```sh
DISPLAY=:0 xdotool search --class resolve getwindowname %@ | sort -u
```

**The Fusion pick whip blurs the screen.** A pick-whip drag opens three
floating, mostly transparent X11 windows titled just `resolve`, one per X11
output and sized to it (1920x1080, 1920x1080 and 3008x1692 here). Omarchy's
glass style blurs and darkens (`brightness = 0.75`) whatever sits behind
them, so the whole screen frosts over the control you are aiming at. With the
blur off, the windows' border still showed as a gray rectangle, and Omarchy
4.6 adds a title bar to every floating window, which drew a stray bar across
the screen mid-drag.

`no_blur` goes on every Resolve window, since they are all opaque anyway.
`border_size = 0`, `no_shadow` and `hyprbars:no_bar` go on windows titled
exactly `resolve`. That also covers menus and tooltips, which drew no bar in
practice. Dialogs with real titles keep their borders and bars.

**Trade-off:** the dual-screen window is titled `resolve` too, and Hyprland
sees no other difference between it and the overlays, so it loses its title
bar. Move it with **SUPER + drag**, or tile it with **SUPER+T**. A Lua
`window.open` hook could tell them apart by size (the overlays are exactly
monitor-sized), but that is a guess, so it is not done here.

### HiDPI scaling

Resolve bundles Qt5 with **only** the `xcb` platform plugin — there is no
Wayland plugin in `/opt/resolve/libs/plugins/platforms` — while Omarchy exports
`QT_QPA_PLATFORM="wayland;xcb"` session-wide. Resolve probes Wayland, fails,
and falls back. Harmless but worth pinning.

The real problem is scale. With `xwayland { force_zero_scaling = true }`
(Omarchy's default), Hyprland hands XWayland the native pixel buffer and the
client must scale itself. Qt5 instead derives an **integer** devicePixelRatio
from the monitor's physical DPI. A 27" 4K panel reports ~163 DPI, so Qt picks
2.0 — but if you run that display at 1.5, Resolve's UI ends up ~33% larger than
every other window, and its logical workspace collapses to 1920x1080 instead of
2560x1440.

[`bin/davinci-resolve`](bin/davinci-resolve) pins the platform to `xcb` and sets
`QT_SCALE_FACTOR` from the Hyprland scale of the display Resolve runs on.
`install-user.sh` installs it to `~/.local/bin` and writes a user desktop entry
that is a copy of the packaged one with only `Exec=` changed. It keeps
`StartupWMClass=resolve`, so the window rules still match.
`~/.local/share/applications` takes precedence over `/usr/share/applications`,
so the override survives package upgrades.

Edit `preferred_monitor` in the script, or override per launch:

```sh
davinci-resolve                      # preferred display's scale
RESOLVE_SCALE=1.5 davinci-resolve    # explicit factor
RESOLVE_MONITOR=DP-1 davinci-resolve # follow another display's scale
```

**Multi-monitor caveat.** Qt applies one `QT_SCALE_FACTOR` to every screen and
reads it once at startup, so a Resolve session spanning displays of *different*
Hyprland scale cannot be correct on both. Spanning two displays that share a
scale is pixel-correct; otherwise pick the value that suits your primary and
accept the secondary being off.

**Check the wrapper is actually being used before blaming its settings.** The
packaged `.desktop` entry launches `/opt/resolve/bin/resolve` directly, and so
does anything started from a shell — in either case none of the environment
above is applied, and the symptoms come back looking like a new bug. The wrapper
`exec`s the real binary, so the process name is identical either way; the
environment is what tells them apart:

```sh
# -o picks the oldest match: Resolve renames its main thread to "GUI Thread",
# so `pgrep -x resolve` finds nothing and `pgrep -f` can catch helpers too.
tr '\0' '\n' < /proc/$(pgrep -of '/opt/resolve/bin/resolve')/environ |
  grep -E 'QT_SCALE_FACTOR|QT_QPA_PLATFORM|GDK_SCALE'
```

Through the wrapper you get `QT_QPA_PLATFORM=xcb`, a `QT_SCALE_FACTOR`, and no
`GDK_SCALE` at all. Launched directly you get Omarchy's session-wide
`QT_QPA_PLATFORM=wayland;xcb`, no `QT_SCALE_FACTOR`, and a stray `GDK_SCALE=2`
that confuses the portal file picker.

Do not diagnose scaling from the `Screen:` line in
`~/.local/share/DaVinciResolve/logs/resolve_graphics_log.txt` — it reports the
primary X screen, not the monitor the window is on. Use
`hyprctl clients` and look at the window's `monitor` field.

---

### Known limits of the slim setup

- **Dragging the dual-screen window to the right-hand monitor** can snap it
  back halfway across the seam. XWayland orders the outputs HDMI-A-1, DP-1,
  DP-2 left to right, but Hyprland has HDMI-A-1 on the right, so Resolve sees
  the window cross into a different screen and asks to reposition it. Hyprland
  honours that for floating X11 windows. Tile it (**SUPER+T**) or move it to a
  workspace on that monitor with the keyboard, then fullscreen it.
- **Video Clean Feed** is not placed any more. It used to land on the wrong
  monitor at the wrong size for the same layout reason, and `resolve-cleanfeed`
  moved it. Restore that script from git history if you use the clean feed.
- **Dragging files from Folio (or any Wayland app) into the Media Pool**
  does nothing; use Resolve's own Media browser. Hyprland 0.57.2 builds the X11
  drop offer for the *keyboard*-focused window rather than the one under the
  pointer (`updateDrag` → `createX11DataOffer(keyboardFocus, …)`), and
  Omarchy's `no_follow_mouse` keeps focus on the file manager, so Resolve is
  never sent the drag. Even when it is, Hyprland swaps the drag data for the
  clipboard right after the drop
  ([hyprwm/Hyprland#11179](https://github.com/hyprwm/Hyprland/discussions/11179)).

## Upgrading

Run this first, every time, after `davinci-resolve-studio` changes version:

```sh
omarchy-resolve-fix --check
```

It exits non-zero if anything needs fixing and, since the 21.1 pass, also warns
when the pacman hook is missing.

**The failure mode to know about.** `install.sh` is what makes any of this
survive an upgrade, and it is easy to clone this repo, apply the fixes by hand,
and never run it — the fixes work, so nothing tells you the automation is not
there. Confirm it actually landed:

```sh
ls -l /etc/pacman.d/hooks/99-davinci-resolve-fix.hook /usr/local/bin/omarchy-resolve-fix
```

**A missing hook can hide for a long time.** If `/opt/resolve` has ever been
`chown -R`'d to your user wholesale, every path this repo repairs is already
writable, so upgrades keep working and the absent hook goes unnoticed until the
day the tree comes back root-owned. The package itself records `root:root` for
all 5,529 of its entries — check what you actually have:

```sh
stat -c '%U %n' /opt/resolve /opt/resolve/Extras /opt/resolve/.license
```

A blanket `chown -R` on `/opt/resolve` is broader than anything here needs;
`omarchy-resolve-fix` touches only the three directories that must be writable.

**What the 21.2 upgrade changed.** Nothing in this repo broke. The AUR had
21.2-1 on release, so no `pkgver` bump was needed, but its PKGBUILD still
removes the bundled glib by exact soversion, so the glob patch still applies
(see [`aur/README.md`](aur/README.md)). Omarchy 4.5 now ships
`no_follow_mouse`, so that part of the window rules was dropped; its
`stay_focused` allowlist still misses Project Settings and the generic
`resolve` popups, so that override stays. The Fusion pick-whip blur and gray
rectangle turned up on this pass.

**What Omarchy 4.6 / Resolve 21.2.1 changed.** The packaging fixes and the
pacman hook are untouched and still required: Omarchy 4.6 does nothing about
the AUR package's missing directories or panel libraries. The AUR lagged
again (still 21.2-1), so `pkgver` and the first checksum were bumped by hand;
the glob patch applied unchanged. On the window side, Omarchy 4.6 made most of
this repo redundant. See [Window rules](#window-rules): the monitor pinning,
tiling, event suppression, dialog sizes, `resolve-settle` and
`resolve-cleanfeed` were all removed, leaving three rules.

**What the 21.1 upgrade did not break.** The panel API symlinks point *into*
`/opt/resolve/libs`, so they kept resolving to the new 21.1 libraries with no
action needed, and DDM's installed packages carried over intact:

```sh
tail -4 ~/.local/share/DaVinciResolve/logs/ddm.log
```

Healthy output names the build and the packages it found — for 21.1, `DDM 1.4-a13
(Linux/x86_64), DaVinci Resolve Studio 21.1 build 17` followed by
`2 known packages installed totalling 2.25 GiB`.

**Upgrading Resolve itself** — bumping `pkgver`, the checksum, and the
bundled-library globs in the AUR PKGBUILD — is written up separately in
[`aur/README.md`](aur/README.md), along with the patch to reapply. yay wipes its
cache directory on every update, so those edits do not survive on their own.

**Window rules are the part that does change between releases.** Resolve adds
and renames dialogs, and Omarchy's title allowlist lags behind — re-check the
titles after any Resolve upgrade with the `xdotool` one-liner above.

## Known-unfixed

The panel daemon aborts during shutdown inside
`HIDLinuxManager::Stop` → `udev_monitor_unref`, adding an entry to
`~/.local/share/DaVinciResolve/crash_archive.txt` on some exits. It happens
after teardown has begun and appears to be harmless, but it is a genuine bug
in Resolve's Linux build and there is no workaround from outside the binary.

## Files

| Path | Purpose |
| --- | --- |
| `install.sh` | Installs the repair script + pacman hook, applies fixes, then runs `install-user.sh` |
| `install-user.sh` | Per-user half: launcher, helpers, desktop entry, Hyprland rules (re-run after `git pull`) |
| `bin/omarchy-resolve-fix` | Idempotent repair; `--check` to audit, `--user` to set owner |
| `bin/davinci-resolve` | Launcher wrapper: pins `xcb`, sets `QT_SCALE_FACTOR`, drops `GDK_SCALE` |
| `hypr/davinci-resolve.lua` | Hyprland window rules: drop `stay_focused` (PR #9508); no blur, border or title bar on the pick-whip overlays |
| `aur/` | Building the AUR package by hand, and the local PKGBUILD patch |

## Upstream

[omarchy PR #10110](https://github.com/omacom/omarchy/pull/10110) (open) adds an
`omarchy install davinci-resolve [free|studio]` menu entry that builds the AUR
package, preinstalls the right OpenCL provider for your GPU, and chowns
`/opt/resolve/.license`. Useful, but note what it does **not** do: it does not
create `Extras` or `Fairlight`, and it does not link the panel API libraries. If
it lands, everything in this repo except the licence fix is still required.

The two packaging problems are AUR `davinci-resolve-studio` bugs — the PKGBUILD
should create both directories and link both panel libraries. The underlying
fragility is Blackmagic's: loading a bundled library through an absolute
`/usr/lib64` path, and reporting the resulting failure as a version error
rather than a load error.
