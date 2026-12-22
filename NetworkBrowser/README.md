# NetworkBrowser

A GUI application for discovering and browsing network services advertised via mDNS/DNS-SD (Bonjour).

## Features

- **Service Discovery**: Automatically discovers network services advertised via mDNS/DNS-SD
- **Service List**: Displays all discovered services in a table view (left pane)
- **Service Details**: Shows detailed information about selected services (right pane)
  - Service name, type, and domain
  - Port number
  - IP addresses (IPv4 and IPv6)
  - Host name
  - TXT record properties
  - Computer model, for hosts that publish `_device-info._tcp`. That record
    is neither enumerated nor browsable, so it is asked for by the name of
    each service and host found (`HostModelQuery`, a TXT query on libdns_sd)
- **Filter field** under the panes narrows both lists
- **Open** uses the scheme of the type (`ssh`, `sftp`, `smb`, `afp`, `vnc`,
  `https`, otherwise `http`); **Copy Host and Port**, **Copy Address** and
  **Copy Connection** (an `ssh` command or a URL) are in the Edit menu;
  **Resolve Again** is in the File menu
- The window, and the type that was selected, are remembered

## Platform Support

NetworkBrowser is designed to work on multiple platforms:

- **Linux**: Debian/Ubuntu, Fedora/RHEL, and other distributions
- **BSD**: FreeBSD, OpenBSD, and other BSD variants

## Requirements

### Debian/Ubuntu
```bash
sudo apt-get install libavahi-compat-libdnssd-dev
```

### Fedora/RHEL
```bash
sudo dnf install avahi-compat-libdns_sd-devel
```

### FreeBSD/OpenBSD
```bash
sudo pkg install mDNSResponder
```

## Building

### Prerequisites
- GNUstep Make and libraries installed
- libdns_sd development headers and libraries
- Objective-C compiler (clang or gcc)

### Build, then install

Build as your own user first (`gmake`), then run `sudo gmake install`. The
install finds everything up to date and only copies it, so no root-owned
files end up in `obj/` or `NetworkBrowser.app` in the source tree. If an
earlier `sudo gmake` left some, hand them back with
`sudo chown -R "$USER" .` instead of deleting them.

## Running

```bash
openapp ./NetworkBrowser.app
# or
./NetworkBrowser.app/NetworkBrowser
```

## Architecture

### Components

1. **NetworkBrowser** (`NetworkBrowser.h/m`)
   - Main application controller
   - Manages the main window and split view
   - Implements NSNetServiceBrowserDelegate to discover services
   - Handles application lifecycle

2. **ServiceTypeName**, **ServiceConnection**, **ServiceAddresses**,
   **TXTRecordFormatter** (Foundation only, unit tested in `Tests/Unit`) and
   **HostModelQuery** (libdns_sd, asks for a host's model)
   - Type names and plain names of types, the filter, the identity of a service
   - The URL, the `ssh`/`sftp` command and the host and port that Open and
     Copy hand out
   - The IPv4 and IPv6 address block, link-local addresses marked
   - TXT record lines and the computer model of `_device-info._tcp`

3. **PaneHeaderView** (`PaneHeaderView.h/m`)
   - The header strip of the details pane

4. **Main** (`Main.m`)
   - Application entry point
   - Creates NSApplication instance and delegates to NetworkBrowser

## Dependencies

- **Foundation Framework**: NSNetServices, NSNetServiceBrowser
- **AppKit Framework**: NSWindow, NSView, NSTableView, NSTextView, NSSplitView
- **libdns_sd**: Service discovery library (Avahi-compatible on Linux)

## Implementation Details

### Service Discovery
The application uses `NSNetServiceBrowser` to browse for services of type `_services._dns-sd._udp` in the `local` domain. This discovers HTTP services including web servers, embedded devices, and other network services.

### Service Resolution
When a service is discovered, it's automatically resolved to obtain:
- IP addresses (converted from raw socket addresses)
- Port numbers
- Host names
- TXT record properties

### Thread Safety
The application uses GNUstep's autorelease pool system for memory management and properly handles the NSView/NSWindow hierarchy.