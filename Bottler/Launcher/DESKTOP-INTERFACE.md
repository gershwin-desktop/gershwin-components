# Launcher ↔ desktop interface

Status: design note, no code changed. Source of the current behaviour:
`Bottler/Launcher/BTDesktopRequests.{h,m}`, `Bottler/Launcher/BTMenuBridge.{h,m}`
and `Bottler/Launcher/main.m` as of `origin/dev` (79b5ebb). These files are not
on this checkout's branch; they are on `dev` and `feature/bottler`.

The desktop side (gershwin-workspace) was not readable from this session, so
every Workspace-side change below is inferred from what the Launcher expects.
Each one needs checking against that repository before it is built.

Reference: the freedesktop Application D-Bus interface (`Activate`, `Open`,
`ActivateAction`, with `platform_data` as `a{sv}`), from the Desktop Entry
specification, D-Bus section:
https://specifications.freedesktop.org/desktop-entry/1.5/dbus.html

## 1. Desktop requests (Workspace to app, and app to Workspace)

Today, `BTDesktopRequests` registers an `NSConnection` under the bundle name
and answers Workspace's Distributed Objects messages. The freedesktop
interface has no equivalent for raising, hiding or quitting, so those become
custom methods.

| Today (DO) | Direction | freedesktop | Plan |
|---|---|---|---|
| `application:openFile:`, `openFileWithoutUI:`, `openTempFile:`, `openFiles:`, `openURL:` -> `openArguments:` (starts the program with `-GSFilePath <path>` or `-GSOpenURL <url>`) | Workspace -> app | `Open(as uris, a{sv} platform_data)` | Use `Open`. Paths become `file://` URIs; one call carries several files, as `openFiles:` does. `openURL:` maps directly. `openFileWithoutUI:` and `openTempFile:` have no spec equivalent: send a namespaced key in `platform_data` (for example `io.github.gershwin-desktop.no-ui`), or keep the difference out of the interface. Temp files are not tracked by the Launcher today, so nothing is lost. |
| `application:openFile:` then `bringForwardLater` (raise after open) | Workspace -> app | `Open` does not raise | The Launcher raises the windows itself after the start (see 2). |
| `application:printFile:` (always returns NO) | Workspace -> app | none | Unsupported today. Keep it unsupported, or add a custom `Print(as uris, a{sv})` later. |
| `activateIgnoringOtherApps:`, `arrangeInFront:` | Workspace -> app | `Activate(a{sv} platform_data)` | `Activate` replaces `activateIgnoringOtherApps:`. The focus token goes in `platform_data` (`activation-token` or `desktop-startup-id`), which the Launcher currently has no way to receive. `arrangeInFront:` is a no-op today and needs no method. |
| `raiseWindows` -> `unhideAppWithPath:andName:` on the Workspace connection named by the `GSWorkspaceApplication` default | app -> desktop | none | Custom, owned by the desktop, because only the desktop can raise the windows of a Wine process. Proposed: `io.github.gershwin-desktop.Workspace.RaiseApplication(s path, s name)`. |
| `hide:`, `unhideWithoutActivation`, `isHidden` (all stubs; `isHidden` always NO) | Workspace -> app | none | Custom, and owned by the desktop, for the same reason as raising. Proposed: `io.github.gershwin-desktop.Workspace.HideApplication(s path, s name)` and `UnhideApplication(s path, s name)`. The desktop keeps the hidden state; the Launcher does not need it. |
| `terminate:` -> `askToQuit` -> `wine taskkill.exe /im <program>` (no `/f`, so the program may ask about unsaved documents) | Workspace -> app | none | Custom: `io.github.gershwin-desktop.Application.Quit()`, with no reply value. `taskkill` is asynchronous, so the Launcher cannot report whether the user cancelled. Keep the no-force behaviour. |
| Name: bundle name, `registerName:`; a second copy runs without the name | app | well-known bus name, object path from it | Use the bundle's desktop file ID as the bus name, object path with `.` and `-` replaced by `/` and `_`. Request the name with `DBUS_NAME_FLAG_DO_NOT_QUEUE`, so a second copy sees it is taken, as it does now. Name is an open question (section 4). |
| Error replies: `openArguments:` returns NO while ending | Workspace -> app | D-Bus error | Return a D-Bus error (for example `org.freedesktop.DBus.Error.Failed`) instead of NO. |

