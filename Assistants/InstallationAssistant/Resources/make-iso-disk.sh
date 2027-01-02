#!/bin/sh
# make-iso-disk.sh -- a disk that starts disc images from their files: a USB
# stick, an SSD, any whole disk that isn't in use.
# Runs on NextBSD and on Linux, as root:
#
#   make-iso-disk.sh                     list the disks
#   make-iso-disk.sh [-y] [-f file-system] disk [image]
#                                        ERASE the disk and set it up
#
# image is an .iso or .img file that is there already, or a URL.  Without it
# the newest gershwin-on-nextbsd dev image is downloaded.  -y doesn't ask
# anything.
#
# The disk gets an EFI partition with the boot loader that has isoboot
# (patches/README.md, 0031), and a partition with the loader's own files in
# boot/ and the image in Library/Boot/Images.  A gershwin-on-nextbsd image that
# is started from it mounts that partition on /Local, and keeps its users and
# their files there, if it is UFS or ZFS.  The script asks for its file system,
# unless it is given with -f:
#
#   ufs     made on NextBSD, where it is the default
#   zfs     made on NextBSD.  A pool of its own; see ZFS-ISO-BOOT.md
#   fat32   made on both, the default on Linux.  Files smaller than 4 GB
#   exfat   made on Linux, with exfatprogs
#
# More images can be copied into that folder later; the loader then asks which
# to start and remembers it.  It can't write to ZFS and exFAT, so there it asks
# each time, unless the choice is written to /boot/isoboot.default.  A key
# pressed in its countdown shows the images again.
#
# LOADER in the environment replaces the loader's archive (file or URL), and
# SCRIPTS the folder these two scripts come from (the same).
set -eu

