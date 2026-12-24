# DeskPulse

[![CI](https://github.com/maksimslatov/DeskPulse/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/maksimslatov/DeskPulse/actions/workflows/ci.yml)

A tiny native macOS desktop panel and task manager, written in Objective-C with AppKit and no third-party dependencies.

![macOS](https://img.shields.io/badge/macOS-12%2B-black)
![Objective-C](https://img.shields.io/badge/Objective--C-AppKit-blue)
![License](https://img.shields.io/badge/license-MIT-green)

## Features

- **Desktop widget**: CPU load, RAM usage and storage usage in a compact translucent panel.
- **Edit mode**: right-click the widget and choose **Edit...** to drag it anywhere. The widget stays inside the visible desktop area and avoids overlapping macOS desktop widgets. Press **Esc** or right-click and choose **Done** to finish.
- **Task Manager**: a native window with **Processes** and **Quit Apps** tabs.
- **All running apps**: includes foreground apps, background/menu-bar apps and helpers such as AeroSpace, Karabiner, Raycast and BetterDisplay, plus processes using 150 MB or more.
- **Status labels**: **Protected** marks processes that cannot be quit safely; **Risky** marks closable Apple/macOS system processes that ask for confirmation before quitting.
- **Sorting**: click **RAM** or **CPU** to sort.
- **Languages**: English by default, Turkish available. Switch from the widget's right-click menu: **Language -> English / Türkçe**.
- **No telemetry**, no network access, no external dependencies.

## Requirements

- macOS 12 or later
- Xcode Command Line Tools (`xcode-select --install`)

## Build and install

```sh
git clone https://github.com/maksimslatov/DeskPulse.git
cd DeskPulse
./build.sh
```

The script builds the app, ad-hoc codesigns it and installs it to `~/Applications/DeskPulse.app`, then launches it. DeskPulse runs as a menu-bar-less accessory app, so it does not appear in the Dock or Cmd+Tab.

To run a rebuild while the old copy is open, the build script quits the running instance first.

## Usage

- Right-click the desktop widget:
  - **Task Manager**: open the process list.
  - **Edit... / Done**: enter or leave edit mode.
  - **Language**: switch between English and Turkish.
  - **Quit DeskPulse**: exit.
- In **Quit Apps**, check one or more rows and press **Quit Selected**. Protected rows cannot be checked. Selected macOS system processes trigger a confirmation alert.
- The process list refreshes every 2 seconds. CPU values may briefly show `—` on the first sample.

### Safety limits

DeskPulse only sends `SIGTERM` (or asks regular apps to terminate gracefully) and only for processes owned by the current user whose executable is under `/Applications`, `/System/Applications` or the user's home directory. It re-checks the process path, start time and memory before quitting to avoid PID reuse. Everything else is shown as **Protected**.

## Project layout

| File | Purpose |
| --- | --- |
| `panel.m` | Desktop widget, edit mode, collision avoidance and context menu. |
| `manager.h` | Task Manager window, process sampling, safety checks and quit logic. |
| `Localization.h` | English/Turkish strings and language selection. |
| `test.m` | Smoke test for process collection, sorting and the close-app list. |
| `build.sh` | Builds, signs and installs `~/Applications/DeskPulse.app`. |
| `.github/workflows/ci.yml` | Builds and runs the test suite on macOS. |

## Test

```sh
clang -fobjc-arc -framework Cocoa test.m -o test
./test
```

## License

MIT. See [LICENSE](LICENSE).
