# ZFS in Disk Utility

## How ZFS looks to the user

| ZFS | In Disk Utility | Why |
|---|---|---|
| pool | **Pool**, inside its disk in the place of its partition; a top-level row like a RAID set when it spans several disks | like an APFS container: a box of space on one or more disks |
| dataset (file system) | **Volume** below its pool | what people mount, name and erase |
| dataset that only groups others (`canmount=off`, `mountpoint=none`) | not shown, its volumes move up | it holds no files, so it is no volume |
| nested dataset | volume below its volume | deleting the outer one deletes it, so the nesting must be visible |
| zvol | **Virtual disk** below its pool | a disk made of pool space |
| vdev | **set** on the RAID tab: Mirrored, Striped, Parity | the RAID words Disk Utility always had |
| snapshot | **Snapshot** on the Snapshots tab | as with APFS |
| rollback | Restore Volume to Snapshot | says what happens to the files |
| clone | New Volume from Snapshot | the same |
| send and receive | Restore tab | copying a volume elsewhere is what Restore is for |
| export, import | **Eject**, **Mount** of the pool or its disk | after Eject the disks can be taken out |
| scrub | **Verify Disk** | reads and checks everything |
| `zpool clear` and scrub | **Repair Disk** | gives failed disks another chance, then repairs from the good copies |
| `zpool status` | the advice First Aid shows while a pool is selected | whole sentences: what is wrong, whether the data is safe, what to do |
| hot spare | **Spare** disk | takes over by itself |
| quota, reservation | **Quota**, **Reserve** under Size Options | the APFS words |
| native encryption | "ZFS (Encrypted)" format, **Unlock**, **Lock** | the same |
| resilver, replace | **Rebuild** | the word of the RAID tab |
| offline, online | **Turn Off**, **Turn On** a disk | |

The pool, its partition and its disk are one thing to the user: mount,
unmount, verify and repair do the same from each of these rows. Verify and
repair of an ejected pool open it without mounting anything and eject it again.
On a whole disk they treat every partition in turn, pools included.

In the list of devices a pool on one disk has one row, never one for the
partition and another for the pool: the pool while it is in use, its partition
(which can be erased) after Eject. A pool that only repeats the name of its
volume is titled "Pool" with its size, so that each name is there once. This is
a matter of the list (`-[DUDeviceBrowserController arrangeRows]`); the
model keeps both objects. A partition and its volume share a row in the same
way, whatever the file system: the volume, or the partition while it has none.

The words pool, volume, snapshot, disk are the only nouns in the user
interface. dataset, vdev, zpool, scrub, resilver, export and import appear
nowhere but in the log, where the tools speak for themselves.

## Tabs

- disk or partition: First Aid, Erase, Partition, RAID, Restore
- pool: First Aid, Volumes, RAID, Restore
- volume of a pool: First Aid, Erase, Volumes, Snapshots, Restore

Volumes takes the place of Partition: a bar of the shared space, the
volumes in a table, + and -, and Options. RAID makes a new pool while disks
are selected and shows and changes the disks of a pool while one is selected.

## First Aid

First Aid is where ZFS checks itself. Selecting a pool (or one of its
volumes) shows when it was last checked and what came out, and the advice of
`-[DUZFSPool adviceAtDate:]`. Verify Disk reads everything and reports;
Repair Disk first forgets old errors, so that a disk that was only unplugged
gets another chance, and then does the same. Both can be stopped, and a check
that something else started is shown with its progress and can be joined.

## What a new pool is

Erasing a disk as ZFS makes a partition table with one partition, a pool on
it and one volume, both named as asked. Nobody has to make a "pool" to use
ZFS. The pool itself cannot be mounted (`canmount=off`) and hands the mount
folder of the system to its volumes, so the volume "Photos" is mounted at
`/media/Photos`. The user who made it owns the new, empty volume.

## Safety rules

1. A disk or partition of a pool in use cannot be erased, partitioned or
   written to; the pool must be ejected or deleted first. Raw writes such as
   dd are not stopped by the kernel, so the backend refuses them itself and
   not only the buttons.
2. Volumes the running system needs cannot be unmounted, erased, renamed or
   deleted, and their pool cannot be ejected or deleted.
3. `zpool add` and `zpool attach` never run with `-f`: a wrong layout can not
   be undone. `zpool create` and `zpool replace` use it, after the
   confirmation named the disks.
4. Passwords go to the tools on standard input, never as arguments.
5. A pool last used by another system is only taken over after asking.

## Parts

- `Sources/Models/DUZFSPool`, `DUZFSVolume`: the model.
- `Sources/Backend/ZFS/DUZFSParser`: reads the tools' output, pure.
- `Sources/Backend/ZFS/DUZFSAction`: a command as the user asked for it, and
  the `DUZFSManaging` protocol the controllers see.
- `Sources/Backend/ZFS/DUZFSStorageBackend`: wraps the backend of the
  platform. Linux, FreeBSD and NextBSD use the same code.
- `Sources/Operations/DUZFSOperation`: runs an action.
- `Sources/Controllers/DUVolumesViewController`, `DUSnapshotsViewController`,
  `DURAIDViewController`: the tabs.