LOADER=${LOADER:-https://github.com/probonopd/nextbsd-freebsd-compat/releases/download/isoboot-test/nextbsd-loader-amd64.tar.gz}
SCRIPTS=${SCRIPTS:-https://github.com/probonopd/nextbsd-freebsd-compat/releases/download/isoboot-test}
RELEASE=https://api.github.com/repos/gershwin-desktop/gershwin-desktop/releases/tags/nextbsd-dev
IMAGES=/Library/Boot/Images
# Not 64: there newfs_msdos -c 1 makes the FAT two entries too short.
ESP_MB=100
# FAT32 needs 65525 clusters, which have at least 4096 bytes on some disks.
ESP_MB_4K=300
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH
TAB=$(printf '\t')

die() { echo "make-iso-disk: $*" >&2; exit 1; }
say() { echo "==> $*"; }

# --- What differs between the systems ------------------------------------
# disks              the whole disks that can be written to
# describe DISK      a line about it
# contents DISK      its partitions, for a person
# providers DISK     it and everything on it, as names in /dev
# mounted DISK       "/dev/name<TAB>mount point" of what is mounted from it
# in_use DISK        die if the system needs it (other than mounted())
# geometry DISK      set SECTOR and HAVE, in bytes
# FILE_SYSTEMS       what can be made here, the default first
# partition DISK     make the two partitions, and set ESP and DATA
# format_esp, format_data
# check_data         whether the second one is sound
# download URL FILE, size_of_url URL

case $(uname -s) in
NextBSD|FreeBSD)
	NEEDS="gpart newfs newfs_msdos fetch diskinfo"
	HINT=
	ESP_TYPE=msdosfs
	FILE_SYSTEMS="ufs zfs fat32"
	command -v zpool >/dev/null || FILE_SYSTEMS="ufs fat32"

	disks() {
		sysctl -n kern.disks | tr ' ' '\n' |
		    grep -vE '^cd[0-9]|boot|rpmb' | sort
	}
	describe() {
		geom disk list "$1" | awk -v d="$1" '
		    $1 == "Mediasize:" { size = $3 }
		    $1 == "descr:" { sub(/^ *descr: */, ""); descr = $0 }
		    END { gsub(/[()]/, "", size)
			printf "  %s  %s  %s\n", d, size, descr }'
	}
	contents() {
		gpart show -p "$1" 2>/dev/null || echo "  (no partitions)"
	}
	providers() {
		sysctl -n kern.geom.conftxt | awk -v disk="$1" '
		    $1 == 0 { on = ($2 == "DISK" && $3 == disk) }
		    on { print $3 }'
	}
	mounted() {
		for p in $(providers "$1"); do
			mount | sed -n "s,^/dev/$p on \(.*\) ([^(]*)\$,/dev/$p$TAB\1,p"
		done
	}
	in_use() {
		! providers "$1" | grep -qx nbiso ||
		    die "the running system's image is on $1"
		for p in $(providers "$1"); do
			! swapinfo 2>/dev/null | grep -q "^/dev/$p " ||
			    die "$p is swap space"
		done
	}
	geometry() {
		SECTOR=$(diskinfo "/dev/$1" | awk '{ print $2 }')
		HAVE=$(diskinfo "/dev/$1" | awk '{ print $3 }')
	}
	partition() {
		gpart destroy -F "$1" >/dev/null 2>&1 || true
		gpart create -s gpt "$1"
		gpart add -t efi -a 1m -s "${ESP_MB}m" "$1"
		case $FS in
		fat32)
			# FAT32 counts its sectors in 32 bits.
			rest=
			[ "$HAVE" -lt 2199023255552 ] || rest="-s 2000g"
			gpart add -t ms-basic-data -a 1m $rest "$1"
			;;
		*) gpart add -t "freebsd-$FS" -a 1m "$1" ;;
		esac
		ESP=${1}p1 DATA=${1}p2
	}
	format_esp() {
		newfs_msdos -F 32 -c 1 -L EFISYS "/dev/$ESP" >/dev/null
	}
	format_data() {
		case $FS in
		ufs) newfs -j -L ISOS "/dev/$DATA" >/dev/null ;;
		fat32) newfs_msdos -F 32 -L ISOS "/dev/$DATA" >/dev/null ;;
		zfs)
			# Pools need different names to be used at the same time.
			n=isos-$(od -An -N2 -tx1 /dev/urandom | tr -d ' \n')
			# The loader needs the images uncompressed, in few pieces.
			zpool create -f -o ashift=12 -O compression=off \
			    -O recordsize=1M -O atime=off -m "/Volumes/$n" \
			    -O canmount=noauto -R "$TMP/data" "$n" "/dev/$DATA"
			POOL=$n
			# That has mounted it, but an import never will: a
			# system that is started from it mounts it on /Local.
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
	download() { fetch -o "$2" "$1"; }
	size_of_url() { fetch -s "$1"; }
	;;

