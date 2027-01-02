#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
#
# Builds the libtransmission that Torrent links, from one pinned commit of
# Retransmission (https://retransmission.org/), which has no stable release yet.
# Distributions ship no package of it, so Torrent brings its own. Needs git,
# cmake 3.20, a C++23 compiler and the development files of curl, libarchive,
# libevent, OpenSSL, zlib, libpsl and libdeflate. Everything lands in ThirdParty/,
# which git ignores.
#
set -eu

COMMIT=b8dc74e2dfa4c518077e87629f2551e681ca1d84
REPOSITORY=https://github.com/retransmission/retransmission.git

HERE=$(cd "$(dirname "$0")" && pwd)
TOP="$HERE/ThirdParty"
NAME=retransmission-$(echo "$COMMIT" | cut -c1-8)
SOURCE="$TOP/$NAME"
BUILD="$TOP/build-$NAME"

if [ ! -d "$SOURCE" ]; then
	git init -q "$SOURCE"
	git -C "$SOURCE" fetch -q --depth 1 "$REPOSITORY" "$COMMIT"
	git -C "$SOURCE" checkout -q FETCH_HEAD
	git -C "$SOURCE" submodule update -q --init --recursive --depth 1
fi
FOUND=$(git -C "$SOURCE" rev-parse HEAD)
if [ "$FOUND" != "$COMMIT" ]; then
	echo "$SOURCE is at $FOUND, not the pinned $COMMIT" >&2
	exit 1
fi

# The parts Retransmission carries itself are built in, so that the application
# needs nothing the systems do not all package.
# clang-tidy is their linter; where it is installed it would multiply the time.
# No link-time optimization: its objects are of one compiler only, and the
# application is linked by another.
cmake -S "$SOURCE" -B "$BUILD" -DCMAKE_BUILD_TYPE=Release \
	-DENABLE_CLI=OFF -DENABLE_DAEMON=OFF -DENABLE_GTK=OFF -DENABLE_QT=OFF -DENABLE_MAC=OFF \
	-DENABLE_UTILS=OFF -DENABLE_TESTS=OFF -DENABLE_NLS=OFF -DINSTALL_WEB=OFF -DINSTALL_DOC=OFF \
	-DUSE_SYSTEM_EVENT2=ON -DUSE_SYSTEM_PSL=ON -DUSE_SYSTEM_DEFLATE=ON \
	-DWITH_CRYPTO=openssl -DWITH_SYSTEMD=OFF -DRUN_CLANG_TIDY=OFF -DENABLE_IPO=OFF
cmake --build "$BUILD" --target transmission -j 2

# libtransmission first: the static archives after it resolve what it uses.
ARCHIVES="$BUILD/libtransmission/libtransmission.a"
for ARCHIVE in $(find "$BUILD/third-party" -name '*.a' ! -path '*-build/*' | sort); do
	ARCHIVES="$ARCHIVES $ARCHIVE"
done
cat > "$TOP/transmission.make" <<MAKE
# Written by build-libtransmission.sh.
TRANSMISSION_HEADERS = $SOURCE/libtransmission
TRANSMISSION_LIBS = $ARCHIVES -lpsl -ldeflate -larchive -lz -lssl -lcrypto -lcurl -levent_core -levent_extra
MAKE
echo "libtransmission (Retransmission $COMMIT) is ready; now run gmake."
