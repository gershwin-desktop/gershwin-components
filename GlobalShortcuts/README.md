# Shortcuts

The Shortcuts tab of the Keyboard preference pane, for configuring global keyboard shortcuts, which Filer carries out. This directory holds the sources of the tab and their tests; `Keyboard/GNUmakefile` builds them into `Keyboard.prefPane`, and the localized text is with that of the pane, in `Keyboard/*.lproj`.

## Features

- View all configured global shortcuts
- Add new keyboard shortcuts with commands
- Edit existing shortcuts
- Delete shortcuts
- Automatic configuration management via GlobalShortcuts
- Filer reloads the shortcuts as soon as they change

## Building

Build and install the pane in `Keyboard`; see its README.

## Testing

`gmake` in `Tests`, then run `./obj/t_*`. To see the tab, open the Keyboard pane:

```sh
/System/Applications/SystemPreferences.app/SystemPreferences Keyboard
```

## Usage

1. **Adding Shortcuts**: Click the "+" button to create a new keyboard shortcut. Enter the key combination (e.g., "ctrl+shift+t") and the command to execute (e.g., "xterm").

2. **Editing Shortcuts**: Double-click a shortcut in the list to modify the key combination or command.

3. **Deleting Shortcuts**: Select a shortcut and click the "-" button to remove it.

4. **Key Combination Format**: Use this format:
   - Modifiers: `ctrl`, `shift`, `alt`, `cmd`, `mod1-mod5`
   - Keys: `a-z`, `0-9`, `f1-f24`, `space`, `return`, `tab`, etc.
   - Multimedia keys: `volume_up`, `volume_down`, `volume_mute`, etc.
   - Examples: `ctrl+shift+t`, `alt+f2`, `volume_up`

5. **Configuration Storage**: All shortcuts are saved to GlobalShortcuts and applied automatically.

6. **Filer Integration**: The tab posts a distributed notification when shortcuts change, and Filer reloads them.

## Requirements

- GNUstep development environment
- PreferencePanes framework
- Filer (carries out the shortcuts)

## Configuration Storage

The tab manages shortcuts via the GlobalShortcuts domain. The format is a dictionary where keys are the key combinations and values are the commands:

```
GlobalShortcuts = {
    "ctrl+shift+t" = "Terminal";
    "volume_up" = "amixer set Master 5%+";
}
```

You can also set shortcuts manually using the defaults command:

```sh
# Set individual shortcuts
defaults write GlobalShortcuts ctrl+shift+t Terminal
```

Changes made in the tab are immediately written to GlobalShortcuts and Filer is notified to reload them.
