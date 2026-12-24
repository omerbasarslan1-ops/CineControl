# CineControl v3.0 — Real-Camera-First Cinema Monitor (iOS 12.5.8–26)

## What's New in v3.0
- **Real Camera First (NO demo on launch):** Opens straight into **Canon EOS R8 Wi-Fi (PTP/IP port `15740`)**—identifying itself to the camera as **`CineControl iPhone`**, just like Canon's official Camera Connect app.
- **Dual Canon Wi-Fi Engines:**
  - **PTP/IP (port `15740`, default):** Works without CCAPI activation. Sends `OpenSession`, `SetRemoteMode`, `SetEventMode`, enables Live View output (`0xD1B0`), streams real JPEG viewfinder frames (`0x9153`), and toggles movie recording (`0xD1B8`).
  - **CCAPI (port `8080`):** Optional HTTP REST mode for CCAPI-activated Canon bodies with live battery polling.
- **Built for 30+ Minute Continuous Shoots:**
  - `isIdleTimerDisabled = true` keeps your iPad mini 2 / iPhone 13 screen awake.
  - Continuous keep-alive heartbeat + automatic reconnect if Wi-Fi blips.
  - On-screen thermal monitor (`TEMP OK` / `WARM` / `HOT!`).
- **Full-Screen Adaptable Layouts:**
  - Tap **`FULL`** (or single-tap the live view canvas) for edge-to-edge full-screen clean feed on both **4:3 iPad mini 2** and **iPhone 13 (iOS 26)**.
- **Pre-fixed for Xcode 16.4:** `USBCameraClient.swift` and the fast `curl` prebuilt XcodeGen GitHub Actions workflow are already baked in.
