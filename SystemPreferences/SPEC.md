# System Preferences drop-in replacement - functional specification

Provenance: written on 2027-01-02 by a separate agent that read the original
sources (behavior and interface only). The implementers work from this file and
public documentation and do not open the GPL or LGPL originals.

## 1. PreferencePanes framework

### 1.1 Naming and installation

| Item | Value |
|---|---|
| Framework name | `PreferencePanes`; on Darwin targets `GSPreferencePanes` |
| Include | `<PreferencePanes/PreferencePanes.h>`; Darwin `<GSPreferencePanes/PreferencePanes.h>` |
| Link flag | `-lPreferencePanes`; Darwin `-lGSPreferencePanes` |
| Framework version directory | `1`, with `Current` pointing to it |
| Library | `libPreferencePanes.so.1.0.0`, SONAME `libPreferencePanes.so.1`, plus `.so` link |
| Framework path | `/System/Library/Frameworks/PreferencePanes.framework` |
| Library links | `/System/Library/Libraries/libPreferencePanes.so`, `.so.1`, `.so.1.0.0` |
| Headers | `/System/Library/Headers/PreferencePanes/` (link into the framework): `PreferencePanes.h`, `NSPreferencePane.h` |
| Domain | SYSTEM |

`PreferencePanes.h` includes `NSPreferencePane.h`. The latter needs Foundation and the AppKit nib declarations.

### 1.2 Public interface

Enumeration type `NSPreferencePaneUnselectReply`, in this order: `NSUnselectCancel` (0), `NSUnselectNow` (1), `NSUnselectLater` (2).

Class `NSPreferencePane : NSObject`. Instance variables, in this order, for subclass compatibility:

| # | Type | Name |
|---|---|---|
| 1 | `NSBundle *` | `_bundle` |
| 2 | `NSDictionary *` | `_info` |
| 3 | `IBOutlet NSWindow *` | `_window` |
| 4 | `NSView *` | `_mainView` |
| 5 | `NSView *` | `_firstKeyView` |
| 6 | `NSView *` | `_initialKeyView` |
| 7 | `NSView *` | `_lastKeyView` |
| 8 | `void *` | `_reserved` |

Existing panes read `_mainView` directly, and nib files connect `_window`.

Instance methods:

- `- (id)initWithBundle:(NSBundle *)bundle`
- `- (NSBundle *)bundle`
- `- (NSView *)assignMainView`
- `- (NSView *)loadMainView`
- `- (NSString *)mainNibName`
- `- (NSView *)mainView`
- `- (void)mainViewDidLoad`
- `- (void)setMainView:(NSView *)view`
- `- (NSView *)firstKeyView`
- `- (NSView *)initialKeyView`
- `- (NSView *)lastKeyView`
- `- (void)setFirstKeyView:(NSView *)view`
- `- (void)setInitialKeyView:(NSView *)view`
- `- (void)setLastKeyView:(NSView *)view`
- `- (BOOL)autoSaveTextFields`
- `- (BOOL)isSelected`
- `- (void)didSelect`
- `- (void)willSelect`
- `- (void)didUnselect`
- `- (void)replyToShouldUnselect:(BOOL)shouldUnselect`
- `- (NSPreferencePaneUnselectReply)shouldUnselect`
- `- (void)willUnselect`
- `- (void)updateHelpMenuWithArray:(NSArray *)arrayOfMenuItems`

Protocol `NSPreferencePaneCompatibility <NSObject>`, both optional: `+ (BOOL)isCompatible`, `+ (NSString *)compatibilityReason`.

Category `NSPreferencePane (GNUstepExtensions)`: `- (NSString *)iconLabel`, `- (NSComparisonResult)comparePane:(id)other`.

### 1.3 Semantics

