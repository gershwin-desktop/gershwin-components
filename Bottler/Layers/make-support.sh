#!/bin/sh
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# make-support.sh FOLDER: writes what Bottler needs beside the loader (FOLDER/loader),
# the libraries with Wine (FOLDER/tree, see collect-libraries.py) and the table of
# system calls (FOLDER/tree/sites). FOLDER is where programs will find it later.
set -e
case $1 in
/*) ;;
*) echo "usage: make-support.sh /FOLDER" >&2; exit 2 ;;
esac
for name in loader tree/sites tree/opt/wine/bin/wine; do
	if [ ! -e "$1/$name" ]; then
		echo "missing: $1/$name" >&2
		exit 1
	fi
done
{
	echo "root $1/tree"
	echo "sites $1/tree/sites"
	for path in /usr/share/libdrm /usr/share/fontconfig /usr/share/drirc.d /usr/share/alsa /usr/share/X11 \
		/lib /lib64 /usr/lib /usr/lib64 /usr/local/lib /etc/ld.so.cache /etc/ld.so.preload \
		/etc/nsswitch.conf /etc/vulkan /usr/share/vulkan /usr/share/glvnd; do
		echo "own $path"
	done
	echo "programs $1/tree/opt/wine"
	echo "starter $1/tree/opt/wine/lib/wine/x86_64-unix/wine-preloader"
} > "$1/layers.conf"
mkdir -p "$1/bin"
for name in wine wineserver; do
	printf '#!/bin/sh\nexec "%s/loader" "%s/tree/opt/wine/bin/%s" "$@"\n' "$1" "$1" "$name" > "$1/bin/$name"
	chmod 755 "$1/bin/$name"
done
