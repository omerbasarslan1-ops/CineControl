# CineControl v5.0 — Pro Multi-Brand Cinema Monitor (iOS 12.5.8 – iOS 26)

A real-camera-first field monitor and remote control app for **Canon**, **Sony**, **Fujifilm**, and **Panasonic** cameras. Designed to run cleanly on both older **iPad mini 2 (iOS 12.5.8, 4:3)** and modern **iPhone 13+ (iOS 17–26, widescreen)**.

## What's New in v5.0
- **Custom App Icon & Splash Reveal:** Bundled all 18 iOS AppIcon sizes (`Assets.xcassets/AppIcon.appiconset`) plus a spring-animated cinema logo reveal on launch.
- **Slick Animations & Haptics:** Spring press/release feedback on every pill button, GPU-accelerated `CABasicAnimation` breathing tally/status pulses, cross-dissolve HUD updates, shutter flash on still grabs, and non-blocking slide-down toast banners (no more popups blocking your live feed).
- **Tap-to-Focus Reticle:** Tap anywhere on the live feed (or tap `AF`) for a cyan-to-green spring focus-lock box that triggers camera AF.
- **Preview Looks / LUTs (`LOOK`):** Real-time background `CoreImage` look preview (`OFF` / `709` / `B&W` / `TEAL` / `WARM`) for flat Log footage (C-Log3, S-Log3, F-Log2, V-Log) without affecting the recorded file.
- **Virtual Horizon Level (`LVL`):** Accelerometer-based roll indicator that turns green within ±1.2° (auto-stops when off to save battery).
- **Focus Check Loupe (`MAG`):** Instant `1.0x -> 2.0x -> 4.0x` zoom toggle for manual focus.
- **Digital Frame Grab (`SNAP`):** Captures the current monitor frame directly to Photos (with a white shutter flash) or opens the Share sheet if Photos permission isn't granted.
- **Circle Takes & Clip Markers (`★`):** Star good takes and drop timestamped markers while recording. Take logs now **persist across app restarts** and export with stars + markers to CSV.
- **Shutter Angle Helper & Live Diagnostics:** Displays approximate shutter angle (e.g. `1/50 (173°)`) right on the shutter pill and live stream `FPS` + resolution in the top bar.
- **30+ Minute Stability:** Memory-warning handler flushes cached overlays automatically (critical for 1 GB RAM devices like iPad mini 2), `isIdleTimerDisabled` keeps the screen awake, `SO_NOSIGPIPE` + `NSLock` harden sockets, and auto-reconnect keeps shoots alive.

---

## Device Compatibility Matrix

| Feature | iPad mini 2 (iOS 12.5.8) | iPhone 13 / Modern iPhone (iOS 17–26) |
|---|---|---|
| Wi-Fi Live View & Control (PTP/IP, CCAPI, Sony, Fuji, LUMIX) | YES | YES |
| Bluetooth LE Record Trigger | YES | YES |
| USB PTP Camera Control (`ImageCaptureCore`) | NO (iOS 13+) | YES |
| HDMI-to-USB-C UVC Capture Card (`AVFoundation .external`) | NO (iOS 17+) | YES (best live video) |
| Scopes, Zebras, False Color, Peaking, Looks, Level, SNAP | YES | YES |

---

## How to Connect Your Camera

### 1. Wi-Fi (Best for iPad mini 2 & Wireless Monitoring)

#### Canon EOS R8 (Recommended: PTP/IP — No CCAPI Activation Needed)
1. On the **Canon EOS R8**, open **Menu → Wi-Fi/Bluetooth connection → Connect to smartphone (tablet)**.
2. Choose **Add a device to connect to** → switch to **Wi-Fi** (Camera Access Point mode).
3. On your iPhone or iPad, open **Settings → Wi-Fi** and join the camera's Wi-Fi network (password shown on the camera LCD).
4. Open **CineControl → CONFIG**:
   - **Brand:** `Canon`
   - **Protocol:** `PTP/IP (15740)`
   - **Host:** `192.168.1.2` (or check the IP shown on your camera LCD)
   - **Port:** `15740`
5. Tap **Apply**. The camera recognizes CineControl as **`CineControl iPhone`** and starts streaming live view.
   - *Optional:* If you have Canon **CCAPI** activated, switch Protocol to `CCAPI (8080)` and port `8080`.

