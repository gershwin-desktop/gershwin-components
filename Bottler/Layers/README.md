# Layers for Windows programs (experiment)

Undecided whether Bottler will use it; `Bottler` itself does not build it.

- `Loader/`: a Linux program without a C library (`make`, x86_64 and aarch64).
  It runs Wine with the libraries of one folder tree only, and with folders
  stacked on each other: the first takes every change, the others stay as
  they are. `Loader/layers.c` describes the file that `LAYERED_FOLDERS` names.
  It rewrites the system calls of each program and library as it is loaded, so
  it needs no root rights, no kernel module and no kernel filter.
- `collect-libraries.py`: collects every library Wine links to or opens by name
  from the packages of a Linux system. `left-out.list` says what is missing on
  purpose, and why.
- `Tests/compare-stack.py LOADER NEW-FOLDER [SEED [COUNT]]`: the same random
  file operations in a stack and in an ordinary folder; every result and every
  file must be the same, and the lower layers unchanged. Run it as an ordinary
  user, with several seeds.
- `Tests/features.c`: a Windows program that tries what needs the bundled
  libraries: sound, media, name lookup, an encrypted connection, printing,
  OpenGL and Direct3D 11.

Whoever starts a Windows program sets its text size from `GSScaleFactor`
first (`-[BTPrefix useScreenScaleWithError:]`), with layers too.
