# PictureLibrary

A photo library for the Gershwin desktop: import photos, find them by
event, date or album, rate and describe them, edit them without touching
the originals, and show or export them.

## Features

- **Import** with File > Import... or by dragging files and folders onto
  the window or a source. Photos are copied into
  `~/Pictures/PictureLibrary/Originals`, in a folder for the day of the
  import, or, with the preference turned off, referenced where they are.
  Photos already in the library are skipped; a photo without a camera
  date takes the date of its file.
- **Cards and cameras** with a DCIM folder show under Devices: import
  the new photos or those chosen, each copy checked against the card,
  which is never written to; Eject where udisksctl is installed.
- **Events**: each import is grouped by the date taken (per day, per
  week, at gaps of eight hours, or one event per import). The events grid
  shows a key photo for each event; moving the pointer across it skims
  through its photos. Events can be renamed and merged, and any photo can
  be made the key photo.
- **Sources**: Library (Events, Photos, Trash), Recent (Last Import,
  Last 12 Months) and Albums (albums, folders of albums, and smart albums
  with rules on rating, keywords, title, description, event, date taken,
  camera and whether a photo is edited).
- **Browsing**: a thumbnail grid with a size slider in the bottom bar.
  Only what is in view is drawn; thumbnails are made by background
  workers and cached on disk, so thousands of photos scroll smoothly.
  Selection by click, Shift-click, Command-click, rubber band and the
  arrow keys; search over titles, keywords, descriptions, cameras, event
  and file names.
- **Viewing**: double-click opens a photo large, with previous and next.
  A full screen slideshow, drawn with OpenGL, slowly pans and zooms
  over each photo (the Ken Burns effect) and dissolves or fades through
  black into the next, with music from a SoundLibrary playlist or chosen
  songs if wanted (played with Player's engine; the music library is
  only read), the photos spread over the music's length on request.
- **Information**: title, 0 to 5 stars, keywords and description, and an
  Info panel with the pixel size, file details, and the date, camera and
  exposure read from the EXIF data (parsed in the program, no extra
  library).
- **Editing without touching the original**: rotate, crop (any shape,
  the photo's own, square, 4 x 3, 3 x 2, 16 x 9), straighten by up to 10
  degrees, brightness, contrast and saturation, and Revert to Original.
  Edits are stored with the photo and applied whenever a picture of it is
  made.
- **Export** to a folder as JPEG or PNG, at full size or a smaller one,
  named after the files or the titles, with the edits applied.
- **Storage**: the library is a SQLite database
  (`~/Pictures/PictureLibrary/Library.sqlite`) in WAL mode with its schema
  version in `PRAGMA user_version` and step by step migrations. Every
  change is a small transaction written in the background shortly after
  it is made; the library is never written as a whole.

The folder can be changed with
`defaults write PictureLibrary PictureLibraryFolder /path/to/folder`.

PictureLibrary does not register for any file types; opening pictures
stays with Preview.

## Building

```
cd PictureLibrary
gmake
sudo gmake install GNUSTEP_INSTALLATION_DOMAIN=SYSTEM
```

It needs SQLite 3 (found with `pkg-config`, else linked as `-lsqlite3`)
and nothing else beyond the GNUstep libraries.

## Tests

The model (photos, edits and their rendering, EXIF reading, events,
smart album rules, the library, the database and its writer, the
window's view state, finding cards and checking copies from them) is
Foundation only and covered by ObjectTesting tools, all headless:

```
cd PictureLibrary/Tests
gnustep-tests --sequential .
```

`gnustep-tests` writes a `GNUmakefile`, `obj/`, `tests.log` and
`tests.sum` there; they are not part of the sources.

## Layout

- `Sources/Model`: Foundation only, the library and its rules.
- `Sources/Import`: reading pictures, thumbnails, import and export,
  all off the main thread.
- `Sources/UI`: the window and its panels.
- `Resources`: the icon (`PictureLibrary.svg`, rendered to
  `PictureLibrary.png` with `svgconvert -background none
  PictureLibrary.svg -resize 128x128 PictureLibrary.png`) and the help
  text.
