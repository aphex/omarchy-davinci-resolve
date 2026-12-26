-- DaVinci Resolve on Omarchy 4.6: the problems Omarchy's own rules don't cover.
-- Everything else (dialogs, focus, placement, dual screen) Omarchy 4.6 handles.

-- No backdrop blur. Fusion's pick whip draws on a large, mostly transparent
-- X11 overlay window; with Omarchy's glass blur the whole screen blurs and
-- darkens while you drag. Resolve's real windows are opaque, so blur buys
-- nothing anywhere in Resolve.
o.window(".*[Rr]esolve.*", { no_blur = true })

-- No titlebar, border or shadow on Resolve's untitled windows: the pick-whip
-- overlay, dropdown menus, popups and tooltips all map titled just "resolve".
-- Omarchy 4.6 puts a titlebar on every floating window, which drew a stray bar
-- across the pick-whip overlay. Trade-off: the dual-screen window is also
-- titled "resolve", so it loses its bar too -- move it with SUPER+drag or tile
-- it with SUPER+T. Real dialogs have their own titles and keep theirs.
o.window({ class = "^resolve$", title = "^resolve$" },
  { border_size = 0, no_shadow = true, ["hyprbars:no_bar"] = true })

-- Omarchy pins stay_focused on every Resolve window except a short title
-- allowlist; the dual-screen window (titled "resolve") isn't on it, so with
-- Dual Screen on no other app could be clicked. no_follow_mouse (Omarchy's)
-- already stops the modal pointer warp, so stay_focused buys nothing.
o.window(".*[Rr]esolve.*", { stay_focused = false })

-- Tile the main window instead of floating it; Omarchy's rule still makes it
-- fullscreen. On a workspace using the scrolling layout, Hyprland 0.57 re-hides
-- everything above a *floating* fullscreen window each time the layout
-- recalculates, so right-click menus opened but were never seen, only flashing
-- as they closed. A tiled fullscreen window keeps its menus on top.
o.window({ class = "^resolve$", title = "^DaVinci Resolve( Studio)? - .+$" }, { float = false })
