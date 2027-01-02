#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Makes a disk that starts the running NextBSD live system from its ISO file.
# WARNING: this ERASES the whole disk.  Ported from make-iso-disk.sh, which is
# installed on the disk too.
#
#   installer-ISO.sh --check          can this system make such a disk?
#   installer-ISO.sh --list-disks     disks that can be erased, as JSON
#   installer-ISO.sh --disk /dev/da1 --fs ufs|zfs|fat32
set -eu

PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH
TAB=$(printf '\t')

# The tests point these elsewhere.
BOOT_DIR=/boot
DEV_DIR=/dev
OS_RELEASE=/etc/os-release
NEXTBSD_VERSION=/bin/nextbsd-version
MEDIA_LABEL=iso9660/GERSHWIN

# The new disk gets this system's loader, if it is one that starts ISO files.
LOADER_DIRS="$BOOT_DIR /Local/boot"
# FIXME: Remove once the isoboot loader is upstreamed: then every system has it.
# Until then it is downloaded if it is in none of these.
LOADER=${LOADER:-https://github.com/probonopd/nextbsd-freebsd-compat/releases/download/isoboot-test/nextbsd-loader-amd64.tar.gz}

# The system started from the disk mounts its partition on /Local.
IMAGES=/Library/Boot/Images
SCRIPT_DIR=/Library/Scripts
SCRIPT_NAMES="make-iso-disk.sh update-iso-disk.sh"
# Not 64: there newfs_msdos -c 1 makes the FAT two entries too short.
ESP_MB=100
# FAT32 needs 65525 clusters, which have at least 4096 bytes on some disks.
ESP_MB_4K=300
FAT32_LIMIT=4294967296
MIN_DISK=2000000000

die() { echo "ERROR: $*" >&2; exit 1; }
report_progress() { echo "PROGRESS:$1:$2:$3"; }

# --- What can be done here ----------------------------------------------

# The live medium's provider (da0, cd0, or nbiso when the loader started the
# ISO file itself); fails when there is none.
source_provider() {
	glabel status -s 2>/dev/null |
	    awk -v l="$MEDIA_LABEL" '$1 == l { print $3; found = 1; exit }
		END { exit !found }'
}

# The label alone would also be there with an ISO stick in an installed
# system, so the root has to be the live system's overlay.  The ramdisk the
# overlay started from is listed at / too.
running_live() {
	mount -p 2>/dev/null |
	    awk '$2 == "/" && $3 == "unionfs" { f = 1 } END { exit !f }' &&
	    source_provider >/dev/null
}

# Whether the folder $1 has a loader that starts ISO files, and finds them
# where they are on the new disk.
has_iso_loader() {
	[ -f "$1/loader.efi" ] && [ -d "$1/defaults" ] &&
	    [ -d "$1/fonts" ] && [ -d "$1/images" ] &&
	    grep -q 'isoboot\.default' "$1/lua/iso.lua" 2>/dev/null &&
	    grep -qF '"^/Library/"' "$1/lua/iso.lua"
}

# Set LOADER_FROM to a folder with such a loader; $1 is for what is downloaded.
get_loader() {
	for LOADER_FROM in $LOADER_DIRS; do
		! has_iso_loader "$LOADER_FROM" || return 0
	done
	# FIXME: Remove once the isoboot loader is upstreamed, see LOADER.
	LOADER_FROM=$1/boot
	if fetch -q -T 30 -o "$1/loader.tgz" "$LOADER" &&
	    tar -C "$1" -xzf "$1/loader.tgz" boot &&
	    has_iso_loader "$LOADER_FROM"; then
		return 0
	fi
	die "cannot get the boot loader that starts ISO files: connect to the Internet and try again. The disk was not changed"
}

route_state() {
	if [ ! -x "$NEXTBSD_VERSION" ] && [ ! -f "$NEXTBSD_VERSION" ]; then
		echo unsupported
	elif [ "$(uname -m)" != amd64 ]; then
		echo unsupported
	elif ! running_live; then
		echo not-live
	elif [ "$(sysctl -n machdep.bootmethod 2>/dev/null)" != UEFI ]; then
		echo bios
	else
		echo available
	fi
}

file_systems() {
	if command -v zpool >/dev/null 2>&1; then
		echo "ufs zfs fat32"
	else
		echo "ufs fat32"
	fi
}

# --- The image on the live medium ---------------------------------------

# The exact length of the image on the medium $1, in bytes.  A stick is
# bigger than the image written to it: the image's partition table says
# where its backup is, and that is its last sector.
source_bytes() {
	case $1 in
	nbiso*)
		diskinfo "$DEV_DIR/$1" | awk '{ print $3 }'
		return
		;;
	esac
	head=$(mktemp /tmp/iso-head.XXXXXX)
	dd if="$DEV_DIR/$1" of="$head" bs=65536 count=1 2>/dev/null ||
	    { rm -f "$head"; die "cannot read $DEV_DIR/$1"; }
	sig=$(dd if="$head" bs=1 skip=512 count=8 2>/dev/null)
	last=$(dd if="$head" bs=1 skip=544 count=8 2>/dev/null |
	    od -An -tu8 | tr -d ' ')
	blocks=$(dd if="$head" bs=1 skip=32848 count=4 2>/dev/null |
	    od -An -tu4 | tr -d ' ')
	rm -f "$head"
	[ "$sig" = "EFI PART" ] ||
	    die "no partition table on $1: the length of its image is unknown"
	size=$(((last + 1) * 512))
	[ "$size" -ge $((blocks * 2048)) ] ||
	    die "the partition table on $1 is shorter than its image"
	echo "$size"
}

