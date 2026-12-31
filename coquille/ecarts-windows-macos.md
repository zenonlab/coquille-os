# Gaps between the coquille and Windows 11 and macOS (02/12/2026)

Operator's request (01/12): « a complete OS, truly usable ». This table compares each section, with its
DEPTH (how far each section goes), to the Windows 11 Settings and the macOS System Settings.

- Coquille side: every cell is VERIFIED in the code (`Section::ALL` of `src/settings/mod.rs`, `ui.slint`,
  modules of `src/settings/`, pieces), on 02/12/2026.
- Windows and macOS side: knowledge of both products, cross-checked with Apple's official guide « Change System
  Settings on Mac » (support.apple.com/guide/mac-help/mh15217, macOS 26). Screen by screen: not reread today.

Legend of the « Decision » column:
- **ADD**: useful every day and costs 0 bytes and 0 wake-ups at rest; done directly, one line in
  `tests/banc/a-faire.txt`.
- **OPERATOR**: real cost (memory, daemon, package) or product choice; submitted with its cost.
- **—**: at parity, nothing to do.

## System

| Section | Windows 11 | macOS | Coquille (verified) | Gap | Decision |
|---|---|---|---|---|---|
| Displays | Resolution, scale, refresh rate, orientation, several displays (extend, duplicate), main, identify, HDR, brightness, night light | Resolution, brightness, True Tone, Night Shift, arrangement, mirroring, HDR | Resolution, scale, rotation, FreeSync, mirror/extend, dragged and named arrangement, main, Identify, 15 s trial with revert, scheduled night light, brightness per display (08/12: slider + arrows, DDC/CI `ddcutil setvcp 10` or laptop backlight `brightnessctl`, keys through the OSD `luminosite:+5|-5`; route 81 proves the « cannot be set » case of the VM, real DDC/CI and backlight not measured) | HDR not offered (experimental in the Hyprland wiki) | Brightness: done, to prove on the real machine; HDR: **OPERATOR** once Hyprland stabilises it |
| Sound | Output, input, per-app volume, mixer, effects, spatial sound, system sounds | Output, input, sound effects, alert, input volume | Output, input, per-app volume, dictation language | System sounds and alert missing; no microphone volume setting outside the list | Microphone volume: **ADD** (`pw` exists); system sounds: **OPERATOR** (a sound player = process and files) |
| Notifications | Per app (banners, sound, priority), scheduled Do not disturb, Focus | Per app (style, preview, grouping), scheduled Focus | Per app, Do not disturb (toggle, Super+N), scheduled Do not disturb (switch, start and end by 30 min, core aligned minute, 07/12) | Scheduled: not proven in the VM | Scheduled: CODED 07/12 (route to write) |
| Power and battery | Power mode, screen and sleep, battery saver, per-app usage | Energy saver, battery, battery health | Power profile, lock, screens off, sleep, battery | Per-app battery usage and health missing | Health (UPower `Capacity`): **ADD**; per-app usage: **OPERATOR** (continuous sampling = wake-ups) |
| Storage | Space per category, automatic Storage Sense, cleanup | Recommendations, space per category | Disks, cleanup (cache, trash, thumbnails) | Automatic cleanup missing | **OPERATOR** (systemd timer = 0 at rest but deletion without a gesture) |
| Multitasking | Window snapping, virtual desktops, Alt+Tab | Mission Control, Spaces, Stage Manager | Corner gestures (fixed), Super+Tab, Hyprland workspaces | Nothing adjustable (gesture of each corner, snapping, focus) | Gesture per corner: **ADD** (closed list `GESTURES`); focus follows the mouse (`follow_mouse`, Mouse and keyboard, key `focus-follows-mouse`): CODED 07/12, VM route not run |
| Clipboard | History, pinned, synced | — | `presse-papiers` mode of the launcher (100, pinned); « Clear history » in Settings > Privacy (`cliphist wipe`, 07/12) | Disable missing; clear not proven in the VM | Clear: CODED 07/12 (route to write) |
| Remote desktop | Remote desktop | Screen sharing | Missing | Missing | **OPERATOR** (wayvnc or grd: daemon and network opening) |
| About | PC name, hardware, version, rename | Information, name, serial number | Hardware in Devices; no « About » page, no renaming | Computer name not editable | **ADD** (hostname1 `SetStaticHostname`, D-Bus, polkit) |
| Recovery | Reset, go back, advanced startup | Restore | snapper snapshots + « Go back » (Updates, off by default, 04/12) | Advanced startup (reset) missing | DONE 5/21 (route 63) |

## Devices and network

