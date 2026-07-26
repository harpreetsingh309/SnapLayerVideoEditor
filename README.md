# SnapLayer Video Editor

SwiftUI iOS 17+ video editor with on-device text/sticker overlays, Core Image filters, daily export credits, and StoreKit 2 paywall.

## Open in Xcode

```bash
open /Users/harpreetsingh/Desktop/SnapLayerVideoEditor/SnapLayerVideoEditor.xcodeproj
```

Also open the same folder in Cursor for continued edits.

## Publish legal pages (required for App Store Connect)

Your GitHub CLI token may be expired. Re-auth, then publish:

```bash
gh auth login -h github.com
chmod +x docs/publish.sh && ./docs/publish.sh
```

Pages URLs (after publish):

- https://harpreetsingh309.github.io/snaplayer-legal/privacy.html
- https://harpreetsingh309.github.io/snaplayer-legal/support.html

Listing copy: `Configuration/AppStoreListing.txt`

## Features

- Import videos via PhotosPicker  
- Custom AVPlayer with play/pause, scrubber, and loop  
- Interactive overlay canvas (drag / pinch / rotate)  
- Real-time Core Image filters  
- Burn-in export to Photos (filter + overlays)  
- 3 daily free exports + StoreKit upgrades  

## Structure

```
SnapLayerVideoEditor/
├── App/SnapLayerVideoEditorApp.swift
├── App/AppLegal.swift
├── Models/OverlayItem.swift
├── Managers/
│   ├── CreditManager.swift
│   ├── VideoPickerManager.swift
│   ├── FilterManager.swift
│   ├── ExportManager.swift
│   └── StoreKitEntitlementSync.swift
├── Views/
│   ├── MainEditorView.swift
│   ├── VideoPlayerView.swift
│   ├── OverlayCanvasView.swift
│   └── PaywallSheet.swift
└── PrivacyInfo.xcprivacy
```

## Requirements

- Xcode 15+ (tested with Xcode 26)
- iOS 17.0 deployment target
- Apple Developer team for device/TestFlight builds
