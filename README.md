# DaVinci Resolve on Omarchy

Fixes for DaVinci Resolve Studio installed from the AUR on Omarchy / Arch +
Hyprland. Everything here came out of debugging a working install that had
four separate problems, three of which fail **silently** — Resolve starts,
looks fine, and simply never tells you that a feature is missing.

Tested on Omarchy 4.5.0, Hyprland 0.56.2, DaVinci Resolve Studio 21.2
(`davinci-resolve-studio` 21.2-1 from the AUR), RTX 4070 Ti SUPER, with a
DaVinci Resolve Mini Panel. Originally written against Omarchy 4.0.1 /
Resolve 21.0.4 and re-verified on the 21.1 and 21.2 upgrades. See
[Upgrading](#upgrading) for what changed.

## What it fixes

| Symptom | Cause |
| --- | --- |
| Micro/Mini panel never detected | Panel API libraries missing from the hardcoded `dlopen` path |
| No AI features; nothing downloads | DDM cannot create `/opt/resolve/Extras` |
| Repeated Fairlight errors on every launch | `/opt/resolve/Fairlight` cannot be created |
| Studio re-asks for the licence key | `/opt/resolve/.license` stays root-owned |
| Modal dialogs trap the mouse pointer | Hyprland focus-follows-mouse vs. Resolve's dialogs |
| Dialogs steal focus / swallow clicks | Omarchy pins `stay_focused` on *every* Resolve window |
| UI wildly over/undersized on HiDPI | Qt5 picks an integer scale from physical DPI |
| Video Clean Feed on the wrong monitor, off-edge, wrong size | XWayland's X11 output layout differs from Hyprland's |
| Fusion pick whip blurs and darkens the whole screen, then leaves a gray rectangle | Hyprland blur and border on Resolve's transparent drag overlay |
| Dual-screen window lands on the wrong monitor; main window jumps | Same layout mismatch, plus floating windows honouring Resolve's X11 moves |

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
| `~/.local/bin/resolve-cleanfeed` | [Video Clean Feed](#video-clean-feed) placement |
| `~/.local/bin/resolve-settle` | [Dual-screen placement](#dual-screen-placement) |
| `~/.local/share/applications/DaVinciResolve.desktop` | Launcher entry pointed at the wrapper |
| `~/.config/hypr/davinci-resolve.lua` | [Window rules](#window-rules-dialogs-trapping-the-pointer-stealing-focus-eating-clicks) |

It also adds a single `require("hypr.davinci-resolve")` line at the end of
`~/.config/hypr/hyprland.lua`, then reloads Hyprland and fails if
`hyprctl configerrors` reports anything. Changed files are backed up as
`<file>.bak.<epoch>`.

**Before installing, set your monitors.** The dual-screen rules match displays
by description, and the defaults are this machine's. Edit
`resolve_main_monitor` in `hypr/davinci-resolve.lua` and `MAIN_DESC` /
`SECOND_DESC` in `bin/resolve-settle`.

**To pick up changes later**, `git pull` and re-run the per-user half. No sudo
needed, and it is safe to repeat:

```sh
bash install-user.sh
```

Edit the copies in this repo, not the installed ones; `install-user.sh`
overwrites `~/.config/hypr/davinci-resolve.lua` and the scripts. If you pasted
Resolve rules into `hyprland.lua` or bound `resolve-settle` in `bindings.lua` by
hand from an older version of this repo, it warns, because they would now apply
twice. Delete the pasted copies.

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

### Window rules: dialogs trapping the pointer, stealing focus, eating clicks

Not a packaging bug — a compositor interaction, and there are two layers to it.

**Layer one: the pointer warp.** With focus-follows-mouse, Hyprland warps the
cursor back into Resolve's modal dialogs, so **Preferences → Media Storage →
Add** becomes inescapable and the screenshot selector never receives pointer
input. `no_follow_mouse` fixes this. That is
[omarchy PR #6919](https://github.com/omacom/omarchy/pull/6919), which Omarchy
4.5 ships, so it no longer needs backporting. Check yours:

```sh
grep no_follow_mouse /usr/share/omarchy/default/hypr/apps/davinci-resolve.lua
```

**Layer two: `stay_focused`, which is the one that actually hurts.** Omarchy's
defaults apply `stay_focused = true` to *every* window whose class matches
Resolve, then exempt a short allowlist of window titles. The allowlist has never
kept up with Resolve. In Omarchy 4.5 it covers the main window, Project
Manager, Preferences, Find Directory and `Dialog`, but:

- **Project Settings** is not on it.
- Resolve's transient popups, menus and file pickers all map with the generic
  title `resolve`, so they are not on it either.

Anything that misses the allowlist pins the focus. With a single modal open that
merely looks like a modal grab — but open a second dialog from inside the first
(**Project Settings → a file picker**, **Preferences → Media Storage → Add**) and
two windows now both demand focus. They fight, and the result is exactly the
reported symptom: dialogs stealing focus, and clicks landing on the wrong window
or appearing to do nothing.

See for yourself which titles Resolve actually uses — this is how the missing
`Project Settings` turned up, and the answer changes between releases:

```sh
DISPLAY=:0 xdotool search --class resolve getwindowname %@ | sort -u
```

`no_follow_mouse` already solves the original complaint, so `stay_focused` buys
nothing here. Dropping it outright is
[omarchy PR #9508](https://github.com/omacom/omarchy/pull/9508) (open as of
2026-09-10), whose own summary notes the rule "has needed a longer release
allowlist in each of the last three changes".

**Layer three: dialogs open undersized.** Resolve is XWayland-only, so Hyprland
honours whatever geometry its dialogs ask for, and on HiDPI they ask for far too
little. Measured on 21.1, **Find Directory** opens at 322x400 every single time
and has to be dragged out by hand. The rules set it to 875x600 — Omarchy's own
floating-window size, and close to where it lands once resized.

PR #9508 reaches this by tagging `+floating-window`, which works from inside
Omarchy's config but *not* from a user one: the rules that act on that tag live
in `default/hypr/apps/system.lua`, already evaluated by the time user config
loads. Setting the geometry directly sidesteps the ordering.

All of these rules live in [`hypr/davinci-resolve.lua`](hypr/davinci-resolve.lua),
which `install-user.sh` loads from the end of `~/.config/hypr/hyprland.lua`.
User config loads after Omarchy's defaults, and a later rule of the same type
wins, which is what lets it neutralise Omarchy's.

`stay_focused` is a valid key in Hyprland's Lua config API as of 0.56.2.
Delete that rule once an Omarchy release ships PR #9508. The file also binds
**SUPER+ALT+R** to `resolve-settle` (see [Dual-screen
placement](#dual-screen-placement)); drop that line if you bind it elsewhere.

**Layer four: the Fusion pick whip.** Dragging a pick whip from an expression
blurred and darkened the entire screen, hiding the control you were aiming
at. Fusion draws the pick-whip line on a floating, fullscreen, mostly
transparent X11 window titled just `resolve`. Omarchy's glass style enables
`decoration:blur` (with `brightness = 0.75`), so everything behind that window
got frosted. With blur off, the window's 2px Hyprland border was still visible
as a gray rectangle. The window is sized in XWayland's coordinates
(1920x1080 or 3008x1692 here), so the rectangle doesn't line up with any
monitor.

Two rules fix it. `no_blur` goes on every Resolve window, since they are all
opaque anyway. `border_size = 0` and `no_shadow` go on windows titled exactly
`resolve`, which also covers Resolve's menus and popups. Dialogs with real
titles keep their borders.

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

### Video Clean Feed

**Workspace → Video Clean Feed → *output*** appears to do nothing, or puts the
feed on the wrong monitor, hanging off its edge at the wrong size. Resolve is
not at fault: it opens the feed as a borderless X11 window (class and title
`resolve`, type `TOOLTIP`) and asks for the chosen output's exact X11 geometry.
The problem is that XWayland's X11 layout is not Hyprland's layout. With
`force_zero_scaling` and mixed monitor scales, XWayland lays the outputs side by
side at native size in its own order:

```sh
DISPLAY=:0 xrandr --listmonitors          # X11 layout Resolve sees
hyprctl monitors -j | jq -r '.[] | "\(.name) \(.x),\(.y) scale \(.scale)"'
```

Measured here: X11 has HDMI-A-1 at `0,0`, DP-1 at `3840,0`, DP-2 at `7680,0`,
while Hyprland has DP-1 at `2560,0`, DP-2 at `5120,0`, HDMI-A-1 at `8128,126`.
Asking for HDMI-A-1 therefore landed the feed on DP-1, half off-screen at
1920x1080. No static window rule can fix it: the target depends on which output
you pick in Resolve.

[`bin/resolve-cleanfeed`](bin/resolve-cleanfeed) watches for the feed window,
reads the output Resolve *requested* from its `WM_NORMAL_HINTS` (Resolve's own
request, never the live X11 position, which Hyprland rewrites), retitles it
`Resolve Clean Feed`, and moves it to that monitor's active workspace
fullscreen. Switching outputs in Resolve is followed; **None** just unmaps it.
Focus is not moved, except that Hyprland focuses a window made fullscreen on the
workspace you are currently focused on — send the feed to a monitor you are not
working on. The X11 buffer stays at the output's native size (3840x2160 on a
4K panel), so the feed is 1:1 with the panel's pixels.

Two guards come from a real failure. When switching outputs, Resolve moves its
own window, and that move goes through the same broken translation, so the feed
can briefly drift onto another monitor. The first version made it fullscreen
straight after asking Hyprland to move it; the move had not landed, and the feed
went fullscreen over the **main Resolve window** instead, knocking that window
out of fullscreen too. The helper now:

- makes the feed fullscreen only once it is verifiably on the requested monitor,
  retrying on the next pass (every 0.5 s) otherwise;
- never places it on the monitor holding the main Resolve window — Resolve greys
  that output out, so it is never a genuine target.

Every decision is logged, which is the first thing to read if the feed ever
misbehaves:

```sh
cat "$XDG_RUNTIME_DIR/resolve-cleanfeed.log"
```

The launcher wrapper starts it with Resolve's PID and it exits with Resolve:

```sh
RESOLVE_CLEANFEED_DEBUG=1 resolve-cleanfeed    # run by hand, logging decisions
RESOLVE_NO_CLEANFEED=1 davinci-resolve         # launch without it
```

It uses Hyprland 0.56's Lua dispatchers (`hl.dsp.window.move` /
`hl.dsp.window.fullscreen` with `window = 'address:0x…'`), so it needs 0.56 or
later, plus `jq`, `xdotool`, `xprop` and `xrandr`.

### Dual-screen placement

With **Workspace → Dual Screen** on, Resolve opens a second full-size window
for scopes, bins and similar panels. Two things go wrong:

- That second window maps with the generic title `resolve`, the same title as
  every dialog, so no window rule can pick it out. It asks for an X11 output's
  exact geometry, and because XWayland's layout differs from Hyprland's (see
  Video Clean Feed above), Hyprland drops it on whichever monitor has focus.
- Omarchy floats every Resolve window. Hyprland honours a floating X11
  client's own position requests, and Resolve sends them in XWayland
  coordinates, so the **main** window can jump monitors when Resolve changes
  page or toggles fullscreen.

The rules in [`hypr/davinci-resolve.lua`](hypr/davinci-resolve.lua) pin the
main window and Project Manager to the main monitor, tile the two big windows
(so the workspace owns their geometry, not Resolve), and suppress Resolve's
own fullscreen and activate requests for them. **SUPER+F** still toggles
fullscreen by hand.

[`bin/resolve-settle`](bin/resolve-settle) does what a rule cannot. It finds
the second window from its X11 hints (NORMAL type, not transient, requesting
exactly an output's geometry), retitles it `Resolve Second Screen` so the rules
match it, and puts each big window fullscreen on its monitor. The launch
wrapper runs it as a watcher tied to Resolve's PID, and **SUPER+ALT+R** runs it
once to put everything back.

Monitors are matched by Hyprland *description*, never port name, because the
ports reshuffle across reboots. Set your own in both places:

```sh
hyprctl monitors -j | jq -r '.[] | "\(.name)  \(.description)"'
```

- `resolve_main_monitor` in `hypr/davinci-resolve.lua`
- `MAIN_DESC` / `SECOND_DESC` in `bin/resolve-settle`, or
  `RESOLVE_MAIN_DESC` / `RESOLVE_SECOND_DESC` per launch

```sh
resolve-settle                   # settle now (what SUPER+ALT+R runs)
RESOLVE_NO_SETTLE=1 davinci-resolve   # launch without the watcher
cat "$XDG_RUNTIME_DIR/resolve-settle.log"
```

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
rectangle (Layer four above) turned up on this pass.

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
| `bin/davinci-resolve` | Launcher wrapper: pins `xcb`, sets `QT_SCALE_FACTOR`, drops `GDK_SCALE`, starts `resolve-cleanfeed` and `resolve-settle` |
| `bin/resolve-cleanfeed` | Moves Video Clean Feed to the monitor Resolve asked for, fullscreen |
| `bin/resolve-settle` | Puts the main and dual-screen windows on their monitors, fullscreen |
| `hypr/davinci-resolve.lua` | Hyprland window rules: drop `stay_focused` (PR #9508), no blur/borders on overlays, dialog sizes, dual-screen placement |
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
