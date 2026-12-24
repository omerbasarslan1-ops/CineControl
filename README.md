# CineControl v2.0 (Canon, Sony, Fujifilm, Panasonic — iOS 12.5.8 to iOS 26)

A multi-brand UIKit cinema camera monitor modeled after **Ultimate Camera Control**, built from a single codebase that runs on **iPad mini 2 (iOS 12.5.8)** all the way through **iPhone 13 (iOS 26)**.

## Compatibility Matrix

| Brand | Wi-Fi Protocol | Default IP:Port | USB (iOS 13–26) | Bluetooth LE (iOS 12–26) |
|---|---|---|---|---|
| **Canon** (EOS R8/R5/R6/R50) | CCAPI HTTP REST | `192.168.1.2:8080` | `ImageCaptureCore` PTP | Discovery & Trigger |
| **Sony** (Alpha/FX/ZV) | Camera Remote JSON-RPC | `192.168.122.1:8080` | `ImageCaptureCore` PTP | Discovery & Trigger |
| **Fujifilm** (X/GFX) | PTP/IP TCP Socket | `192.168.0.1:55740` | `ImageCaptureCore` PTP | Discovery & Trigger |
| **Panasonic** (LUMIX GH/S) | `cam.cgi` HTTP | `192.168.54.1:80` | `ImageCaptureCore` PTP | Discovery & Trigger |

*Note: On iPad mini 2 (**iOS 12.5.8**), Apple's `ImageCaptureCore` USB camera APIs do not exist (introduced in iOS 13.0). Use **Wi-Fi** or **Bluetooth (BLE)** on iOS 12.5.8, and **Wi-Fi, USB, or BLE** on iPhone 13 (iOS 26).*

## Pro Features Included
- **Cinema Scopes:** Zebra stripes (70–100% IRE), **False Color** IRE exposure heat map, Focus Peaking (**Green / Red / Cyan**), **Luma Waveform**, **RGB Parade**, and Histogram.
- **Framing & Optics:** Aspect guides (`16:9`, `2.39:1`, `4:3`, `9:16`, `3x3`), 90%/80% Safe Areas + Center Crosshair, **Anamorphic De-squeeze** (`1.0x–2.0x`), H/V Flip, and Pinch-to-Zoom (1x–4x, double-tap reset).
- **HUD & Workflow:** Brand-colored HUD badge, stereo audio meters, **FPS / Shutter / Iris / ISO / WB** pills, **Confirm Before Stop**, persistent settings (`UserDefaults`), and **Camera Report / Take Logger** with **CSV export**.
- **Built-in Demo Feed:** Animated brand-tagged test chart with color bars, skin-tone patch, and moving highlights so every scope works immediately before pairing a camera.

## Building the `.ipa` on GitHub Actions
The workflow defaults to **`macos-15-intel`** to avoid GitHub's `macos-15` arm64 runner capacity timeouts, and still compiles the exact `arm64` `.ipa` for both iPad mini 2 and iPhone 13.
1. Upload the unzipped contents of `CineControl` to your GitHub repo (`project.yml`, `README.md`, `CineControl/` folder, and `.github/workflows/build-ipa.yml`).
2. Open the **Actions** tab → **Build Unsigned IPA** → wait for the green checkmark.
3. Download **`CineControl-unsigned-ipa`**, unzip it, and drag `CineControl-unsigned.ipa` into **Sideloadly**.