Linux)
	NEEDS="lsblk sfdisk mkfs.vfat fsck.vfat"
	HINT=" (on Devuan and Debian: apt-get install fdisk dosfstools)"
	ESP_TYPE=vfat
	FILE_SYSTEMS="fat32 exfat"
	command -v mkfs.exfat >/dev/null && command -v fsck.exfat >/dev/null ||
	    FILE_SYSTEMS=fat32

	disks() {
		lsblk -dnro NAME,TYPE,RO |
		    awk '$2 == "disk" && $3 == 0 { print $1 }' |
		    grep -vE '^(zram|ram|loop|fd|nbd)[0-9]|boot|rpmb' | sort
	}
	describe() { echo "  $(lsblk -dno NAME,SIZE,MODEL "/dev/$1")"; }
	contents() { lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL,MOUNTPOINT "/dev/$1"; }
	providers() { lsblk -nro KNAME "/dev/$1"; }
	mounted() {
		lsblk -nro KNAME,MAJ:MIN "/dev/$1" | while read -r p dev; do
			# By number, or by name (btrfs has numbers of its own).
			awk -v dev="$dev" -v name="/dev/$p" '{
			    for (i = 7; $i != "-"; i++) ;
			    if ($3 == dev || $(i + 2) == name)
				print name "\t" $5 }' /proc/self/mountinfo |
			while IFS=$TAB read -r name at; do
				# Spaces and the like are \040 there.
				printf '%s\t%b\n' "$name" \
				    "$(printf '%s\n' "$at" | sed 's/\\/\\0/g')"
			done
		done
	}
	in_use() {
		lsblk -nro KNAME,TYPE "/dev/$1" | while read -r p type; do
			case $type in
			disk|part) ;;
			*) die "$1 is in use, for $p ($type)" ;;
			esac
			! grep -q "^/dev/$p[[:space:]]" /proc/swaps ||
			    die "$p is swap space"
		done
	}
	geometry() {
		SECTOR=$(lsblk -dnro LOG-SEC "/dev/$1" | tr -d ' ')
		HAVE=$(lsblk -bdnro SIZE "/dev/$1" | tr -d ' ')
	}
	partition() {
		# FAT32 counts its sectors in 32 bits.
		rest=
		[ "$FS" != fat32 ] || [ "$HAVE" -lt 2199023255552 ] ||
		    rest=2000GiB
		printf '%s\n' "label: gpt" ",${ESP_MB}MiB,U" \
		    ",$rest,EBD0A0A2-B9E5-4433-87C0-68B6B72699C7" |
		    sfdisk -q --wipe always --wipe-partitions always "/dev/$1"
		case $1 in
		*[0-9]) ESP=${1}p1 DATA=${1}p2 ;;
		*) ESP=${1}1 DATA=${1}2 ;;
		esac
		n=0
		until [ -b "/dev/$ESP" ] && [ -b "/dev/$DATA" ]; do
			n=$((n + 1))
			[ "$n" -lt 20 ] || die "/dev/$DATA didn't appear"
			sleep 1
		done
	}
	format_esp() {
		mkfs.vfat -F 32 -s 1 -n EFISYS "/dev/$ESP" >/dev/null
	}
	format_data() {
		case $FS in
		fat32) mkfs.vfat -F 32 -n ISOS "/dev/$DATA" >/dev/null ;;
		exfat) mkfs.exfat -L ISOS "/dev/$DATA" >/dev/null ;;
		esac
	}
	check_data() {
		case $FS in
		fat32) fsck.vfat -n "/dev/$DATA" >/dev/null ;;
		exfat) fsck.exfat -n "/dev/$DATA" >/dev/null ;;
		esac
	}
	if command -v curl >/dev/null; then
		download() { curl -fL -# -o "$2" "$1"; }
		size_of_url() {
			curl -fsSLI "$1" | tr -d '\r' | awk '
			    tolower($1) == "content-length:" { n = $2 }
			    END { print n }'
		}
	else
		NEEDS="$NEEDS wget"
		HINT=" (on Devuan and Debian: apt-get install fdisk dosfstools wget)"
		download() { wget -O "$2" "$1"; }
		size_of_url() {
			wget --spider -S "$1" 2>&1 | tr -d '\r' | awk '
			    tolower($1) == "content-length:" { n = $2 }
			    END { print n }'
		}
	fi
	;;

*)	die "this needs NextBSD or Linux" ;;
esac

# --- The same everywhere -------------------------------------------------
# A file or URL $1 to the file $2.
get() {
	case "$1" in
	http://*|https://*) download "$1" "$2" ;;
	*) cp "$1" "$2" ;;
	esac
}

# Unmount everything from the disk; the desktop mounts what appears.
release() {
	[ -z "$POOL" ] || zpool export "$POOL" || die "can't export $POOL"
	POOL=
	mounted "$DISK" | while IFS=$TAB read -r dev at; do
		n=0
		until umount "$at" 2>/dev/null; do
			n=$((n + 1))
			[ "$n" -lt 10 ] || die "can't unmount $at: it is in use"
			sleep 1
		done
	done
}

# Mount the partition $1 of type $2 on the directory $3 and set MNT.  The
# desktop may be faster, and then it is where that put it.
attach() {
	if [ "$2" = zfs ]; then
		# Making the pool has mounted it.
		MNT=$TMP/data/Volumes/$POOL
		return 0
	fi
	n=0
	while :; do
		MNT=$(mounted "$DISK" | sed -n "s,^/dev/$1$TAB,,p" | head -1)
		[ -z "$MNT" ] || return 0
		if mount -t "$2" "/dev/$1" "$3" 2>/dev/null; then
			MNT=$3
			return 0
		fi
		n=$((n + 1))
		[ "$n" -lt 10 ] || die "can't mount /dev/$1"
		sleep 1
	done
}

