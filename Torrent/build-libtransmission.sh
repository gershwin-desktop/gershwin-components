#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
#
# Builds the libtransmission that Torrent links, from one pinned release.
# Distributions ship no usable library of it (no package with all headers and
# its bundled parts), so Torrent brings its own. Needs git, cmake, a C++17
# compiler and the development files of curl, libevent, OpenSSL, libpsl and
# libdeflate. Everything lands in ThirdParty/, which git ignores.
#
set -eu

VERSION=4.1.5
COMMIT=004527f8d1e96dd853a041fa56a88f699201ed79
REPOSITORY=https://github.com/transmission/transmission.git

HERE=$(cd "$(dirname "$0")" && pwd)
TOP="$HERE/ThirdParty"
SOURCE="$TOP/transmission-$VERSION"
BUILD="$TOP/build-$VERSION"

if [ ! -d "$SOURCE" ]; then
	git clone --depth 1 --branch "$VERSION" --recurse-submodules --shallow-submodules \
		"$REPOSITORY" "$SOURCE"
fi
FOUND=$(git -C "$SOURCE" rev-parse HEAD)
if [ "$FOUND" != "$COMMIT" ]; then
	echo "$SOURCE is at $FOUND, not the pinned $COMMIT" >&2
	exit 1
fi

# Fixes the release lacks. A patch already in place reverses cleanly.
for PATCH in "$HERE"/patches/*.patch; do
	if ! git -C "$SOURCE" apply --reverse --check "$PATCH" 2>/dev/null; then
		git -C "$SOURCE" apply "$PATCH"
	fi
done

# The parts Transmission carries itself are built in, so that the application
# needs nothing the systems do not all package.
cmake -S "$SOURCE" -B "$BUILD" -DCMAKE_BUILD_TYPE=Release \
	-DENABLE_CLI=OFF -DENABLE_DAEMON=OFF -DENABLE_GTK=OFF -DENABLE_QT=OFF -DENABLE_MAC=OFF \
	-DENABLE_UTILS=OFF -DENABLE_TESTS=OFF -DENABLE_NLS=OFF -DINSTALL_WEB=OFF -DINSTALL_DOC=OFF \
	-DUSE_SYSTEM_EVENT2=ON -DUSE_SYSTEM_PSL=ON -DUSE_SYSTEM_DEFLATE=ON \
	-DUSE_SYSTEM_DHT=OFF -DUSE_SYSTEM_UTP=OFF -DUSE_SYSTEM_NATPMP=OFF \
	-DUSE_SYSTEM_MINIUPNPC=OFF -DUSE_SYSTEM_B64=OFF \
	-DWITH_CRYPTO=openssl -DWITH_SYSTEMD=OFF
cmake --build "$BUILD" --target transmission -j 2

# libtransmission first: the static archives after it resolve what it uses.
ARCHIVES="$BUILD/libtransmission/libtransmission.a"
for ARCHIVE in $(find "$BUILD/third-party" -name '*.a' ! -path '*-build/*' | sort); do
	ARCHIVES="$ARCHIVES $ARCHIVE"
done
cat > "$TOP/transmission.make" <<MAKE
# Written by build-libtransmission.sh.
TRANSMISSION_HEADERS = $SOURCE/libtransmission
TRANSMISSION_LIBS = $ARCHIVES -lpsl -ldeflate -lssl -lcrypto -lcurl -levent_core -levent_extra
MAKE
echo "libtransmission $VERSION is ready; now run gmake."