## 2. Menu bridge (`BTMenuBridge`)

The bridge uses Distributed Objects in both directions. Its partner is Menu,
which owns the protocol in `Menu/Sources/Common/GNUStepMenuIPC.h`. The freedesktop
Application interface does not cover menus, so these calls stay as they are
unless Menu's protocol changes. A standard alternative, `com.canonical.dbusmenu`,
exists, but it would be a change to Menu, not to the Launcher, and is not
assessed here.

Outbound, bridge to Menu. Connection to the name `io.github.gershwin-desktop.MenuServer`, protocol `GSGNUstepMenuServer`:

1. `updateMenuForWindow:menuData:clientName:` (oneway), from `send:ofWindow:`, `giveMenus:`.
2. `unregisterWindow:clientName:` (oneway), from `unregisterWindow:`, `forgetWindow:`, `stop`.
3. `respondsToSelector:` on the proxy, used as a feature test in `giveMenus:` before the bar is hidden.

Inbound, Menu to bridge. `BTMenuClient` implements `GSGNUstepMenuClient`, reached through the port registered as `io.github.gershwin-desktop.MenuClient.<pid>`:

4. `activateMenuItemAtPath:forWindow:` (oneway), a menu item was chosen.
5. `requestMenuUpdateForWindow:` (oneway), Menu wants the menus of a window.
6. `validateMenuStateForWindow:` (bycopy, synchronous), read states before a menu opens.
7. `refreshedMenuDataForWindow:` (bycopy, synchronous), GTK-style lazy submenus.
8. `requestApplicationMenuUpdate` (oneway), implemented as an empty method: the bridge never sends app-level menus, so a windowless program shows no menu bar. This is a gap, not a design choice.
9. `menuBarDidBeginTracking` (oneway), a press in the menu bar.

Methods of the protocol the bridge never calls: `updateMenuEnabledStatesForWindow:`, `updateMenuForApplication:`, `unregisterApplication:`, `updateApplicationMenuEnabledStates:`, `blinkMenuTitle:`.

No change is proposed for the menu calls in this note. Only the Application-level gap (item 8) is worth a follow-up.

## 3. Changes needed in gershwin-workspace (inferred, not verified)

1. Open: when the target has the freedesktop name on the bus, call `Open` with URIs, not `openFile:`/`openFiles:`/`openURL:` over DO. Keep the DO path for GNUstep applications that do not own such a name.
2. Activate: send `Activate` with the focus token in `platform_data` where `activateIgnoringOtherApps:` is sent today.
3. Ordering: the Launcher comments say Workspace asks for a second document a moment after the first. With D-Bus, Workspace must wait for the name to be owned (`NameOwnerChanged`) before the `Open` call, or the call is lost.
4. Raise, hide and unhide: implement `RaiseApplication`, `HideApplication` and `UnhideApplication`, and keep the existing `unhideAppWithPath:andName:` working until the Launcher is switched over. The Launcher reads the `GSWorkspaceApplication` default and silently does nothing when it is missing.
5. Quit: call `Application.Quit()` for D-Bus-named applications, and keep `terminate:` over DO for the rest.
6. Lookup: find running applications by the new bus name as well as by the DO name, so two lookups do not disagree.
7. Hidden state: Workspace is the only owner of window state, so it must track which applications it has hidden and report it in its own menus. The Launcher's `isHidden` stub is not a source of truth.

## 4. Open questions

- Bus name: the desktop file ID of the bundle, or `io.github.gershwin-desktop.Bottler.<name>`? The freedesktop rule ties the bus name to the desktop file ID, so the first is preferred if the ID is stable.
- Namespace of custom methods: `io.github.gershwin-desktop.Workspace` for the desktop side, and `io.github.gershwin-desktop.Application` for the Quit method. Both need the same name as the `MenuServer` name style, to be decided with the Workspace owners.
- Whether `openFileWithoutUI:` and `openTempFile:` are needed at all, or can be dropped.
- Whether `Print` is wanted before the interface is published.
- Whether the menu traffic should move to `com.canonical.dbusmenu`. Out of scope for this note.
