# Layers for Windows programs (experiment)

Undecided whether Bottler will use it; `Bottler` itself does not build it.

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
  file must be the same, and the lower layers unchanged. Run it as an ordinary
  user, with several seeds.
- `Tests/safety.c`: every way around the ordinary calls that could change a
  lower layer, and memory and processes as they are without the loader.
- `Tests/threads.c`: listings, new processes and signals at the same time.
- `Tests/features.c`: a Windows program that tries what needs the bundled
  libraries: sound, media, name lookup, an encrypted connection, printing,
  OpenGL and Direct3D 11.

Whoever starts a Windows program sets its text size from `GSScaleFactor`
first (`-[BTPrefix useScreenScaleWithError:]`), with layers too.

The loader keeps programs from changing a lower layer by mistake. A program that
means to can get around it, so finished layers have to belong to another user
or be on a file system that is mounted read-only.

## Finished layers and time

Each program remembers what the layers below the first one answered, so these
must not change while programs run on them. Only the first layer is asked every
time. A layer cannot carry the mark `.wh..wh..opq` in its top folder.

End the recording of a layer with one more start of Wine: files in use are
replaced at the next restart of Windows, and every layer above would do it again.
