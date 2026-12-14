# FreeBSD Boot Environments Manager

<img width="602" height="490" alt="image" src="https://github.com/user-attachments/assets/f9fddfea-8801-49b5-8048-bcbec4133d1b" />

A GNUstep System Preferences pane for managing FreeBSD boot environments.

## Features

- **List**: the boot environments `bectl list` reports, marked **Running**
  and **Starts next**, with where each is mounted, its size and age
- **Create**: a new boot environment as a copy of the running system
- **Rename**, **Mount**, **Unmount** and **Delete** a boot environment
- **Set Active**: choose the boot environment the computer starts up from
- **Start Once**: start a boot environment on the next startup only
  (`bectl activate -t`); the one after that goes back to the active one

## NextBSD

On a NextBSD ZFS install every update goes into a new boot environment named
after its version, such as `27.0.0-193`. The list marks those versions in its
**Made By** column, and **Keep the last N versions NextBSD made** sets `keep=N`
in `/Local/Library/Preferences/org.nextbsd.bootenv-update.conf`, the number
NextBSD's updater keeps after an update. Boot environments with names someone
chose are never removed by it.

## Privileges

This uses [SudoAskPass.app](https://github.com/probonopd/sudoaskpass) to become root for the `bectl` commands that change something; the list is
read without a password.

## Building

```sh
gmake clean
gmake
sudo gmake install
```

The preference pane will be installed to `/System/Library/Bundles/BootEnvironments.prefPane`.