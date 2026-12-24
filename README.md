<p align="center"><img src="Resources/Pictures/icon.png" width="128" alt="Underglass icon"></p>
<h1 align="center">Underglass</h1>
<p align="center">How hard your Mac is working, on one sheet of glass.</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Resources/Pictures/dark.png">
    <img src="Resources/Pictures/light.png" width="640" alt="The Underglass panel, with CPU, memory, GPU, network, battery and disk">
  </picture>
</p>

CPU, memory and power sit in the menu bar. Click them, or press ⌥Space, for the rest: GPU, network, disk, battery,
temperatures, and which apps are using your Mac.

- **Asks for no permission.** It runs in the App Sandbox and cannot use the network or open your files.
- **Light on energy.** It redraws only when a number changes, and stops when the display sleeps.
- **Made for the Mac.** Swift, AppKit and SwiftUI, no third-party code. Liquid Glass on macOS 26 and later, light and
  dark, usable from the keyboard alone.

## Install

Needs macOS 14 or later and a Mac with Apple silicon.

1. Download [Underglass.zip](https://github.com/ahmetb05/underglass/releases/latest/download/Underglass.zip), open it,
   and move Underglass to your Applications folder.
2. Open it. macOS stops it the first time, because Underglass is not notarized by Apple yet.
3. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. This is needed only once.

If you would rather not, build it yourself: with Swift 6.2 or later (Xcode 26 or its Command Line Tools), `./install.sh`
builds Underglass, puts it in Applications and starts it.

**Not in the menu bar?** On macOS 26 and later, check that Underglass is on in System Settings → Menu Bar. On a Mac with
a notch, a full menu bar can hide it; ⌥Space still opens the panel.

**Updates:** Underglass has no network access, so it does not look for them itself. Settings has a link to the latest
version.

**Uninstall:** quit Underglass and move it to the Trash. Its settings are in
`~/Library/Containers/io.github.ahmetb05.underglass`.

So far it has been used on one Mac, an M5 MacBook Air with macOS 27. If something looks wrong on yours, please
[open an issue](https://github.com/ahmetb05/underglass/issues).

## Use

| Do this | To |
| --- | --- |
| Click the menu bar item, or ⌥Space | Open the panel |
| Arrow keys, Return | Move, open a metric |
| Esc | Go back, then close |
| ⌘, | Settings: what the menu bar shows, how often it updates, the shortcut, light or dark |

CPU percentages, also those of single apps, are shares of all cores together: on a Mac with 10 cores, one busy core is
10%. Activity Monitor counts per core and calls the same thing 100%.

## Security

Underglass runs in the App Sandbox with the hardened runtime: no network connections, no access to files.
[`Underglass.entitlements`](Resources/Underglass.entitlements) lists its only two exceptions, both used for reading:

1. The hardware controller, for watts.
2. Processor time and memory per process, for the app lists.

Because of these, and because temperatures have no public interface, it cannot be in the Mac App Store without losing
the app lists, live watts and temperatures.

## Energy

- Panel closed: one reading every 5 seconds, or 3 or 10 if set so.
- Panel open: every 2 seconds. Per-app usage only while a list is showing.
- Display asleep: nothing runs. Low Power Mode: half as often.

With the panel closed it used 0.3 to 0.6% of one core on an M5 MacBook Air.

## Code

| Folder | What it does |
| --- | --- |
| `App` | Creates the parts and connects them |
| `Metrics` | Takes the readings (`SystemSampler`), decides when (`MetricsStore`) |
| `MenuBar` | The menu bar item and the keyboard shortcut |
| `Panel` | The panel: one sheet of glass with every metric (`Overview`) or one of them (`MetricDetail`) |
| `Settings` | The settings window and what it stores |

`./build.sh` builds `build/Underglass.app` and a zip of it. Private interfaces are kept to `HardwareSensors.swift` (watts, temperatures)
and `BackdropBlur` in `Glass.swift`; without them the readings disappear and the glass falls back to a system material.

## License

[MIT](LICENSE)
