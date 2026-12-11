# QR Reader (Tauri 2 + Rust + Tailwind 4)

Works on Windows, Linux, Android and iOS.
- Mobile: native scanner via `tauri-plugin-barcode-scanner` (windowed mode)
- Desktop: webview camera (`getUserMedia`) + `jsQR`
- All: scan from an image file, history, copy, open links

## Setup
```bash
yarn install
yarn tauri icon app-icon.png     # generates src-tauri/icons/*
yarn tauri dev                   # desktop

yarn tauri android init
yarn tauri android dev

yarn tauri ios init              # macOS + Xcode only
yarn tauri ios dev
```
After `ios init`, merge `src-tauri/Info.ios.plist` (it is picked up automatically by Tauri 2).

## Build
```bash
yarn tauri build                 # installers for the OS you are on
yarn tauri android build
yarn tauri ios build
```
Linux needs: `libwebkit2gtk-4.1-dev build-essential libssl-dev libayatana-appindicator3-dev librsvg2-dev`
(and GStreamer plugins for webcam support in WebKitGTK).