# The medium does not say whether it is a dev or a release candidate image.
image_name() {
	v=$(sed -n 's/^VERSION="\{0,1\}\([0-9]*\)"\{0,1\}$/\1/p' \
	    "$OS_RELEASE" 2>/dev/null)
	[ -n "$v" ] || die "no version in $OS_RELEASE"
	echo "gershwin-on-nextbsd-$v-x86_64.iso"
}

# check_file_system FS IMAGE_BYTES "FILE_SYSTEMS"
check_file_system() {
	case " $3 " in
	*" $1 "*) ;;
	*) die "cannot make $1 here, only: $3" ;;
	esac
	[ "$1" != fat32 ] || [ "$2" -lt "$FAT32_LIMIT" ] ||
	    die "the image is 4 GB or larger, which FAT32 cannot hold"
}

# --- Disks ---------------------------------------------------------------

# It and everything on it, as names in /dev.
providers() {
	sysctl -n kern.geom.conftxt | awk -v disk="$1" '
	    $1 == 0 { on = ($2 == "DISK" && $3 == disk) }
	    on { print $3 }'
}

# "/dev/name<TAB>mount point" of what is mounted from the disk $1.
mounted() {
	for p in $(providers "$1"); do
		mount | sed -n "s,^/dev/$p on \(.*\) ([^(]*)\$,/dev/$p$TAB\1,p"
	done
}

