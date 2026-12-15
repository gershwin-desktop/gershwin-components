---
name: build-catalog
description: Add, update or check applications in Build's catalog (Build/Resources/Catalog.plist), the list Build compiles from source and AppGarden shows on developer setups. Use when adding an app to the catalog, filling in categories, icons or screenshots, or checking that entries still build.
---

# Build catalog

`Build/Resources/Catalog.plist` lists applications Build can clone, compile
and install. AppGarden lists the same entries (with their icon, screenshot and
category) when `/Developer/Library/Sources` exists, and its Get runs
`Build -catalogBuildName <Name> -autoInstallLaunch`. Both read the copy of the
`dev` branch, cached in
`~/Library/Caches/io.github.gershwin-desktop.Build/Catalog.plist`.

## Keys of an entry

| Key | Required | What it holds |
| --- | --- | --- |
| `Name` | yes | Name shown in Build and AppGarden; usually the `.app` name, which is how AppGarden finds the installed app. |
| `GitURL` | yes | Clone URL (`https://github.com/owner/repo`). |
| `Description` | yes | One sentence for end users: what the app does. Never name the toolkit or platform (no GNUstep, OPENSTEP, Cocoa, NeXT, or OS names of other vendors). |
| `Category` | yes | One XDG main category AppGarden lists: `AudioVideo`, `Development`, `Finance`, `Game`, `Graphics`, `Network`, `Office`, `Science`, `System`, `Utility`. Pick the one a user would look in. |
| `IconURL` | no | https raw URL of the app icon (PNG or TIFF). |
| `ScreenshotURL` | no | https raw URL of a screenshot (PNG or JPEG). |
| `MakefilePath` | no | Path of the GNUmakefile inside the repository, when not at the top. |
| `MakeArgs` | no | Array of extra gmake arguments. |
| `Branch` | no | Branch to clone instead of the default. |
| `Submodules` | no | YES to clone submodules. |
| `Libraries` | no | Git URLs of libraries in repositories of their own, built and installed first, in order. |

Keep the entries in the order of the file; new ones go at the end of their
group. The file is an XML plist with tab indentation; `plistlib` writes it
back byte for byte, so scripts may load and dump it.

## Adding or updating entries

1. Add the entry with `Name`, `GitURL`, `Description` and `Category`
   (plus build keys the project needs).
2. Find the icon and a screenshot in the repository:

   ```bash
   python3 Build/tools/catalog-assets.py Build/Resources/Catalog.plist "$SCRATCH/catalog-repos" --write --only "<Name>"
   ```

   It clones without file contents (blobless), reads the app's Info.plist
   (`ApplicationIcon`, `CFBundleIconFile`, `NSIcon`; document type icons are
   skipped), then the makefile's `*_APPLICATION_ICON`, then an image named
   after the app, all within the makefile's folder. Screenshots come from a
   `screenshot(s)` folder or the README. URLs are percent-encoded. Without
   `--only` it fills every entry that lacks the keys; `--refresh` replaces
   existing ones. It ends by listing entries without a `Category`.
3. Check what it found: every URL must answer 200
   (`curl -s -o /dev/null -w '%{http_code}' URL`), and the icon must be the
   application's, not a document or toolbar image. Fix by hand when not.
   Leave `IconURL` out rather than point at a wrong image.
4. Check that the entry builds: copy the plist into the cache above and run
   `/System/Applications/Build.app/Build -catalogBuildName "<Name>" -noGui`.
   Apps that need another operating system (headers Build's preflight does
   not find here) may fail on this machine; say so instead of dropping them.
5. Commit as `Build: <what the catalog gains>` to `dev`.

## Categories for many entries at once

A cheap subagent can assign categories from the descriptions: give it the
list of names and descriptions and the ten keys above, ask for JSON
`{Name: Category}`, review the result, then write it with `plistlib`,
placing `Category` after `Description`.