# What a person should know about a file system.
about() {
	case $1 in
	ufs) echo "UFS    keeps the files of a system started from it; tested most" ;;
	zfs) echo "ZFS    keeps them too; the loader can't save which image was chosen" ;;
	fat32) echo "FAT32  every system can write to it; files smaller than 4 GB" ;;
	exfat) echo "exFAT  the loader can't save which image was chosen" ;;
	esac
}

# Set FS to one of FILE_SYSTEMS.
ask_file_system() {
	FS=${FILE_SYSTEMS%% *}
	[ -z "$YES" ] && [ "$FS" != "$FILE_SYSTEMS" ] || return 0
	echo "File system for the images:"
	n=0
	for f in $FILE_SYSTEMS; do
		n=$((n + 1))
		echo "  $n  $(about "$f")"
	done
	while :; do
		printf 'Which one? [1] '
		read -r answer || die "nothing was changed"
		n=0
		for f in $FILE_SYSTEMS; do
			n=$((n + 1))
			case $(echo "${answer:-1}" | tr '[:upper:]' '[:lower:]') in
			"$n"|"$f") FS=$f; return 0 ;;
			esac
		done
	done
}

usage() {
	echo "usage: ${0##*/} [-y] [-f file-system] disk [image]" >&2
	echo "  file-system: one of $FILE_SYSTEMS; otherwise it asks" >&2
	echo "  image: an .iso or .img file, or a URL; otherwise the newest" >&2
	echo "  gershwin-on-nextbsd dev image is downloaded" >&2
	echo "Disks:" >&2
	for d in $(disks); do
		describe "$d" >&2
	done
	exit 1
}

for c in $NEEDS; do
	command -v "$c" >/dev/null || die "$c is missing$HINT"
done
YES= FS= POOL= TO=
while getopts yf: o; do
	case $o in
	y) YES=1 ;;
	f) FS=$OPTARG ;;
	*) usage ;;
	esac