| Member | Behavior |
|---|---|
| `initWithBundle:` | Retains the bundle. Releases itself and returns nil if the bundle has no identifier |
| `bundle` | The bundle given at creation |
| `hash`, `isEqual:` | By bundle identifier. Equal only to itself or another pane with an equal identifier |
| `mainNibName` | Info key `NSMainNibFile` without path extension; `Main` if absent |
| `loadMainView` | Returns the existing main view if set. Otherwise loads the nib named by `mainNibName` with the pane as owner; returns nil if loading fails. Then calls `assignMainView` and `mainViewDidLoad`, and returns the view |
| `assignMainView` | Returns the existing main view if set. Otherwise requires `_window`, raising `NSInternalInconsistencyException` if nil. Takes the window's content view as main view, removes it from the window, sets each unset key view to it, then releases the window and clears the outlet |
| `mainView`, `setMainView:` | Getter and retaining setter |
| `mainViewDidLoad` | Does nothing |
| Key view accessors | Plain, non-retaining. Default nil |
| `autoSaveTextFields` | YES |
| `isSelected` | YES when the main view exists and has a superview |
| `willSelect`, `didSelect`, `willUnselect`, `didUnselect` | Do nothing |
| `shouldUnselect` | `NSUnselectNow` |
| `replyToShouldUnselect:` | Posts on the default (in-process) notification center, object = the pane, no userInfo: `NSPreferencePaneDoUnselectNotification` for YES, `NSPreferencePaneCancelUnselectNotification` for NO |
| `updateHelpMenuWithArray:` | Does nothing |
| `iconLabel` | Info key `NSPrefPaneIconLabel` |
| `comparePane:` | Compares the two icon labels |

The notification names are string values; the header exports no constant symbols for them. The framework releases the bundle and main view on deallocation.

Panes built in code override `loadMainView`, set `_mainView` (or call `setMainView:`) and often return nil from `mainNibName`. This must keep working.

## 2. Application behavior

### 2.1 Identity

| Item | Value |
|---|---|
| Bundle | `/System/Applications/SystemPreferences.app` |
| Command | `/System/Library/Tools/SystemPreferences`, relative link to the executable |
| Executable and process name | `SystemPreferences` |
| `ApplicationName`, window and menu title | `System Preferences` |
| `CFBundleIdentifier` | `org.gnustep.SystemPreferences` |
| `NSPrincipalClass` | `SystemPreferences` |
| Application object | Plain `NSApplication`. An object of class `SystemPreferences` is its delegate |
| Defaults domain | `SystemPreferences`. Panes writing non-global defaults through the standard defaults land here (a color pane stores `ColorActiveProfiles` there) |

Callers find the app by the name `SystemPreferences`. Some also try `System Preferences.app` before `SystemPreferences.app`.

### 2.2 Pane discovery

- Directories: `Bundles` under the User, then Local, then System library. Not Network.
- Candidates: entries with extension `prefPane` that open as bundles.
- A bundle whose identifier was already seen is skipped, so user overrides local, which overrides system.
- Order: ascending by `NSPrefPaneIconLabel`.
- Discovery happens shortly after the window appears.

Info keys read by the host: `CFBundleIdentifier`, `NSPrincipalClass`, `NSPrefPaneIconFile` (resource file name with extension), `NSPrefPaneIconLabel`, `NSPrefPaneCategory`, `NSPrefPaneCompatibilityReason`. The framework reads `NSMainNibFile`. Panes ship the plist as `Resources/Info-gnustep.plist`. `GSPrefPaneLocalizesMainView` appears in one third-party pane and has no effect.

### 2.3 Categories

- A non-empty `NSPrefPaneCategory` wins.
- Otherwise the category is guessed from keywords found as substrings of the lowercased label, tried in the order Personal, Hardware, Network, System. No match gives `Other`.
- Display order: Personal, Hardware, Network, System, Other, then any custom category. Empty categories are not shown.

A replacement needs its own keyword table that gives these results:

| Label | Category |
|---|---|
| Desktop Background, Dock, Themes, Appearance | Personal |
| Date and Time, Defaults, Modifier keys | System |
| Internet | Network |
| Indexing, Kaleidoscope | Other |

For compatibility with unknown third-party panes, appearance, language, security, accessibility, font and color labels should map to Personal; display, keyboard, mouse, printer, sound and energy labels to Hardware; network, sharing and Bluetooth labels to Network; account, startup and volume labels to System.

