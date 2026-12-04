# DropKit

Ultra-lightweight, 100% local native Swift macOS menu-bar file shelf & media converter. Zero external dependencies — built purely on Apple `ImageIO`, `PDFKit`, and `AVFoundation`.

## Features
- **Menu Bar File Shelf (`⌥⇧D`)**: Drag files directly onto the menu bar icon or drop zone, collect files across folders, and drag them out to any app.
- **One-Click Image Conversion**: Convert `HEIC / PNG / JPG / WebP / TIFF` → `JPG / PNG / HEIC`, resize to Full HD/2K/4K, and strip EXIF/GPS metadata automatically.
- **PDF Toolkit**: Merge multiple PDFs into one document, or combine images into a multi-page PDF.
- **Hardware Video Compression**: Compress `MOV / MP4` videos to 720p H.264 MP4 via VideoToolbox (`AVFoundation`).
- **Bilingual**: Turkish & English UI.

## Install
Download `DropKit-1.0.0-macos.dmg` from [Releases](https://github.com/tugayoktayokay/dropkit/releases), drag **DropKit.app** to `/Applications`.

Because open-source releases are ad-hoc signed (not notarized with a paid Apple Developer ID), if macOS Gatekeeper warns on first launch, run:
```bash
xattr -cr /Applications/DropKit.app
```

## Build from Source
```bash
swift test
./scripts/package_app.sh
```

## License
MIT © Tugay Oktay Okay