# Why the disk $1 must not be erased; nothing if it may be.
disk_refusal() {
	# The disk with the ISO file that the loader started.
	if [ "$(sysctl -n kern.geom.nbiso.disk 2>/dev/null)" = "$1" ]; then
		echo "the running system's image is on $1"
		return
	fi
	src=$(source_provider) || src=
	for p in $(providers "$1"); do
		case $p in
		"$src"|"$MEDIA_LABEL"|nbiso*)
			echo "the running system's image is on $1"
			return
			;;
		esac
		if swapinfo 2>/dev/null | grep -q "^/dev/$p "; then
			echo "$p is swap space"
			return
		fi
		if zpool status -LP 2>/dev/null | awk '{ print $1 }' |
		    grep -qxF "/dev/$p"; then
			echo "$p is part of a ZFS pool in use"
			return
		fi
	done
	# The desktop mounts what is plugged in under /Volumes; anything else
	# mounted is in use by the system.
	mounted "$1" | while IFS=$TAB read -r dev at; do
		case $at in
		/Volumes/*|/media/*|/mnt|/mnt/*) ;;
		*) echo "$dev is in use, as $at"; break ;;
		esac
	done
}

whole_disks() {
	sysctl -n kern.disks | tr ' ' '\n' |
	    grep -vE '^cd[0-9]|boot|rpmb' | sort
}

# The size of the disk $1, from the kernel: the window lists the disks as the
# user, who must not open them.
disk_bytes() {
	sysctl -n kern.geom.conftxt | awk -v disk="$1" '
	    $1 == 0 && $2 == "DISK" && $3 == disk { print $4; exit }'
}

json_escape() {
	printf '%s' "$1" | tr -d '\000-\037' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

list_disks() {
	printf '['
	sep=
	for d in $(whole_disks); do
		[ -z "$(disk_refusal "$d")" ] || continue
		size=$(disk_bytes "$d")
		# Nothing smaller holds an ISO file of this system.
		[ -n "$size" ] && [ "$size" -ge "$MIN_DISK" ] || continue
		desc=$(geom disk list "$d" 2>/dev/null |
		    sed -n 's/^ *descr: *//p' | head -1)
		printf '%s{"devicePath":"/dev/%s","name":"%s","description":"%s","sizeBytes":%s,"formattedSize":""}' \
		    "$sep" "$d" "$d" "$(json_escape "$desc")" "$size"
		sep=,
	done
	printf ']\n'
}

# --- Making the disk -----------------------------------------------------

geometry() {
	SECTOR=$(diskinfo "/dev/$1" | awk '{ print $2 }')
	HAVE=$(diskinfo "/dev/$1" | awk '{ print $3 }')
}

# Unmount everything from the disk; the desktop mounts what appears.
release() {
	[ -z "$POOL" ] || zpool export "$POOL" || die "cannot export $POOL"
	POOL=
	mounted "$DISK" | while IFS=$TAB read -r dev at; do
		n=0
		until umount "$at" 2>/dev/null; do
			n=$((n + 1))
			[ "$n" -lt 10 ] || die "cannot unmount $at: it is in use"
			sleep 1
		done
	done
}

# Mount the partition $1 of type $2 on $3 and set MNT.  The desktop may be
# faster, and then it is where that put it.
attach() {
	n=0
	while :; do
		MNT=$(mounted "$DISK" | sed -n "s,^/dev/$1$TAB,,p" | head -1)
		[ -z "$MNT" ] || return 0
		if mount -t "$2" "/dev/$1" "$3" 2>/dev/null; then
			MNT=$3
			return 0
		fi
		n=$((n + 1))
		[ "$n" -lt 10 ] || die "cannot mount /dev/$1"
		sleep 1
	done
}

partition() {
	gpart destroy -F "$DISK" >/dev/null 2>&1 || true
	gpart create -s gpt "$DISK"
	gpart add -t efi -a 1m -s "${ESP_MB}m" "$DISK"
	case $FS in
	fat32)
		# FAT32 counts its sectors in 32 bits.
		rest=
		[ "$HAVE" -lt 2199023255552 ] || rest="-s 2000g"
		gpart add -t ms-basic-data -a 1m $rest "$DISK"
		;;
	*) gpart add -t "freebsd-$FS" -a 1m "$DISK" ;;
	esac
	ESP=${DISK}p1 DATA=${DISK}p2
}

format_data() {
	case $FS in
	ufs) newfs -j -L ISOS "/dev/$DATA" >/dev/null ;;
	fat32) newfs_msdos -F 32 -L ISOS "/dev/$DATA" >/dev/null ;;
	zfs)
		# Pools need different names to be used at the same time.
		name=isos-$(od -An -N2 -tx1 /dev/urandom | tr -d ' \n')
		# The loader needs the images uncompressed, in few pieces.
		zpool create -f -o ashift=12 -O compression=off \
		    -O recordsize=1M -O atime=off -m "/Volumes/$name" \
		    -O canmount=noauto -R "$TMP/data" "$name" "/dev/$DATA"
		POOL=$name
		;;
	esac
}