### 2.4 Compatibility check

- At startup every pane's principal class is loaded.
- If it cannot be loaded, the pane is shown disabled and the reason is logged. One bad bundle must not stop the others.
- If the class responds to `isCompatible` and returns NO, the pane is shown disabled. Conforming to the protocol formally is not required.
- Reason: `compatibilityReason`, else the Info key `NSPrefPaneCompatibilityReason`, else a generic text.
- Choosing a disabled pane shows an alert titled `Not Compatible` with the reason.

### 2.5 Selection life cycle

- A pane object is created on first use with `initWithBundle:` and reused afterwards (one per identifier).
- Creation failures are logged and the current view stays.
- Showing a pane: if another is current, ask `shouldUnselect`; on Now call `willUnselect`, `didUnselect`. Then `loadMainView`, `willSelect`, put the view on screen, `didSelect`. The view already has its final size at `didSelect`.
- Returning to the overview: `shouldUnselect`; on Now call `willUnselect`, remove the view, `didUnselect`.
- Closing the window with a pane shown follows the same rule, then the app quits.
- `NSUnselectCancel` aborts the action.
- `NSUnselectLater`: remember the pending action (return to overview, or close) and perform it when `NSPreferencePaneDoUnselectNotification` arrives. On the Cancel notification, drop it. The original does not defer a pane-to-pane switch; it just ignores the request. A replacement should defer it.
- `changeFont:` from the font panel is forwarded to the current pane if it implements it.
- The window title is the current pane's label, else `System Preferences`.
- Panes are written for a content area of 640 x 440 points.
- The last window closing quits the app. The window position is not saved.
- Search filters panes by case-insensitive substring of the label. Escape returns to the overview.

### 2.6 Opening a pane from outside

Command line:
- The first argument not starting with `-` is the target.
- It matches, case-sensitively, a bundle identifier or the bundle directory name without `.prefPane`. Unknown targets are ignored.
- Known callers pass one bare name: `Sound`, `TimeZone`, `Keyboard`, `Display`, `Network`, `Energy`, `Bluetooth`, or any installed pane name.

Single instance (Distributed Objects):
- Registered name `io.github.gershwin-desktop.SystemPreferencesService`; the delegate is the root object.
- Protocol `SystemPreferencesService` with one method, `- (oneway void)openPane:(NSString *)target`.
- nil or empty target: show the overview. Otherwise open the target as above. Either way bring the window forward and activate the app.
- A second launch that reaches the service sends its target and exits with status 0. It uses a 5 s request timeout, and continues as a normal launch if forwarding fails (stale registration).

Workspace file opening: the original refuses `application:openFile:`. A replacement should accept it (section 4).

### 2.7 Other observable behavior

- **Main queue:** blocks sent to the libdispatch main queue from background threads must run while the GNUstep run loop is running. Panes depend on this. It must not busy-loop while idle.
- **Menus:** Info (Info Panel, Help); Edit (Cut x, Copy c, Paste v, Select All a); Windows (Arrange in Front, Miniaturize Window m, Close Window w); Services; Hide h; Hide Others H; Show All; Quit q.
- **Services:** the standard Services menu is present. The app provides no services of its own.
- **Localization:** only the menu titles of the app are looked up. Pane labels are used unlocalized. Menu.app localizes `NSPrefPaneIconLabel` from each pane's `InfoPlist` strings table, and a replacement should do the same. Pane text is looked up in the pane's own bundle, not the application's.
- **Help items:** the host never calls `updateHelpMenuWithArray:`, `autoSaveTextFields` or the key view getters.

## 3. Panes

All are in `/System/Library/Bundles`, SYSTEM domain, with executable name equal to the bundle name. The icon file is `<bundle name>.tiff`. "Global" means `NSGlobalDomain`. Writes to it preserve all other keys.

