# Layers for Windows programs (experiment)

Bottler makes new applications in layers, see "In Bottler".

- `Loader/`: a Linux program without a C library (`make`, x86_64 and aarch64).
  It runs Wine with the libraries of one folder tree only, and with folders
  stacked on each other: the first takes every change, the others stay as
  they are. `Loader/layers.c` describes the file that `LAYERED_FOLDERS` names.
  It rewrites the system calls of each program and library as it is loaded, so
  it needs no root rights, no kernel module and no kernel filter.
  Code of the computer is refused; what belongs to a layer or to the tree is
  loaded.
- `Loader/list-sites.c`: writes the table of system calls once a tree is
  complete (`Loader/sites.h`), so that no program searches the libraries and
  all of them share their memory. It names the calls it had to leave alone;
  each has to be looked at.
- `Registry/`: a registry put together from layers before a start and taken
  apart afterwards, in the text form of Wine (`registry.h`); `registry-layers`
  does it by hand. `Bottler/Tests/Registry` has the unit tests.
- `Tests/registries.py`: the same with real registries, compared by a reader of
  its own.
- `collect-libraries.py`: collects every library Wine links to or opens by name
  from the packages of a Linux system. `left-out.list` says what is missing on
  purpose, and why.
- `Tests/compare-stack.py LOADER NEW-FOLDER [SEED [COUNT]]`: the same random
  file operations in a stack and in an ordinary folder; every result and every
  file must be the same, and the lower layers unchanged. Lists the loader has
  to refuse are tried after that. Run it as an ordinary user, with several
  seeds.
- `Tests/barriers.py LOADER-SOURCES`: on aarch64 a full barrier follows the
  taking of a turn in the table of kept answers (needs clang).
- `Tests/safety.c`: every way around the ordinary calls that could change a
  lower layer, and memory and processes as they are without the loader.
- `Tests/threads.c`: listings, new processes and signals at the same time.
- `Tests/features.c`: a Windows program that tries what needs the bundled
  libraries: sound, media, name lookup, an encrypted connection, printing,
  OpenGL and Direct3D 11.

- `make-library-list.py`: writes `Resources/Libraries.plist`, which says from
  which Debian packages (`packages.list`) Bottler takes which files, with
  addresses that stay and checksums, and makes the same tree here.

After a change of the Wine version or of `packages.list`:

    python3 make-library-list.py --date 20261201T000000Z --packages packages.list \
        --left-out left-out.list --wine WINE --cache CACHE --output TREE \
        --list ../Resources/Libraries.plist
    # WINE, with Mono and Gecko, copied to TREE/opt/wine
    Loader/obj/x86_64/list-sites TREE > ../Resources/Libraries.sites

and look at the calls `list-sites` names as left alone.

Whoever starts a Windows program sets its text size from `GSScaleFactor`
first (`-[BTPrefix useScreenScaleWithError:]`), with layers too.

The loader keeps programs from changing a lower layer by mistake. A program that
means to can get around it, so finished layers have to belong to another user
or be on a file system that is mounted read-only.

## Finished layers and time

Each program remembers what the layers below the first one answered, so these
must not change while programs run on them. Only the first layer is asked every
time. A layer cannot carry the mark `.wh..wh..opq` in its top folder. The
first layer of a folder cannot be a lower layer of any folder of the same
list, nor lie inside one or around one: the loader refuses such a list.

End the recording of a layer with one more start of Wine: files in use are
replaced at the next restart of Windows, and every layer above would do it again.

## In Bottler

New applications are made in layers (`BTLayeredStore`); applications made
before work as they did. Preferences > Install programs in layers switches back
to ordinary ones.

On FreeBSD and NextBSD (amd64) applications are always made in layers, since
Wine's libraries come from the layers only: nothing has to be installed below
`/compat`. The system has to have the Linux compatibility loaded and Linux's
`/proc` mounted below it; Bottler only checks that. Applications made there
without layers still use the libraries below `/compat` until made again.
Tried on a NextBSD live system in an emulator: 7-Zip was installed and
opened. Not yet tried on FreeBSD.

What is where, below `Bottler` in Application Support:

- `Layers/WINE-LIBRARIES`: the loader, Wine and its libraries, downloaded once.
- `Base/VERSION`: Windows without a program, made once and shared.
- `Resources/Windows` in the application: what the installer added.
- `Personal/IDENTIFIER/Changes`: what the person and the program changed.

`Layers` and `Base` are either in the LOCAL domain of GNUstep, for all users and
belonging to the administrator (`BTAdministrator` asks through `sudo -A`, once,
before the download), or in the USER domain. The preferences choose where new
ones go, all users unless changed; without the password Bottler offers the USER
domain. Of two the person's own is used, each layer by itself. `Personal` is
always in the USER domain.

### Which layers an application uses

Its `Resources/Info.plist` names them, and the names count at every start:

- `BottlerWineVersion`: Wine, and the Windows made with it.
- `BottlerLibrariesVersion`: the libraries.

They can be changed by hand to other versions. `Resources/Layers` holds the
lists of addresses and checksums of these versions (`Wine.plist`,
`Libraries.plist`, `Libraries.sites`). When a layer is not on the computer, as
after copying the application to another one, the application starts
`Bottler -restoreLayers APPLICATION`, which gets it in the same version, and then
goes on. Bottler's own lists are used for the versions they are for, those of the
application for any other; what only an application names is never installed for
all users. Another version needs its lists there too, with its `Version`.

What the person changed is not in the application and stays behind.

`BTLayeredPrefix` joins them before a start and keeps only the difference of the
registry afterwards.

winetricks is a script of this system that changes files itself, and for it
the folder of the layers is empty. For each part it installs, `BTLayeredPrefix`
copies what the layers show into that folder (`BTLayerFiles`, sharing the
contents where the file system can), Wine works there without layers, and what
is then new, different or gone becomes the application's layer again. That
takes the room of one Windows for the time of the part.

Still open: an application that uses the network while it is installed takes
root certificates of this computer with it.