check_data() {
	case $FS in
	ufs) fsck_ffs -n "/dev/$DATA" >/dev/null ;;
	fat32) fsck_msdosfs -n "/dev/$DATA" >/dev/null ;;
	zfs)
		zpool scrub -w "$POOL" &&
		    zpool status -x "$POOL" | grep -q 'is healthy'
		;;
	esac
}

# Copy the SIZE bytes of the image on the medium to the file $1.
copy_image() {
	dd if="$DEV_DIR/$SRC" bs=1048576 2>/dev/null | head -c "$SIZE" > "$1" &
	copier=$!
	while kill -0 "$copier" 2>/dev/null; do
		sleep 1
		done_bytes=$(wc -c < "$1" | tr -d ' ')
		pct=$((done_bytes * 100 / SIZE))
		report_progress Copying $((25 + pct * 50 / 100)) \
		    "Copying the ISO file... $pct%"
	done
	wait "$copier" || die "copying the ISO file failed"
	[ "$(wc -c < "$1" | tr -d ' ')" = "$SIZE" ] ||
	    die "the ISO file on the disk is incomplete"
}

install_loader() {
	mkdir -p "$1/boot"
	# FAT has no links and no owners.
	cp "$LOADER_FROM/loader.efi" "$1/boot/"
	cp -RL "$LOADER_FROM/lua" "$LOADER_FROM/defaults" \
	    "$LOADER_FROM/fonts" "$LOADER_FROM/images" "$1/boot/"
	# There is no system on the disk, only images, so the loader starts
	# one of them.  It keeps the choice in this file, whose size it cannot
	# change.
	dd if=/dev/zero bs=512 count=1 2>/dev/null | tr '\0' '\n' \
	    > "$1/boot/isoboot.default"
	cat > "$1/boot/loader.conf" <<'CONF'
autoboot_delay="0"
beastie_disable="YES"
boot_splash="YES"
splash=""
CONF
	# The file manager hides the names listed in the root's .hidden.
	echo boot > "$1/.hidden"
	# The safety net: to redo the disk or update its loader by hand.
	mkdir -p "$1$SCRIPT_DIR"
	for s in $SCRIPT_NAMES; do
		cp "$SCRIPTS_FROM/$s" "$1$SCRIPT_DIR/$s"
		chmod 755 "$1$SCRIPT_DIR/$s"
	done
}

finish() {
	rc=$?
	trap - EXIT
	umount "$TMP/esp" 2>/dev/null || true
	[ -z "$POOL" ] || zpool export "$POOL" || true
	umount "$TMP/data" 2>/dev/null || true
	rm -rf "$TMP/loader"
	rmdir "$TMP/data/Volumes/"* "$TMP/data/Volumes" "$TMP/esp" \
	    "$TMP/data" "$TMP" 2>/dev/null || true
	exit $rc
}

