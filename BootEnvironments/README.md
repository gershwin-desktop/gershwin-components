# FreeBSD Boot Environments Manager

<img width="602" height="490" alt="image" src="https://github.com/user-attachments/assets/f9fddfea-8801-49b5-8048-bcbec4133d1b" />

A GNUstep System Preferences pane for managing FreeBSD boot environments.

## Features

- **List**: the boot environments `bectl list` reports, with which one runs
  now, which one starts next, where each is mounted, its size and age
- **Create**: a new boot environment as a copy of the running system
- **Rename**, **Mount**, **Unmount** and **Delete** a boot environment
- **Set Active**: choose the boot environment the computer starts up from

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