| Section | Windows 11 | macOS | Coquille (verified) | Gap | Decision |
|---|---|---|---|---|---|
| Bluetooth | Turn on, devices, add, device battery | Turn on, devices, options | Turn on, search, pairing, list | Device battery not shown | **ADD** (BlueZ `Battery1`) |
| Devices | Device manager, mouse, keyboard, pen, printers, USB | Keyboard, mouse, trackpad | Manager (Windows categories, driverless flagged, plugging seen live) | — | — |
| Mouse and keyboard | Speed, buttons, scrolling, touchpad (gestures), layouts, repeat | Speed, natural scrolling, secondary click, shortcuts | Speed, natural scrolling (mouse and touchpad), tap to click, layout (closed list), repeat delay and rate | Scrolling speed missing; editable shortcuts: DONE 6/21 (route 64) | Scrolling speed (`scroll_factor` 0.2-3.0, key `scroll-speed`): CODED 07/12, VM route not run; shortcuts: DONE 6/21 |
| Printers and scanners | Add, default, queue, test, scan | Same | Search, add, default, test page, remove, scan | Queue not shown | **ADD** (`lpstat -o` on entry) |
| Phone | Phone Link | iPhone Mirroring, Continuity | KDE Connect (enable, pair, battery in the status, phone notifications as cards, received file notified in Downloads, « Send a file » through the portal's chooser; off by default, 04/12) | Phone screen mirroring missing; real phone not proven (SIMULATED phone) | DONE 7/21 (route 31) |
| Wi-Fi | Networks, known, properties, random | Networks, known, details | Networks, password in place | Known networks (forget) missing | **ADD** (NetworkManager `Delete`) |
| Ethernet, connection sharing, proxy | Yes | Yes | Connection sharing (Settings > Wi-Fi, off by default, editable name and password, 04/12); proxy (Settings > Private network, script or server, off by default, 04/12) | — | Ethernet (state, IP): **ADD**; sharing: DONE 8/21 (route 65); proxy: DONE 9/21 (route 66) |
| VPN and firewall | VPN, firewall (Defender) | VPN, firewall | WireGuard and OpenVPN (.ovpn, credentials asked at connection, 05/12) imported, Always on; nftables firewall | — | DONE 10/21 (networkmanager-vpn-plugin-openvpn plugin, without GTK) |
| Graphics cards | Preference per app | — | Card per app | Desktop card, coquille rendering | Already listed (« Settings > Graphics cards EXTENDED ») |

## Personalisation

| Section | Windows 11 | macOS | Coquille (verified) | Gap | Decision |
|---|---|---|---|---|---|
| Wallpaper | Picture, slideshow, colour | Picture, dynamic, clock | Pictures and videos (animated background); slideshow (folder, 1 min to 1 day, systemd timer, off by default, 05/12) | — | DONE 11/21 (no process at rest) |
| Window appearance | Transparency effects, animations | Reduce transparency | Animations on/off (Accessibility) | Corners, spacing, border width not adjustable; no folded « Advanced » area per section | Corners, spacing, border: CODED 07/12 (Wallpaper page, `settings/window_look.rs`, keys `window-corners`, `window-gaps`, `screen-edge-gaps`, `window-border`), VM route not run; folded « Advanced »: **ADD** |
| Colours and theme | Light/dark, accent | Appearance, accent, icons | Fixed dark, fixed cyan accent (design choice) | Light mode missing | **OPERATOR** (2nd set of tokens; design decision of 28/11) |
| Fonts | Installed fonts | Font Book | Settings > Wallpaper > Fonts: installed families (fc-list), interface font (GTK, dconf) and terminal font (foot.ini), keys `interface-font`, `terminal-font` (07/12) | Coquille's own text and Qt apps keep their font; no font install or preview | DONE 13/21 (code; VM route not written) |
| Bar and dock | Position, auto-hide, items | Size, magnification, position, hiding | Dock with fixed smart hiding; fixed bar | Nothing adjustable | Dock hiding on/off: **ADD** |
| Lock screen | Background, status | Delay, message | hyprlock, delay in Power | Lock screen background not adjustable | **ADD** (same picture as the wallpaper, fond.sh) |

## Applications, accounts, time

| Section | Windows 11 | macOS | Coquille (verified) | Gap | Decision |
|---|---|---|---|---|---|
| Applications | Installed, default, startup, advanced | Opening, login items | Default, find and install, uninstall; startup in the dashboard | Startup not in Settings | **ADD** (link to the dashboard's Startup tab) |
| Accounts | Password, other accounts, Windows Hello, sign-in | Users, Touch ID, passwords | Password, add, delete, administrator; fingerprint (fprintd: reader and saved fingers read, « Add a fingerprint », no reader said, 07/12); automatic login (greetd `initial_session`, own account only, warning shown, off by default, key `automatic-login`, 07/12) | Fingerprint not used to sign in yet (pam_fprintd), no removal | Automatic login: DONE 15/21 (code; VM route not written); fingerprint: DONE 14/21 (code; VM route not written, real proof = real machine) |
| Date and language | Date, time zone, language, region, formats, input | Language, region, formats, date | Automatic time, time zone, system language | Regional formats (date, numbers) missing | **ADD** (`LC_TIME`, `LC_NUMERIC` through locale1) |
| Updates | Check, history, pause, options | Automatic update | Check, install, snapshots, pause 7/14/35 days (gap 16/21), automatic update off by default (gap 17/21: snapshot before, held by an announced manual intervention) | — | Done (operator's decision, 04/12) |
| Backup | Windows Backup | Time Machine | btrfs disk, hourly snbk, now | — | — |

## Accessibility and privacy

| Section | Windows 11 | macOS | Coquille (verified) | Gap | Decision |
|---|---|---|---|---|---|
| Accessibility | Text size, contrast, pointer, magnifier, narrator, on-screen keyboard, sticky keys, colour filters, captions | VoiceOver, zoom, contrast, reduce motion, accessibility keyboard | Text size, contrast, pointer, animations, magnifier, screen reader (orca), colour filters (gap 18/21: greyscale, deuteranopia, protanopia, tritanopia, Hyprland screen shader) | Sticky keys, on-screen keyboard, captions missing | Sticky keys: **DROPPED by the operator on 07/12** (xkeyboard-config 2.49 has NO sticky-keys option, its man page lists only `lv3:*_switch_latch`; Hyprland exposes no AccessX control: no standard way); on-screen keyboard and captions: **OPERATOR** |
| Privacy | Per permission (microphone, camera, location…), history | Per permission | Right now (microphone, camera), portal permissions, remove | — | — |

## When something breaks (31/12/2026)

| Failure | Coquille | Proof |
|---|---|---|
| The desktop crashes | Comes back alone, terminals reopened with their work, applications opened again, every window back on its desktop, its screen, at its size (macOS does it, Windows leaves it off); never a game, never twice in 2 min; `REPRISE_APPLIS=0` in reprise.conf | Routes 114, 117 |
| The desktop freezes without crashing | Asked each minute; 60 s without an answer (`REPRISE_FIGE_S`), it is ended and comes back as after a crash (macOS does it; on Windows the user must know a shortcut) | Route 120 |
| The bar and the dock freeze | systemd is told each minute that they live; 3 missed, started again | Rust test |
| A program crashes alone | Said, with a « Reopen » button (macOS: « quit unexpectedly »); never opened again by itself | Route 119 |
| The graphics card resets | The desktop stays | Route 115 |
| A program freezes | Asked after a few seconds: « Force stop » or « Wait », in the user's language (Hyprland's own window, `enable_anr_dialog`) | Route 119 (the question is asked; its window needs a real card) |
| Memory full | One application closed, never the desktop; said by its name with « Reopen » (neither Windows nor macOS says it) | Routes 111, 119 |
| Disk almost full | Said once, with a button to free some space; `disque-plein.conf` = GiB left (default 5 %, 10 at most) | Route 119 |
| Any service of the system falls, again and again | Started again for ever, up to 30 s apart, whichever package brought it (a generator asks the unit files, no list); said by the health check | Guard 245, route 119 |
| The lock screen crashes | Started again, the session stays locked | Route 117 |
| A crash report of 32 GB | Cut at 512 MB, 1 GB for all: the SSD is spared | Guard 245 |
| A disk about to fail (SMART) | Said at once, during the session too | Rust test; never seen on a real dying disk |
| Damaged files (btrfs) | Every file read back once a month, said once | Route 118 |
| Crash of the kernel | Cause archived by systemd-pstore, said at the next start | Route 118 (report simulated) |
| A program that blocks the shutdown | Waited for 45 s instead of 90 | Route 118 |
| Computer totally frozen | Never restarted by itself (operator). By hand, without damage: Alt + Print Screen held, then S, U, B (`kernel.sysrq`) | Guard 245 |
| The computer no longer starts after an update | The system before the update comes back by itself (Windows: automatic repair; macOS: by hand) | Guard 154 |
| Repair fetched from the internet (Windows « quick machine recovery »), reports sent to the maker | NOT covered: they send the computer's data to a server; ours never leave it | Decision |
| Text typed and never saved | Kept only by an application that does it itself, as on Windows; macOS asks each application to use its own system for it | Decision |
| SSD never told what is free | Nothing to add: btrfs does it alone (`discard=async` by default since Linux 6.2) | btrfs(5) |
| Firmware updates (fwupd), AppArmor | NOT covered: they prevent no failure seen here | Decision |

## Summary

- At parity or beyond: Devices, Backup, Privacy, Displays (brightness: real DDC/CI and backlight still to prove on the real machine), Printers.
- 20 **ADD**: each one becomes a line of `tests/banc/a-faire.txt`, proven by a route.
- **OPERATOR**: subjects whose cost is named above. DECIDED on 04/12 (« add them »): the 21 are `(banc)` tasks of `tests/banc/a-faire.txt`, each off by default, 0 bytes at rest.
