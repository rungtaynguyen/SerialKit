# SerialKit

**A lightweight, native macOS Serial Terminal & Telemetry Monitor built with SwiftUI, IOKit, and non-blocking POSIX I/O — zero third-party dependencies.**

![Platform](https://img.shields.io/badge/platform-macOS%2013%2B-000000?logo=apple)
![Architecture](https://img.shields.io/badge/arch-Apple%20Silicon%20%7C%20Intel-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)
![Dependencies](https://img.shields.io/badge/dependencies-zero-brightgreen)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

<!-- Add a screenshot of SerialKit running here:
![SerialKit Screenshot](docs/screenshots/monitor.png)
-->

---

## Why SerialKit?

Most cross-platform serial tools rely on Electron or heavyweight runtimes, or freeze on macOS when disconnecting active USB-Serial adapters. **SerialKit** is engineered specifically for macOS using native Apple frameworks (`SwiftUI`, `AppKit`, `IOKit`, `Darwin`) to provide instant startup, low memory overhead, and deadlock-free serial port lifecycle management for embedded development, UART debugging, and live telemetry inspection.

## Features

| Category | Capabilities |
|---|---|
| **Port Discovery** | Automatic USB & serial port enumeration via **IOKit** with chipset identification (Silicon Labs CP210x, WCH CH340/CH341, FTDI, Arduino / CDC-ACM, Bluetooth Serial) |
| **Serial Configuration** | Baud rates `1200` → `2,000,000`, Data Bits (`5/6/7/8`), Stop Bits (`1/1.5/2`), Parity (`None/Even/Odd/Mark/Space`), Flow Control (`None`, `RTS/CTS`, `XON/XOFF`) |
| **Live Monitor** | Real-time RX/TX/System log with timestamps, text search filter, direction filter chips, auto-scroll, and `ASCII` / `HEX` / `Both` display modes |
| **Sniffer Mode** | In-place overwrite table keyed by frame/message ID — ideal for monitoring live telemetry or periodic sensor/bus streams without scroll flooding |
| **Hex Dump Viewer** | Integrated raw byte viewer with configurable `8 / 16 / 32` bytes per row, hex offsets, RX/TX color coding, and ASCII sidebar |
| **Multi Quick Send & Macros** | Multiple persistent command slots (ASCII with `None`/`CR`/`LF`/`CR+LF` EOL, or raw HEX) plus editable one-click Macro cards saved in `UserDefaults` |
| **Raw & Text Logging** | **Realtime Save** (streams incoming raw bytes directly to a `.raw` file), **Save All Raw** dump, and formatted `.txt` session log export |
| **Hardware Signal Lines** | Interactive `DTR` / `RTS` output toggles and live `CTS` / `DSR` input status indicators |
| **Session Statistics** | Live RX/TX byte counters, packet counters, error count, and session uptime |

## Architecture & Engineering Highlights

- **Zero External Dependencies:** Built purely on Apple system frameworks (`SwiftUI`, `AppKit`, `Combine`, `IOKit`, `Darwin`).
- **Deadlock-Free Non-Blocking Serial Engine ([`SerialPortManager.swift`](SerialKit/Models/SerialPortManager.swift)):**
  - Keeps serial file descriptors in `O_NONBLOCK` mode for their entire lifetime (`VMIN = 0`, `VTIME = 0`), preventing kernel-level `read()`/`close()` deadlocks common with macOS `IOSerialBSDClient` drivers.
  - Uses `Darwin.poll()` paired with a non-blocking **self-pipe wakeup channel** so the background read thread idles at near-zero CPU and wakes up within microseconds on disconnect.
  - Serializes all hardware operations (`open`, `write`, `ioctl`, `tcflush`, `tcsetattr`, `TIOCNXCL`, `close`) onto a dedicated background `DispatchQueue` (`portQueue`) — the Main Thread never blocks on serial I/O.
  - Detects unexpected USB cable removal (`POLLHUP` / `POLLERR` / EOF) and cleans up gracefully on app termination.

### Project Structure

```text
SerialKit/
├── SerialKit.xcodeproj/
├── SerialKit/
│   ├── SerialKitApp.swift            # App entry point & window configuration
│   ├── Info.plist                    # Hardened Runtime & serial device entitlement
│   ├── Assets.xcassets/              # macOS AppIcon assets
│   ├── Models/
│   │   ├── Models.swift              # PortInfo, SerialMessage, SerialConfig, Macro, SerialStats
│   │   └── SerialPortManager.swift   # IOKit discovery & non-blocking POSIX serial engine
│   └── Views/
│       ├── ContentView.swift         # NavigationSplitView root, toolbar & connection badge
│       ├── SidebarView.swift         # Port picker, baud/advanced settings, DTR/RTS/CTS/DSR
│       ├── MonitorView.swift         # Message log, Sniffer mode, Hex Dump, Multi Send & Macros
│       ├── SendView.swift            # Extended composer with repeat timer & command history
│       └── OtherViews.swift          # PortScannerView & StatsView
├── LICENSE
└── README.md
```

## Getting Started

### Requirements
- **macOS 13.0 (Ventura)** or later (Apple Silicon & Intel supported)
- **Xcode 15+** (only required to build from source)

### Option 1: Download Prebuilt Universal App
1. Download `SerialKit-v1.1.0-macOS-Universal.zip` from the **Releases** page.
2. Unzip and move `SerialKit.app` into `/Applications`.
3. Because the release is not notarized with a paid Apple Developer ID, run once if Gatekeeper blocks first launch:
   ```bash
   xattr -cr /Applications/SerialKit.app
   ```

### Option 2: Build from Source (Xcode)
```bash
git clone https://github.com/<your-username>/SerialKit.git
cd SerialKit
open SerialKit.xcodeproj
```
Select your signing team under **Target → Signing & Capabilities → Team** (a free Personal Team works), then press **`Cmd + R`** to build and run.

### Build Universal Binary (`arm64` + `x86_64`) via CLI
```bash
xcodebuild -project SerialKit.xcodeproj \
  -scheme SerialKit \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  -derivedDataPath build \
  build
```

## USB-Serial Drivers (macOS)

If your USB-UART adapter does not appear in the port list, install the vendor VCP driver:

| Chipset | Driver |
|---|---|
| **CP2102 / CP2104** (Silicon Labs) | [Silicon Labs VCP Drivers](https://www.silabs.com/developers/usb-to-uart-bridge-vcp-drivers) |
| **CH340 / CH341** (WCH) | [WCH macOS Driver](https://www.wch-ic.com/downloads/CH341SER_MAC_ZIP.html) |
| **FTDI FT232** | [FTDI VCP Drivers](https://ftdichip.com/drivers/vcp-drivers/) |
| **Arduino / Native CDC-ACM** | Built into macOS (no driver required) |

## License

Released under the [MIT License](LICENSE).
# SerialKit
# SerialKit
# SerialKit
# SerialKit
# SerialKit