| Bundle | Identifier | Principal class | Label | `NSMainNibFile` |
|---|---|---|---|---|
| `DesktopBackground` | `io.github.gershwin-desktop.desktopbackgroundprefs` | `DesktopBackgroundPreferences` | Desktop Background | none |
| `Dock` | `io.github.gershwin-desktop.dockprefs` | `DockPreferences` | Dock | none |
| `Defaults` | `org.gnustep.userdefaultsprefs` | `Defaults` | Defaults | none |
| `TimeZone` | `org.gnustep.timezonemodule` | `TimeZone` | Date and Time | `TimeZone` |
| `ModifierKeys` | `org.gnustep.modifierkeysprefs` | `ModifierKeys` | Modifier keys | `ModifierKeys` |
| `InternetModule` | `org.gnustep.internetmodule` | `InternetModule` | Internet | `InternetModule` |
| `Themes` | `org.gnustep.themesprefs` | `Themes` | Themes | `Themes` |

None declares `NSPrefPaneCategory`. `Themes` is not in the original's default build, but it is installed on the reference machine.

### 3.1 DesktopBackground

Its source is licensed BSD-2 OR GPL-3.0-or-later and may be copied. In `gershwin-systempreferences/Modules/DesktopBackground/`:
- `DesktopBackgroundPreferences.h`, `.m`
- `DesktopBackgroundSettings.h`, `.m`
- `Tests/t_DesktopBackgroundSettings.m`
- also needed: `../Defaults/AppearanceMetrics.h` (same dual license)

The plist, icon, strings and makefiles there carry no license header of their own; recreate them or confirm their license first.

### 3.2 Dock

Same license and caveat. In `Modules/Dock/`:
- `DockPreferences.h`, `.m`
- `DockSettings.h`, `.m`
- `Tests/t_DockSettings.m`
- also needed: `../Defaults/AppearanceMetrics.h`

### 3.3 Defaults

Always compatible. An editor for a fixed set of GNUstep defaults in the Global domain.

Controls:
- A search field (case-insensitive substring of the key name).
- A single-selection list of key names, sorted.
- The selected key's category (`gui` or `back`) and a description (write new ones).
- An editor by type, with `Set` and `Default value` buttons.

Editors:

| Type | Control | Stored value |
|---|---|---|
| string | text field | string |
| bool | pop-up NO / YES | integer 0 / 1 |
| number | text field | integer; empty input means the pane default |
| array | list, text field, add and remove buttons; no empty or duplicate entries | array of strings |
| list | pop-up of allowed values | string |

Rules:
- The shown value is the effective defaults value, else the pane default below.
- Nothing is written until `Set`.
- `Set` writes the value. A value equal to the pane default removes the key instead.
- `Default value` only loads the default into the editor; `Set` commits it.
- `Set` is enabled only when the editor differs from the current value.
- Defaults are synchronized before reading and after writing. No notifications or commands.

Keys and pane defaults:

| Category, type | Keys (default) |
|---|---|
| gui, bool | `GSAllowWindowsOverIcons` (NO), `GSBrowserCellFontify` (NO), `GSInsertControlKeystrokes` (NO), `GSSavePanelShowProgress` (NO), `GSUseFreedesktopThumbnails` (NO), `GSUseGhostResize` (NO), `GSUseIconManager` (NO), `GSSuppressAppIcon` (NO), `NSUseRunningCopy` (NO) |
| back, bool | `GSAppOwnsMiniwindow` (YES), `GSFontAntiAlias` (YES), `GSOldClipboard` (NO), `GSBackHandlesWindowDecorations` (YES), `GSBackUsesNativeTaskbar` (YES), `GSStickyAppIcons` (NO), `GSStickyMiniWindows` (NO), `GSXEnableFontSet` (NO), `GraphicCompositing` (YES), `UseWindowMakerIcons` (YES), `XGPS-Shm` (YES) |
| gui, string | `GSAbortKey` (`Control-g`), `GSQuoteKey` (`Control-q`), `GSWorkspaceApplication` (`GWorkspace`), `NSHost` (empty), `NSMeasurementUnit` (`Centimeters`), `NSPreviewApp` (`gv`) |
| back, string | `GSBackend` (empty), `GSFontMask` (`*`) |
| gui, array | `GSAppKitUserBundles` (empty), `GSKeyBindingsFiles` (empty) |
| gui, number | `NSMaximumRecentDocumentCount` (5) |
| back, number | `NSColorsPerChannel` (256), `NSDefaultVisual` (0) |
| gui, list | `NSInterfaceStyleDefault` (`NSNextStepInterfaceStyle`; also `NSWindows95InterfaceStyle`, `NSMacintoshInterfaceStyle`, `GSWindowMakerInterfaceStyle`) |
| gui, list | `NSMenuInterfaceStyle` (`NSNextStepInterfaceStyle`; also `NSWindows95InterfaceStyle`, `NSMacintoshInterfaceStyle`) |
| back, list | `GSXIMInputMethodStyle` (`RootWindow`; also `OffTheSpot`, `OverTheSpot`, `OnTheSpot`) |

