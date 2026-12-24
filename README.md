# coquille OS

A calm, fast desktop on Arch Linux and Hyprland. One Rust program, `coquille`, draws the whole shell: bar, dock,
launcher, notifications, settings, screen capture, task manager, dictation, login screen. It is drawn by the processor:
the graphics card stays free for games and local AI.

![The wallpaper the system comes with](fond-livre.jpg)

## What it does

- **Familiar gestures.** The keyboard shortcuts are those of Windows: `Super` opens the launcher, `Super`+arrows place
  windows, `Super`+`Shift`+`S` captures, `Super`+`V` shows the clipboard history. `Super`+`F1` lists them all.
- **Your PC as it is.** The installer takes the free space of a disk and leaves the existing partitions, Windows
  included, untouched. Language, keyboard and time zone are asked, never assumed.
- **Any hardware, by asking the system.** No list of brands or models: screens, sound, network and cards are read from
  the kernel and its services.
- **Drivable by an agent.** Every setting and every button has a name, through D-Bus, accessibility and an MCP server.
- **Try before installing.** The key opens the real desktop; the kernel keeps the PC's disks read-only meanwhile.
- **Your data, protected.** The whole disk can be encrypted at installation, and Settings names the installed programs
  that have a known security flaw, without sending anything about your PC.
- **Updates that can be undone.** Btrfs snapshots before each update, listed in the start menu. The system's own
  packages come signed from this repository's releases; when they cannot be reached, everything else still updates.

## State

Used and tested in virtual machines at every change, on GitHub runners included. Not yet proven on a range of real
machines: treat it as a preview, and back up your files before installing it anywhere.

The installation key starts with Secure Boot on or off. Known limit: it needs free space on the disk (it neither shrinks
Windows nor erases a disk).

## Building

The workshop runs in Arch Linux, native or under WSL 2, as root:

```sh
sh tests/verifier.sh          # the static checks
sh outils/cle-usb.sh          # makes the installation key image, from the last commit
sh outils/cle-usb/essai.sh    # installs it on a blank virtual PC without network, and looks at the result
```

The key only carries packages signed by a repository key you hold: `outils/depot-paquets.sh` explains itself.

## Layout

| Path | What lives there |
| --- | --- |
| `coquille/` | the shell: one crate per piece, a shared foundation, the theme |
| `hyprland.lua` | the window manager's configuration and every shortcut |
| `outils/` | installer, installation key, package repository, publishing |
| `tests/statique/` | checks without a machine, each one proven red on its own sabotage |
| `tests/vm/` | user journeys played in a virtual machine |
| `spec/` | TLA+ models of the parts that run at the same time |

## Licence

Not chosen yet: until a `LICENSE` file is here, all rights are reserved. The libraries inside the program keep theirs:
their notices are installed in `/usr/share/licenses/coquille/THIRD-PARTY`.

[![Made with Slint](https://raw.githubusercontent.com/slint-ui/slint/master/logo/MadeWithSlint-logo-whitebg.png)](https://slint.dev)
