-- DaVinci Resolve window rules for Hyprland under Omarchy.
--
-- Verified against Omarchy 4.5.0, Hyprland 0.56.2, Resolve Studio 21.2.
--
-- Installed by install-user.sh to ~/.config/hypr/davinci-resolve.lua and
-- loaded by require("hypr.davinci-resolve") at the end of hyprland.lua. User
-- config loads after Omarchy's defaults, and a later rule of the same type
-- wins. Edit this copy in the repo and re-run install-user.sh; the installed
-- copy is overwritten.

-- ---------------------------------------------------------------------------
-- Focus: drop stay_focused.
--
-- Omarchy's rules (default/hypr/apps/davinci-resolve.lua) put
-- stay_focused = true on *every* Resolve window, then exempt an allowlist of
-- titles. As of Omarchy 4.5 that list is the main window, Project Manager,
-- Preferences, Find Directory and Dialog -- it still misses:
--
--   * "Project Settings".
--   * Resolve's transient popups, menus and file pickers, which all map with
--     the generic title "resolve". (Confirm with
--     `DISPLAY=:0 xdotool search --class resolve getwindowname %@` while one
--     is open.)
--
-- Every window that misses the allowlist pins the focus. Open a second dialog
-- from inside the first -- Project Settings -> a file picker, Preferences ->
-- Media Storage -> Add -- and the two fight over focus, so clicks land on the
-- wrong window or appear to do nothing at all.
--
-- Omarchy 4.5 ships no_follow_mouse for Resolve (PR #6919), which is what
-- stops the pointer warping back into a modal, so stay_focused buys nothing
-- on top of it. PR #9508 drops it upstream; delete this once that ships.
o.window(".*[Rr]esolve.*", { stay_focused = false })

-- No backdrop blur. Omarchy's glass style enables decoration:blur (with
-- brightness 0.75), and Fusion's pick whip draws its line on a fullscreen,
-- mostly transparent X11 overlay -- so dragging a pick whip blurred and
-- darkened the whole screen, hiding the control you were aiming at. Every
-- other Resolve window is opaque, so blur buys nothing anywhere in Resolve.
o.window(".*[Rr]esolve.*", { no_blur = true })

-- No border on Resolve's untitled windows. The pick whip's canvas is a
-- floating window titled just "resolve", sized from XWayland's coordinates
-- (1920x1080 or 3008x1692 here), so its border drew a stray gray rectangle
-- across the screen during a drag. The same generic title covers Resolve's
-- menus and popups, which do not need a border either; real dialogs (Project
-- Settings, Preferences, file pickers) have their own titles and keep theirs.
-- The dual-screen window and the clean feed are retitled as they map, so rules
-- re-evaluate and they are unaffected.
o.window({ class = "^resolve$", title = "^resolve$" }, { border_size = 0, no_shadow = true })

-- ---------------------------------------------------------------------------
-- Undersized dialogs.
--
-- Resolve is XWayland-only, so Hyprland honours whatever geometry its dialogs
-- ask for -- and on HiDPI they ask for far too little. "Find Directory" opens
-- at 322x400 every time. 875x600 is Omarchy's own floating-window size. The
-- other titles come from PR #9508 and simply do not match if Resolve never
-- uses them.
o.window({
  class = ".*[Rr]esolve.*",
  title = "^(Find Directory|Open|Save As|Project Media Location)$",
}, { float = true, center = true, size = { 875, 600 } })

-- The Project Manager also opens undersized on HiDPI.
o.window({ class = "^resolve$", title = "^Project Manager$" }, { center = true, size = { 1600, 1000 } })

-- ---------------------------------------------------------------------------
-- Dual-screen placement. Pairs with bin/resolve-settle.
--
-- Monitors are matched by *description* (`hyprctl monitors`), never port
-- name, since ports reshuffle across reboots and replugs. Set this to your
-- main display, and RESOLVE_MAIN_DESC / RESOLVE_SECOND_DESC in resolve-settle
-- to match. Skip this whole section on a single-monitor setup.
local resolve_main_monitor = "desc:ASUSTek COMPUTER INC PA32QCV W1LMSV004337"

-- Main window and the Project Manager open on the main monitor, whichever
-- monitor had focus at launch.
o.window({ class = "^resolve$", title = "^(DaVinci Resolve( Studio)? - .+|Project Manager)$" },
  { monitor = resolve_main_monitor })

-- Omarchy floats every Resolve window. For the two big windows that is what
-- lets them wander: Hyprland honours an X11 client's position requests for
-- floating windows, and Resolve sends them in XWayland's output coordinates,
-- which do not line up with Hyprland's -- so the main window "jumps" monitors.
-- Tiled (and fullscreen on top), the workspace owns their geometry. Dialogs
-- keep Omarchy's float. The second window maps as plain "resolve", the same
-- title as every dialog; resolve-settle retitles it "Resolve Second Screen"
-- and un-floats it.
o.window({ class = "^resolve$", title = "^(DaVinci Resolve( Studio)? - .+|Resolve Second Screen)$" },
  { float = false })

-- Stop Resolve bouncing its two big windows. Via X11 it asks to fullscreen,
-- un-fullscreen, pick a fullscreen output and raise/focus itself as it changes
-- pages or modes; each request can move the window or pull focus -- and the
-- workspace -- to another monitor. Ignore them all: placement belongs to these
-- rules and resolve-settle, and SUPER+F still toggles fullscreen by hand.
-- "maximize" is kept from Omarchy's catch-all rule, which this replaces for
-- these windows.
o.window({ class = "^resolve$", title = "^(DaVinci Resolve( Studio)? - .+|Resolve Second Screen)$" },
  { suppress_event = "maximize fullscreen fullscreenoutput activate activatefocus" })

-- Panic button: every Resolve window back to its monitor, fullscreen.
o.bind("SUPER + ALT + R", "Settle DaVinci Resolve windows", "resolve-settle")
