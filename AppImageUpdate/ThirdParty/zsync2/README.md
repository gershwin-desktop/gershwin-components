# zsync2

Vendored from https://github.com/AppImageCommunity/zsync2 at commit fc62ae7,
Artistic License 2.0 (see COPYING). Only what `Helper/zsync2-update` needs is
kept; `lib` is zsync2's own copy of zsync and zlib.

Local changes:

- `src/legacy_http.c`: the loop over the CA bundle paths divides the size of
  the array by the size of one entry, so it does not read past its end. The
  answer of an HTTPS proxy is no longer taken for that of the server.
- `src/zsclient.cpp`: the backup of the old file no longer tries `link()`
  first and reads a stale `errno`; it renames to `.zs-old`.
- `lib/libzsync/zsync.c`: `outoffset` is a `long long`, the type the function
  it is passed to takes; current compilers refuse the `off_t` it was.
- lib/librcksum: a plain file is looked through by all processors (new
  parallel.c, `rcksum_set_threads`); the loop that moves the window keeps the
  rolling checksums in registers, and the bit table takes all bits of both
  checksums, so large files no longer let most windows through.
- `setTargetFile` of the client (and a parameter of `zsync_begin` and
  `rcksum_init`) fills a file that is already open instead of making one and
  renaming it, for a folder the helper cannot change.
- src/zsclient.cpp: the status messages are guarded by a mutex, as the helper
  reads them while the update runs.