done
shift $((OPTIND - 1))
[ $# -ge 1 ] && [ $# -le 2 ] || usage
DISK=${1#/dev/}
IMAGE=${2:-}

# --- Before anything is changed ------------------------------------------
[ "$(id -u)" = 0 ] || die "run this as root"
disks | grep -qxF -- "$DISK" ||
    die "$DISK is not a whole disk; run this without arguments to list them"

# Never a disk in use: the running system's disc image, a partition mounted
# for the system, swap, or part of a ZFS pool.
(in_use "$DISK") || exit 1
mounted "$DISK" | while IFS=$TAB read -r dev at; do
	case $at in
	/Volumes/*|/media/*|/run/media/*|/mnt|/mnt/*) ;;
	*) die "$dev is in use, as $at" ;;
	esac
done || exit 1
for p in $(providers "$DISK"); do
	! zpool status -LP 2>/dev/null | awk '{ print $1 }' |
	    grep -qxF "/dev/$p" || die "$p is part of a ZFS pool in use"
done

if [ -z "$FS" ]; then
	ask_file_system
fi
case " $FILE_SYSTEMS " in
*" $FS "*) ;;
*) die "can't make $FS here, only: $FILE_SYSTEMS" ;;
esac
case $FS in
fat32) DATA_TYPE=$ESP_TYPE DATA_NAME=FAT32 ;;
exfat) DATA_TYPE=exfat DATA_NAME=exFAT ;;
ufs) DATA_TYPE=ufs DATA_NAME=UFS ;;
zfs) DATA_TYPE=zfs DATA_NAME=ZFS ;;
esac

# Everything that is removed again is named from /tmp/iso-disk. on, so that
# it can't be anything else.
TMP=$(mktemp -d /tmp/iso-disk.XXXXXX)
ID=${TMP#/tmp/iso-disk.}
mkdir "$TMP/files" "$TMP/esp" "$TMP/data"
finish() {
	rc=$?
	trap - EXIT
	umount "/tmp/iso-disk.$ID/esp" 2>/dev/null || true
	if [ -n "$POOL" ]; then
		zpool export "$POOL" || true
	fi
	umount "/tmp/iso-disk.$ID/data" 2>/dev/null || true
	rmdir "/tmp/iso-disk.$ID/data/Volumes/"* \
	    "/tmp/iso-disk.$ID/data/Volumes" 2>/dev/null || true
	rm -rf "/tmp/iso-disk.$ID/files" "/tmp/iso-disk.$ID/scripts"
	rm -f "/tmp/iso-disk.$ID/loader.tgz" "/tmp/iso-disk.$ID/release"
	# These fail, and nothing is lost, if one is still mounted.
	rmdir "/tmp/iso-disk.$ID/esp" "/tmp/iso-disk.$ID/data" \
	    "/tmp/iso-disk.$ID" 2>/dev/null || true
	exit $rc
}
trap finish EXIT
trap 'exit 1' INT TERM HUP

# These scripts themselves, in their newest version, go to Library/Scripts on
# the disk, and to /System/Library/Scripts on the system this runs on if that
# has a /System/Library.
SCRIPT_NAMES="make-iso-disk.sh update-iso-disk.sh"

# Get them into $TMP/scripts.  The loader is what matters: without them it
# goes on.
get_scripts() {
	mkdir "$TMP/scripts"
	for s in $SCRIPT_NAMES; do
		get "$SCRIPTS/$s" "$TMP/scripts/$s" &&
		    head -1 "$TMP/scripts/$s" | grep -qx '#!/bin/sh' &&
		    sh -n "$TMP/scripts/$s" || {
			say "can't get $s from $SCRIPTS: going on without it"
			rm -f "$TMP/scripts/$s"
		}
	done
}

# put_scripts FOLDER [NAME]: replace them there.  By renaming: one may be
# running.
put_scripts() {
	ls "$TMP/scripts/"*.sh >/dev/null 2>&1 || return 0
	say "putting these scripts into ${1#"$TO"} on ${2:-this system}"
	for s in $SCRIPT_NAMES; do
		[ -f "$TMP/scripts/$s" ] || continue
		mkdir -p "$1" 2>/dev/null &&
		    cp "$TMP/scripts/$s" "$1/$s.new" 2>/dev/null &&
		    { chmod 755 "$1/$s.new" 2>/dev/null || true; } &&
		    cmp "$TMP/scripts/$s" "$1/$s.new" &&
		    mv -f "$1/$s.new" "$1/$s" || {
			rm -f "$1/$s.new" 2>/dev/null || true
			say "can't write $1/$s"
		}
	done
}

if [ -z "$IMAGE" ]; then
	say "looking for the newest gershwin-on-nextbsd dev image"
	download "$RELEASE" "$TMP/release" 2>/dev/null ||
	    die "can't reach $RELEASE"
	IMAGE=$(tr ',' '\n' < "$TMP/release" |
	    sed -n 's/.*"browser_download_url": *"\([^"]*-x86_64\.iso\)".*/\1/p' |
	    sort | tail -1)
	[ -n "$IMAGE" ] || die "no x86_64 image in the nextbsd-dev release"
fi
case $IMAGE in
http://*|https://*)
	NAME=${IMAGE%%\?*}
	SIZE=$(size_of_url "$IMAGE" | tr -d ' ')
	;;
*)
	NAME=$IMAGE
	[ -f "$IMAGE" ] || die "there is no file $IMAGE"
	REAL=$(realpath "$IMAGE")
	mounted "$DISK" | while IFS=$TAB read -r dev at; do
		case $REAL in
		"$at"/*) die "$IMAGE is on $DISK, which would be erased" ;;
		esac
	done || exit 1
	SIZE=$(wc -c < "$IMAGE" | tr -d ' ')
	;;
esac
NAME=${NAME##*/}
case $NAME in
*.[iI][sS][oO]|*.[iI][mM][gG]) ;;
*) die "$IMAGE is not an .iso or .img file" ;;
esac
case $SIZE in ''|*[!0-9]*) die "can't get the size of $IMAGE" ;; esac
[ "$DATA_NAME" != FAT32 ] || [ "$SIZE" -lt 4294967296 ] ||
    die "$NAME is 4 GB or larger, which FAT32 can't hold; use another file system"
