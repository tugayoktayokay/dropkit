<p align="center">
  <img src="assets/hero.png" alt="DropKit — macOS Floating File Shelf & Universal Converter" width="100%" />
</p>

<p align="center">
  <a href="https://github.com/tugayoktayokay/dropkit/releases/latest">
    <img src="https://img.shields.io/github/v/release/tugayoktayokay/dropkit?style=for-the-badge&color=0ea5e9&label=Download" alt="Download Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-13%2B-1c1c1e?style=for-the-badge&logo=apple" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-Native-f05138?style=for-the-badge&logo=swift&logoColor=white" alt="Native Swift" />
  <img src="https://img.shields.io/badge/License-MIT-34c759?style=for-the-badge" alt="MIT License" />
</p>

# DropKit

**Ultra-lightweight, 100% local native Swift macOS floating file shelf & universal converter.**  
Drag files onto the menu bar or floating drop zone (`⌥⇧D`) to convert PDFs, Word documents, images, videos, and ZIP archives completely offline.

---

## Features

| Category | Capabilities | Engine (100% Local) |
| :--- | :--- | :--- |
| **Floating Shelf (`⌥⇧D`)** | Expanding drop zone on menu bar hover, drag-in & drag-out across apps | Native `NSPanel` + SwiftUI `.thickMaterial` |
| **PDF Toolkit** | `PDF → PNG / JPG` (2x Retina), `PDF → Word (DOCX)`, `PDF → TXT`, Compress, Split Pages, Merge PDFs | Apple `PDFKit` + `CoreGraphics` (+ LibreOffice if installed, native `textutil` fallback) |
| **Word & Documents** | `DOCX / DOC / RTF / ODT / HTML / TXT / MD → PDF`, plus `→ DOCX / TXT / HTML` | LibreOffice headless if available, zero-dependency macOS `AppKit` / `textutil` fallback |
| **Image Converter** | `HEIC / PNG / JPG / WebP / TIFF / GIF → JPG / PNG / HEIC / PDF`, Full HD/2K/4K resize, EXIF/GPS strip | Apple `ImageIO` + `PDFKit` |
| **Video & Archive** | Hardware-accelerated `720p H.264 MP4` compression, `→ M4A` audio extraction, one-click `→ ZIP` archive | Apple `AVFoundation` + `/usr/bin/ditto` |
| **Bilingual & Auto-Update** | Turkish & English UI, GitHub Releases update checker | Native Swift |

---

## Install

Download `DropKit-1.2.0-macos.dmg` from **[GitHub Releases](https://github.com/tugayoktayokay/dropkit/releases)** and drag **DropKit.app** to `/Applications`.

> **First launch (macOS Gatekeeper):** This free MIT open-source build is not notarized with a paid Apple Developer ID. If macOS warns on first launch, run once in Terminal:
> ```bash
> xattr -cr /Applications/DropKit.app
> ```

## Build from Source

```bash
git clone https://github.com/tugayoktayokay/dropkit.git
cd dropkit
swift test
./scripts/package_app.sh
```

## License

MIT © [Tugay Oktay Okay](https://github.com/tugayoktayokay)
