# SnapLayer Video Editor — App Store Metadata

## Info.plist / Build Settings keys

Already wired into the Xcode target via `GENERATE_INFOPLIST_FILE` + keys:

| Key | Value |
| --- | --- |
| `NSPhotoLibraryUsageDescription` | SnapLayer needs access to pick videos and stickers from your library. |
| `NSPhotoLibraryAddUsageDescription` | SnapLayer saves your edited videos to Photos. |

If you prefer an explicit `Info.plist`, use:

```xml
<key>NSPhotoLibraryUsageDescription</key>
<string>SnapLayer needs access to pick videos and stickers from your library.</string>
<key>NSPhotoLibraryAddUsageDescription</key>
<string>SnapLayer saves your edited videos to Photos.</string>
```

## Privacy Nutrition Label (App Privacy)

Architecture is **100% on-device**. No analytics, accounts, or network upload of media.

| Question | Answer |
| --- | --- |
| Data Used to Track You | **No** |
| Data Linked to You | **None** |
| Data Not Linked to You | **None** |
| Privacy Manifest | `PrivacyInfo.xcprivacy` declares **Data Not Collected** + UserDefaults (`CA92.1`) for daily export credits |

**App Privacy → Data Collection:** select **Data Not Collected**.

Optional note for reviewers: export credits and Pro unlock state are stored locally in `UserDefaults`. Photos access is only for picking source media and saving the rendered MP4.

## App Store Description

**Subtitle (30 chars):** Private On-Device Video Edit

**Promotional text:** Edit videos with text, stickers, and cinematic filters — everything stays on your iPhone.

**Description:**

SnapLayer is a fast, private video editor that never uploads your clips. Import from Photos, layer text and stickers, apply instant Core Image filters, and export polished MP4s straight back to your Camera Roll — all on-device.

• 100% private — zero uploads, zero accounts  
• Instant filter engine (Noir, Chrome, Vintage, Warm, Vivid)  
• Drag, pinch, and rotate text & sticker overlays  
• Looping preview with timeline scrubbing  
• 3 free exports per day; unlock more or go Unlimited Pro  

Your videos never leave your device. SnapLayer was built for creators who want speed without surrendering privacy.

**Keywords:** video editor,overlay,text on video,stickers,filters,private,on device,mp4,reels,stories,no upload

**Category:** Photo & Video  
**Age Rating:** 4+  

## In-App Purchases (App Store Connect)

| Product ID | Type | Purpose |
| --- | --- | --- |
| `com.snaplayer.extra10exports` | Consumable | +10 export credits |
| `com.snaplayer.unlimited_pro` | Non-Consumable | Unlimited exports |

Local StoreKit config: `Configuration/Products.storekit` — attach it under the scheme’s **StoreKit Configuration** for sandbox testing.

## Hosted URLs

Publish with:

```bash
gh auth login -h github.com   # if token expired
chmod +x docs/publish.sh && ./docs/publish.sh
```

Expected Pages URLs:

- Privacy: https://harpreetsingh309.github.io/snaplayer-legal/privacy.html
- Support: https://harpreetsingh309.github.io/snaplayer-legal/support.html
- Marketing: https://harpreetsingh309.github.io/snaplayer-legal/

Copy/paste listing: `Configuration/AppStoreListing.txt`

## Submission checklist

- [x] Add a 1024×1024 App Icon in Assets (`AppIcon.appiconset`)
- [x] Wire StoreKit configuration (`Configuration/Products.storekit`)
- [x] Privacy keys + `PrivacyInfo.xcprivacy` (Data Not Collected)
- [x] Support contact via GitHub Issues (same pattern as What Comes Next)
- [x] `docs/publish.sh` ready for GitHub Pages
- [ ] Re-authenticate GitHub CLI (`gh auth login`) and run `./docs/publish.sh`
- [ ] Set your Development Team in Signing & Capabilities  
- [ ] Create public app repo (optional) so Issues URL resolves  
- [ ] Create IAP products in App Store Connect matching the IDs above  
- [ ] Verify Photos permission strings on device  
- [ ] Test export with overlays + each filter  
- [ ] Confirm Privacy Nutrition Label = Data Not Collected  
- [ ] Archive → Distribute App → App Store Connect  