geometry "$DISK"
[ "$SECTOR" = 512 ] || ESP_MB=$ESP_MB_4K
# File systems have their own tables, and UFS keeps 8% free.
[ "$HAVE" -gt $((SIZE / 100 * 115 + (ESP_MB + 64) * 1048576)) ] ||
    die "$DISK is too small for $IMAGE"

say "getting the loader"
get "$LOADER" "$TMP/loader.tgz"
get_scripts
tar -C "$TMP/files" -xzf "$TMP/loader.tgz"
# An older one stops at its prompt on a disk without a system.
grep -q 'isoboot\.default' "$TMP/files/boot/lua/iso.lua" 2>/dev/null ||
    die "$LOADER is not a loader that starts images by itself"

echo
describe "$DISK"
echo "  image: $IMAGE"
contents "$DISK"
echo
if [ -z "$YES" ]; then
	printf 'EVERYTHING on %s will be erased. Type "erase %s" to go on: ' \
	    "$DISK" "$DISK"
	read -r answer
	[ "$answer" = "erase $DISK" ] || die "nothing was changed"
fi

# --- From here the disk is erased ----------------------------------------
say "partitioning $DISK"
release
partition "$DISK"
say "clearing what was in the new partitions"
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
say "formatting $ESP (EFI)"
format_esp
say "formatting $DATA ($DATA_NAME); a large or slow disk takes a while"
format_data

say "installing the loader"
attach "$DATA" "$DATA_TYPE" "$TMP/data"
TO=$MNT
# FAT has no links and no owners.
cp -RL "$TMP/files/boot" "$TO/"
# There is no system on the disk, only images, so the loader starts one of
# them.  It keeps the choice in this file, whose size it can't change.
dd if=/dev/zero bs=512 count=1 2>/dev/null | tr '\0' '\n' \
    > "$TO/boot/isoboot.default"
cat > "$TO/boot/loader.conf" <<'CONF'
autoboot_delay="0"
beastie_disable="YES"
boot_splash="YES"
splash=""
CONF
# Filer hides the names listed in the root's .hidden, one to a line.  Its
# folder boot/ is the loader's: add "boot" once, and leave the rest alone.
H="$TO/.hidden"
if [ ! -f "$H" ] || ! tr -d '\r' < "$H" | grep -qx boot; then
	# A last line without its newline would get "boot" on the end.
	[ ! -s "$H" ] || [ "$(tail -c 1 "$H" | wc -l | tr -d ' ')" = 1 ] ||
	    echo >> "$H"
	echo boot >> "$H"
fi
put_scripts "$TO/Library/Scripts" "$DATA"
attach "$ESP" "$ESP_TYPE" "$TMP/esp"
mkdir -p "$MNT/EFI/BOOT"
cp "$TO/boot/loader.efi" "$MNT/EFI/BOOT/BOOTX64.EFI"
cmp "$TO/boot/loader.efi" "$MNT/EFI/BOOT/BOOTX64.EFI"

say "copying the image (this takes a while)"
mkdir -p "$TO$IMAGES"
get "$IMAGE" "$TO$IMAGES/$NAME"
say "writing the rest to the disk; don't unplug it yet"
sync
[ "$(wc -c < "$TO$IMAGES/$NAME" | tr -d ' ')" = "$SIZE" ] ||
    die "the image on the disk is incomplete"

# A pool is checked while it is in use, the others while they aren't.
[ "$FS" = zfs ] || release
say "checking $DATA"
check_data || die "$DATA has errors"
release
[ ! -d /System/Library ] || put_scripts /System/Library/Scripts
say "done. Start the computer from $DISK (UEFI): the image starts by itself."
case $FS in
zfs|exfat)
	echo "    With more images in its $IMAGES it asks which one."
	;;
*)
	echo "    With more images in its $IMAGES it asks which one, and"
	echo "    remembers it.  Press a key during its countdown to choose again."
	;;
esac