make_disk() {
	[ "$(id -u)" = 0 ] || die "this must be run as root"
	[ "$(route_state)" = available ] ||
	    die "this system cannot make a disk that starts from an ISO file"
	SCRIPTS_FROM=$(cd "$(dirname "$0")" && pwd)
	for s in $SCRIPT_NAMES; do
		[ -f "$SCRIPTS_FROM/$s" ] || die "$SCRIPTS_FROM/$s is missing"
	done
	DISK=${DISK#/dev/}
	whole_disks | grep -qxF -- "$DISK" || die "$DISK is not a whole disk"
	why=$(disk_refusal "$DISK")
	[ -z "$why" ] || die "$why"

	report_progress Preparing 2 "Looking at the running system's image..."
	SRC=$(source_provider)
	SIZE=$(source_bytes "$SRC")
	NAME=$(image_name)
	check_file_system "$FS" "$SIZE" "$(file_systems)"
	geometry "$DISK"
	[ "$SECTOR" = 512 ] || ESP_MB=$ESP_MB_4K
	# File systems have their own tables, and UFS keeps 8% free.
	[ "$HAVE" -gt $((SIZE / 100 * 115 + (ESP_MB + 64) * 1048576)) ] ||
	    die "$DISK is too small for the ISO file"

	# Everything that is removed again is below $TMP.
	TMP=$(mktemp -d /tmp/iso-disk.XXXXXX)
	mkdir "$TMP/esp" "$TMP/data" "$TMP/loader"
	trap finish EXIT
	trap 'exit 1' INT TERM HUP

	report_progress Preparing 3 "Getting the boot loader..."
	get_loader "$TMP/loader"

	report_progress Partitioning 5 "Partitioning the disk..."
	release
	partition
	# What was there before may be found, and mounted, in the new partitions.
	sleep 2
	release
	for p in "$ESP" "$DATA"; do
		dd if=/dev/zero of="/dev/$p" bs=1048576 count=1 2>/dev/null
		# ZFS also has labels at the end.
		(geometry "$p"
		dd if=/dev/zero of="/dev/$p" bs=65536 count=32 \
		    seek=$((HAVE / 65536 - 32)) 2>/dev/null)
	done

	report_progress Formatting 10 "Formatting the disk..."
	newfs_msdos -F 32 -c 1 -L EFISYS "/dev/$ESP" >/dev/null
	format_data

	report_progress Bootloader 20 "Installing the boot loader..."
	case $FS in
	zfs) MNT=$TMP/data/Volumes/$POOL ;;
	fat32) attach "$DATA" msdosfs "$TMP/data" ;;
	ufs) attach "$DATA" ufs "$TMP/data" ;;
	esac
	TO=$MNT
	install_loader "$TO"
	attach "$ESP" msdosfs "$TMP/esp"
	mkdir -p "$MNT/EFI/BOOT"
	cp "$TO/boot/loader.efi" "$MNT/EFI/BOOT/BOOTX64.EFI"
	cmp "$TO/boot/loader.efi" "$MNT/EFI/BOOT/BOOTX64.EFI"

	report_progress Copying 25 "Copying the ISO file..."
	mkdir -p "$TO$IMAGES"
	copy_image "$TO$IMAGES/$NAME"

	report_progress Finalizing 78 "Writing to the disk; don't unplug it yet..."
	sync
	# A pool is checked while it is in use, the others while they aren't.
	if [ "$FS" != zfs ]; then
		release
		# Mounted anew, so that it is read from the disk.
		attach "$DATA" "$([ "$FS" = ufs ] && echo ufs || echo msdosfs)" \
		    "$TMP/data"
		TO=$MNT
	fi
	report_progress Verifying 82 "Verifying the ISO file..."
	dd if="$DEV_DIR/$SRC" bs=1048576 2>/dev/null | head -c "$SIZE" |
	    cmp - "$TO$IMAGES/$NAME" ||
	    die "the ISO file on the disk differs from the one of this system"
	[ "$FS" = zfs ] || release
	report_progress Verifying 95 "Checking the file system..."
	check_data || die "$DATA has errors"
	release
	report_progress Complete 100 "Installation complete."
}

# The tests source the functions only.
[ -z "${IA_ISO_LIB:-}" ] || return 0

MODE= DISK= FS= POOL=
while [ $# -gt 0 ]; do
	case $1 in
	--check) MODE=check; shift ;;
	--list-disks) MODE=list; shift ;;
	--disk) DISK=$2; shift 2 ;;
	--fs) FS=$2; shift 2 ;;
	--debug) shift ;;
	*) die "unknown argument $1" ;;
	esac
done
case $MODE in
check)
	echo "ISO_ROUTE:$(route_state)"
	echo "FILE_SYSTEMS:$(file_systems)"
	;;
list) list_disks ;;
*)
	[ -n "$DISK" ] && [ -n "$FS" ] || die "--disk and --fs are required"
	make_disk
	;;
esac