Gershwin's system-wide Global defaults override some of these (for example `NSUseRunningCopy` 1, `GSSuppressAppIcon` 1, `GSAppOwnsMiniwindow` 0).

### 3.4 TimeZone

Compatible if `/usr/share/zoneinfo` exists.

Controls:
- A clickable world map (equirectangular) with a marker per zone location. A click selects the nearest one.
- Fields for zone name, country code and comment.
- `Set Location` button.
- Check box `Hardware clock is in UTC`.

Data: one record per location with country code, latitude and longitude in signed degrees-minutes form, zone name and optional comment. Use the system's `zone1970.tab` or `zone.tab`, and a new map image.

Settings:
- The zone field starts from Global `Local Time Zone` (string, an Olson name; no pane default).
- `Set Location` does nothing if the field is empty. Otherwise:
  1. Writes `Local Time Zone` to the Global domain.
  2. If the zone file exists, runs `/usr/bin/sudo -S ln -sfn /usr/share/zoneinfo/<zone> /etc/localtime`.
  3. Calls `timeConfigDidChange` on the Distributed Objects service `org.gnustep.ClockExtraService`, if registered.
- UTC check box initial state: checked when the third line of `/etc/adjtime` is `UTC` (case-insensitive). A missing file or line means local time.
- Toggling writes a three-line file (`0.0 0 0`, `0`, then `UTC` or `LOCAL`), installs it as `/etc/adjtime` through sudo, removes the temporary file, and notifies the clock service.

Errors: sudo output is discarded, no password is supplied, and failures are only logged or silent. The replacement should:
- Use `sudo -A` (the Gershwin session sets `SUDO_ASKPASS`).
- Check the exit status and tell the user.
- Use a securely created temporary file, or pipe the content to a privileged writer.
- Accept only zone names from the zone table.

Platforms: the original behaves the same everywhere. `/etc/adjtime` is a Linux convention. Unverified advice for the replacement: FreeBSD and NextBSD mark a local-time hardware clock with `/etc/wall_cmos_clock`, while OpenBSD and NetBSD use a UTC offset setting. Disable the check box where it is not supported.

### 3.5 ModifierKeys

Compatible if an executable `xmodmap` is on `PATH`. The pane never runs it.

Six pop-ups, First and Second for each of Command, Alternate and Control, on these Global string keys: `GSFirstCommandKey`, `GSSecondCommandKey`, `GSFirstAlternateKey`, `GSSecondAlternateKey`, `GSFirstControlKey`, `GSSecondControlKey`.

Choices (title = X keysym name):

| Title | Value |
|---|---|
| None | `NoSymbol` |
| AltGr | `ISO_Level3_Shift` |
| Left / Right Alt | `Alt_L` / `Alt_R` |
| Left / Right Control | `Control_L` / `Control_R` |
| Left / Right Hyper | `Hyper_L` / `Hyper_R` |
| Left / Right Meta | `Meta_L` / `Meta_R` |
| Left / Right Super | `Super_L` / `Super_R` |
| Mode Switch | `Mode_switch` |
| Multi-Key | `Multi_key` |

Behavior:
- An unset or unknown value shows as None.
- Choosing an item writes that key only. No notification or command.
- It takes effect in applications started afterwards.

