# Preview

Pictures and PDFs on the Gershwin desktop: open a file from File Viewer,
page through it, zoom, rotate, edit a PDF's pages or export it.

- **Pictures:** PNG, JPEG, TIFF, GIF and BMP, and whatever else GNUstep's
  `NSBitmapImageRep` reads. The other pictures in the folder go down a
  sidebar (↑/↓ or a click moves through them; the search field narrows the
  list by name). Zoom with the toolbar, ⌘+ and ⌘-; ⌘0 fits the window, ⌘1
  is actual size. Rotate turns the picture a quarter; ⌘S saves it turned,
  and Preview asks when the window closes or you move on (a JPEG keeps its
  EXIF). The slideshow plays the folder full screen. The status bar shows
  "W × H pixels · FORMAT · size" and "N of M in folder". Photos are shown
  the way their EXIF says is up.
- **PDF:** rendered by Poppler (poppler-cpp's `page_renderer`) at the
  screen's resolution when a page is shown, so text stays sharp at any zoom;
  the last few pages and every thumbnail are kept. Page thumbnails go down
  the sidebar. The search field marks every match on the pages; "N of M"
  and its arrows (⌘G, ⇧⌘G) go between them, and the status bar counts them.
  Dragging across text selects it; ⌘C copies it, and the context menu has
  Copy and Search for "…".
- **Info** (⌘I): a picture's dimensions, file size, format, color and
  resolution, and when and with what camera it was taken when the file has
  EXIF; a PDF's pages, page size, title, author and producer.
- **Export** (⌘E): PNG, JPEG (with a quality slider), TIFF or PDF, full or
  half size, with the size the copy will be shown before it's saved. A PDF's
  page exports as a picture, or the PDF as itself.
- It looks like the rest of the desktop: standard controls in the window's
  toolbar, which the theme draws and View can hide or rearrange (Hide
  Toolbar, Customize Toolbar...), the theme's colors and selection in the
  sidebar, and a neutral gray behind the pages.
- A help book, `Resources/Preview.help`, which Help shows.

Its `Info-gnustep.plist` registers png, jpg/jpeg/jpe, tif/tiff, gif, bmp and
pdf (`NSTypes`), so File Viewer and the desktop open them in Preview, and so
do Screenshot and Scanner, which open what they save with `NSWorkspace`.
Someone already logged in picks the types up after `make_services`.

## Building

It needs GNUstep and poppler-cpp, Poppler's C++ library with its headers
and `poppler-cpp.pc`, found through `pkg-config`. The package is
`libpoppler-cpp-dev` on Debian, Ubuntu, Devuan and Zorin, `poppler` on
Arch, Artix, Manjaro, FreeBSD, GhostBSD, NextBSD and OpenBSD, and
`poppler-cpp-devel` on Void. Without it the build stops and says so. `PVPoppler.cc` is the only C++; the rest is Objective-C, built
with ARC.

```sh
. /System/Library/Makefiles/GNUstep.sh
gmake
gmake install        # /System/Applications/Preview.app
```

It installs as `/System/Applications/Preview.app`.

## In gershwin-components

This directory is imported from
[nextbsd/apps-preview](https://github.com/nextbsd/apps-preview) by Joseph
Maloney at commit 5d3b735b2229f574f68a438c681134e6519fc999, as plain files.
Changes made here: the GNUmakefile follows this repository's per-platform
conventions (Linux, FreeBSD, NextBSD, OpenBSD), the bundle identifier is
`io.github.gershwin-desktop.Preview`, the code is built with ARC, the
window takes the system's look instead of its own dark and light ones, and
names and words specific to the upstream system were replaced. The
`.DISABLED` file keeps the top-level `gmake` from building it until it is
ready; build it here with `gmake`.

Added here:

- **PDF page editing:** rotate (⌘L, ⌘R), cut, copy, paste and delete the
  chosen pages (also between windows and with other programs, as PDF on
  the pasteboard), reorder them by dragging thumbnails, drag them into
  another window or drop PDF files on the sidebar, Edit > Insert Pages
  from File, with undo and redo (⌘Z, ⇧⌘Z). Save (⌘S), Save As (⇧⌘S) and
  File > Save Selected Pages As write a new PDF with Preview's own writer
  (`PVPDFWriter`), which reads the file's structure itself (`PVPDFFile`:
  xref tables and streams, object streams, incremental updates, damaged
  files) and keeps the outline, links, forms and document info. It writes
  only what the kept pages use, deflates uncompressed streams, and packs
  objects into object streams from PDF 1.5 on. Encrypted
  PDFs open for reading, but their pages can't be edited, and Preview
  says why.
- **Table of contents** (View > Table of Contents, ⌥⌘3) in the sidebar,
  from the PDF's outline, following the pages through edits.
- **Search results** listed in the sidebar while searching, with the
  words around each match.
- **Go to Page** (⌥⌘G), **Zoom to Fit Width**, **Two Pages** side by
  side, and more in the Info panel (subject, keywords, modified, PDF
  version, encryption).

Preview links gnustep-gui, gnustep-base, poppler-cpp, zlib and libm.

`Tests/` holds ObjectTesting tools for the PDF reader and writer, the
page operations and the outline; they run headless with
`gnustep-tests --sequential .` there (Poppler checks every file written).

BSD 2-Clause; see [LICENSE](LICENSE).
