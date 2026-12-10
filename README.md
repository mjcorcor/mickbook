# Mickbook

A native macOS photo app (Swift, SwiftUI, Core Image) for one-tap colour styles.
It needs macOS 14 Sonoma or later and runs natively on both Apple silicon and Intel Macs.

## Make the app and the .dmg

1. If you've never installed Apple's developer tools, open Terminal and run `xcode-select --install`. This is a free download of about 1 GB, and you only do it once.
2. In Terminal, drag this folder's `build.sh` into the window and press Return. The build takes about a minute.
3. Open `build/Mickbook.dmg` and drag Mickbook into Applications.

To change the code, open `Package.swift` in Xcode and press Run.

## What's inside

- `Sources/Mickbook/Styles.swift`: the 38 looks and the colour maths that bakes each one into a 33³ colour cube, plus .cube import and export
- `Sources/Mickbook/Renderer.swift`: the Core Image pipeline (structure, sharpen, exposure, cube with strength, vignette, grain), photo loading, and full-resolution export that keeps metadata
- `Sources/Mickbook/Model.swift`: app state, background rendering, LUT storage (`~/Library/Application Support/Mickbook/LUTs`), and export
- `Sources/Mickbook/Views.swift`: the window, styles inspector, adjustments, filmstrip, export sheet, and Share
- `Sources/Mickbook/MickbookApp.swift`: the app, its menus and keyboard shortcuts