Back end facts (X11):
- Built-in values when unset: first Control `Control_L`, second Control `Control_R`, first Command `Alt_L`, first Alternate `Alt_R`, second Command and second Alternate none.
- A second key equal to the first is ignored.

**Comparison with the Keyboard pane** (`gershwin-components/Keyboard`, Modifier Keys tab, BSD-2):
- It has all six keys, all fourteen values, and the same domain. **It lacks no setting and no value.**
- It shows the built-in value for unset keys, where ModifierKeys shows None.
- It adds unknown stored keysyms to the pop-up, where ModifierKeys shows None.
- It labels Alternate as Option, and drops the XFree86 version note from the AltGr title.
- It does not require `xmodmap`.
- The only things that would disappear with ModifierKeys are the bundle name and identifier. Opening the target `ModifierKeys` would then match nothing unless an alias is provided.

### 3.6 InternetModule

Compatible if an executable `ifconfig` is on `PATH`, which is unrelated to the function.

Controls: a `Default Web Browser` pop-up and the chosen application's icon.

Behavior:
- Lists the applications `NSWorkspace` reports for the `http` scheme.
- Preselects the current best application for `http`.
- On change, sets it as best application for `http`, and for `https` too if it is registered for `https`.
- No feedback, errors, notifications or commands. Same on all platforms.

### 3.7 Themes

Compatible if `/System/Library/Themes` exists.

Controls:
- A single-selection grid of themes with icon and name.
- A preview image, and the name, authors, version, license and details of the selection.
- `Apply` and `Save` buttons.

List:
- `GNUstep` first (built in).
- Then every `*.theme` directory in `Themes` under all libraries, without duplicates, sorted case-insensitively. Names ending in `.backup` and a bundle named `GNUstep` are skipped.
- Icon: `Resources/icon.tiff`, else `Resources/icon.png`.

Details:
- Read from `Resources/Info-gnustep.plist`, else `Info.plist`: `GSThemeAuthors` (array), `GSThemeVersion`, `GSThemeLicense`, `GSThemeDetails`, `GSThemePreview` (file name in `Resources`).
- Missing preview: placeholder image. `GNUstep` has its own preview and no metadata.
- **Listing or previewing must never load theme code**, because loading alone patches live classes and can crash the application.

Actions:
- `Apply`: switches the theme of System Preferences only, for a trial. Nothing is stored.
- `Save`: writes Global `GSTheme` (string), synchronizes, and posts the distributed notification `GSThemePreferenceDidChangeNotification` (no object), which makes running applications switch at once.
- `GNUstep` is written explicitly, never removed, because the system default names another theme (`Eau`).

No commands, same on all platforms.

## 4. Known bugs and gaps

1. Workspace and Filer open panes by passing the full `.prefPane` path through workspace file opening. The app refuses `openFile:` and matches only names and identifiers, so from the code the pane is not selected. Accept full paths, both in `application:openFile:` and as an argument (including after `-GSFilePath`).
2. The value of a command line option (for example the number after `-GSScaleFactor`) can be mistaken for the target. Skip option and value pairs.
3. A request received before panes have loaded can be lost. Queue it.
4. An empty `openPane:` request returns to the overview without asking `shouldUnselect`.
5. Quitting from the menu does not ask the current pane.
6. After `NSUnselectLater`, a Cancel reply does not clear the pending action, and a Do reply with nothing pending is not guarded.
7. Pane-to-pane switching ignores `NSUnselectLater`.
8. Choosing the pane already shown calls `willSelect` and `didSelect` again.
9. A nil result from `loadMainView` is not handled.
10. Labels are not localized in the app, while Menu.app localizes them.
11. Defaults: removing a key equal to the pane default can restore a different system-wide value. Non-numeric number input is stored as 0.
12. TimeZone: silent sudo failures, a predictable temporary file copied as root, and no BSD clock handling.
13. ModifierKeys: unset keys show as None, and menu order is arbitrary.
14. InternetModule: irrelevant `ifconfig` requirement.
15. Themes: the current theme is not preselected, and `Save` with nothing selected can store an empty name.
16. The installed desktop entry points its icon at `System Preferences.app`, which does not match the installed directory name.