#### Sony Alpha / FX / ZV
1. On the camera, enable **Ctrl w/ Smartphone** (Wi-Fi AP mode).
2. Join the camera's Wi-Fi on your iPhone/iPad.
3. In **CineControl → CONFIG**, select **Sony**, host `192.168.122.1`, port `8080`, then tap **Apply**.

#### Fujifilm X / GFX
1. Turn on **Wireless Communication / Remote** on the camera.
2. Join the camera's Wi-Fi AP.
3. In **CineControl → CONFIG**, select **Fujifilm**, host `192.168.0.1`, port `55740`, then tap **Apply**.

#### Panasonic LUMIX GH / S
1. Enable **Wi-Fi Function → New Connection → Remote Shooting & View**.
2. Join the LUMIX Wi-Fi network.
3. In **CineControl → CONFIG**, select **Panasonic**, host `192.168.54.1`, port `80`, then tap **Apply**.

---

### 2. USB-C / HDMI-to-USB-C Capture Card (Lowest Latency, iPhone / USB-C iPad)

#### Option A — HDMI-to-USB-C UVC Capture Card (Recommended on iOS 17–26)
1. Plug a **Micro-HDMI / HDMI cable** from your camera into a **UVC HDMI-to-USB-C capture card** (like Cam Link or an inexpensive MS2109/MS2130 stick).
2. Plug the USB-C end into your iPhone/iPad (on Lightning iPhones like iPhone 13, use an **Apple Lightning to USB 3 Camera Adapter** with power).
3. On your camera, enable **Clean HDMI Output** (turn off LCD overlays on HDMI).
4. In **CineControl**, tap the **`USB-C`** button in the top bar (or pick `USB` in **CONFIG**).
5. Grant Camera permission if prompted — the clean live video feed starts automatically.

#### Option B — Direct USB Data Cable (PTP over USB, iOS 13–26)
1. Connect your camera straight to your iPhone/iPad with a **USB-C data cable** (or Lightning-to-USB 3 adapter for iPhone 13).
2. Turn the camera ON in **Video / Shooting** mode (not File Transfer/MTP if your camera asks).
3. Tap **`USB-C`** in CineControl's top bar and accept any trust/access prompt.
   - *Note:* Apple's `ImageCaptureCore` only exposes response packets for some Canon PTP commands rather than full bulk video streams. For silky 30–60fps wired video, Option A (HDMI-to-USB-C UVC capture card) is strongly recommended.

---

### 3. Bluetooth LE (Ultra-Low-Power Remote Record Trigger)
*Bluetooth LE does **not** carry video — use it when you just want a reliable wireless Start/Stop trigger that won't drain your camera battery.*
1. On your camera, go to **Bluetooth Settings → Pairing**.
2. In **CineControl → CONFIG**, select your **Brand** and set **Mode** to **`BLE`**, then tap **Apply**.
3. Keep your iPhone/iPad close to the camera during discovery; accept the pairing prompt when it appears.
4. Use the red **REC** button in CineControl to start and stop recording remotely.

---

## Building the `.ipa` on GitHub Actions & Sideloading
1. Upload/replace the files in your **`CineControl`** GitHub repository (`main` branch). Keep `.github/workflows/cinecontrol-ipa.yml` intact.
2. Open the **Actions** tab and wait for the latest run to turn **green**.
3. Download **`CineControl-unsigned-ipa`** under **Artifacts**, unzip it, and drag the `.ipa` into **Sideloadly**.
4. Enter your Apple ID, hit **Start**, then on your iPhone/iPad go to **Settings → General → VPN & Device Management** and **Trust** your developer certificate.

---

## Troubleshooting Tips
- **Can't connect over Wi-Fi on iOS 14+:** Check **iOS Settings → CineControl → Local Network** is **ON**. Also turn off **Cellular Data** or **Low Data Mode** briefly if iOS tries to route `192.168.1.2` over 4G/5G.
- **No live feed on USB-C:** Check **iOS Settings → CineControl → Camera** is **ON**. Some cheap charging-only USB cables lack data lines — use a real USB data cable.
- **App closes after 7 days (Free Apple ID):** Normal Apple sideloading limit — re-run Sideloadly or enable Wi-Fi auto-refresh inside Sideloadly.
- **iPad mini 2 gets warm on long shoots:** Turn off `F.COLOR` or `PEAK` when you aren't checking exposure/focus, and lower screen brightness to ~60% for effortless 30+ minute runs.
