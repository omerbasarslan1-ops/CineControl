# CineControl v4.0 — Real-Camera Cinema Monitor (iOS 12.5.8–26)

## What's New in v4.0
- **Real USB-C / UVC Live View Receiver (`USBCameraClient.swift`):**
  - **iOS 17–26:** Automatically detects external **UVC / HDMI-to-USB-C capture cards** (`AVCaptureDevice.DeviceType.external`) and feeds real live video straight into Zebra, False Color, Peaking, Waveform, RGB Parade, and Histogram scopes.
  - **iOS 13–26:** Canon EOS **PTP-over-USB** live view session (`0x9114` / `0x9115` / `0xD1B0` / `0x9153`), real movie record (`0xD1B8`), and real AF half-press (`0x9128`/`0x9129`).
  - **One-tap `USB-C` / `WI-FI` button** in the top bar.
- **Real Sony Live View Stream Decoder (`SonyAPIClient.swift`):** Binary Sony header parser (`0xFF 0x01` + 128-byte payload header) + AF half-press.
- **Canon Bug Fixes & Reliability:**
  - `SO_NOSIGPIPE` added to all POSIX sockets so Wi-Fi blips never crash the app during 30+ minute shoots.
  - Fixed `setEOSProperty` packet draining on Canon EOS PTP/IP (`15740`).
  - Added CCAPI storage/card remaining polling + real AF half-press trigger.
- **Pro Monitor Upgrades:** Real **`AF`** button on the rail, pulsing red tally dot in **`FULL`** screen mode, and version bumped to `4.0.0`.
