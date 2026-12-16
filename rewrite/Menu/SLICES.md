# Slices of MenuNext

What each slice of ARCHITECTURE.md section 10 brought, how it was checked,
what it decided and what it left open. Lines are counted with
`Tools/loc.sh` (code without comments and blank lines).

## S1: the bar window

MenuNext.app (`rewrite/Menu/GNUmakefile`, installed next to Menu.app)
puts up the empty bar: the window on the primary monitor at the theme's
height and the toolkit's scale, its background and rounded corners drawn
by one opaque view, the dock properties and the strut, the slide-in, and
the inspector answering as `MenuNext`.

Lines: 311 of its own (`Sources`), 534 shared with the old Menu
(`PrimaryMonitor`, `MenuBarGeometry`, `MenuInspector`, compiled from
`Menu/`).

Checked:
- Builds with zero warnings (`Tests/ci-build.sh` builds MenuNext too).
- Pixels: the bar's middle and both corners are the same as the old
  Menu's at scale 1 and 2 (ImageMagick compare on a private display; the
  A/B grab compares the whole bar from S2 on, when both show menus).
- `scenarios/bar-geometry.sh` (new): at the top across the screen, dock,
  sticky, strut, work area, and the same after the screen shrinks and
  grows again; passes on both Menus.
- Scale change through the Display pane's new notification (dev
  46d7e5b2): 1 to 2 and back gives the old Menu's frame, strut and work
  area.

Decided:
- The theme's menu client (GershwinBehaviors) and the defaults domain
  know the menu server by its process name, so MenuNext sets its
  NSProcessInfo name to `Menu` before anything reads the defaults; the
  kernel's name stays `MenuNext`, so `pgrep -x Menu` still means the old
  one.
- Q078, Q080, Q085: under gershwin-windowmanager the work area follows a
  changed strut at once. MenuNext neither clears the strut before moving
  the bar, nor reapplies it five times after mapping, nor lays the bar
  out again 0.5 s after a screen change.
- Q084: no 1 s poll of GSScaleFactor; the Display pane posts
  `io.github.gershwin-desktop.ScaleFactorDidChange`. A `defaults write`
  from a terminal is not noticed until the next screen change.
- The toolkit (libs-gui as Gershwin builds it) switches a window to its
  screen's new factor by itself, keeping the content size in points, and
  may do so after the bar set its frame; a frame given in device pixels
  then came out doubled (3840x88 at scale 2). MenuNext gives the frame
  as the content size in points at the window's present factor, which
  ends right in either order. The old Menu reaches the same result only
  through its 0.5 s second layout.

Left for later slices:
- Status items host: the inspector reports no extras until phase 6.
- Signals and the instance takeover are S10; until then MenuNext must
  not be started on a display where Menu runs.
