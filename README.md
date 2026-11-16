# The Cravey App for iOS

SwiftUI app that follows the Android app, version 1.22.0 (build 52). There is no account and no cloud. Job files stay on the phone. The planner and the mileage log are the only screens that use the network, and they never upload a job. Jobs stay in the app's Documents folder, which the Files app shows as **On My iPhone → The Cravey App → FieldJobKit**.

`job.json`, `checklist.json`, and `materials.json` use the same field names as the Android app, so a copied job folder can be read by either version.

## Open it in Xcode 16 or newer

On a Mac:

1. Open `CraveyApp.xcodeproj`.
2. Select the **CraveyApp** target, open **Signing & Capabilities**, and set your Development Team. Automatic signing is already on.
3. Choose an iPhone simulator or an iPhone running iOS 16 or newer. The target is iPhone only.
4. Press Run.

To put a build on a phone or TestFlight, use **Product → Archive**, then the Organizer. The bundle id is `com.fieldjobkit.app` and the version is 1.22.0 (build 52). Raise the build number for every new archive, the same way Android raises versionCode.

The logic tests do not need a device:

```bash
cd CraveyCore
swift test
```

The **iOS check** under the repo's Actions tab builds the app on a GitHub Mac, runs these tests, and starts the app in a simulator. It does not sign the app or send anything to Apple. Putting the app on a phone still happens from Xcode on a Mac.

## How the project is split

- `CraveyCore` is a Swift package with the rules that do not need iOS: work-order names, `job.json`, checklist and materials files, folder layout, search, rename, zip, page-number text, and the photo and video size limits.
- `CraveyApp` is the SwiftUI app: screens, camera, Photos picker, share sheet, Files export, on-device Speak, signature pads, and the PDFs.

Copies of the handoff and both app summaries are in `docs/`:

- [HANDOFF.md](docs/HANDOFF.md)
- [IOS_APP_SUMMARY.txt](docs/IOS_APP_SUMMARY.txt)
- [ANDROID_APP_SUMMARY.txt](docs/ANDROID_APP_SUMMARY.txt)

## What matches the Android app

- **Scan work order** on the Jobs page and **Scan customer info** on a job read a photo of the printed work order on the phone (Apple's Vision text reader). The job number is the last part of the Serial # without its letter: `CAV260GA26-72123A` is job `72123`. The rules are in `CraveyCore/Sources/CraveyCore/CustomerScan.swift` and match Android's `CustomerScan.kt`.
- **Navigate** looks the address up and checks it is in the typed City and state before a maps app opens (`TownCheck.swift`).
- **Text bubbles** on photos, **photo labels** (Before, After, Damage, Serial plate, saved in `job.json` as `photoLabels`), the camera that stays open for photos, and **Finish job**.
- A fresh start opens on the Jobs list.

- Start a job, search under the Start job button, newest jobs first, and hold a job for 3 seconds to delete it.
- Start job stays light until a work order number is typed.
- Photos are JPEG copies at a 1920 long edge, stepping from quality 83 down toward 60 until the file is about 2 MB or smaller.
- Every video is re-encoded. The long edge is 640 pixels with the aspect ratio kept, at 15 fps, H.264 High at about 975 kbps, and AAC at about 64 kbps, 48 kHz, stereo. HE-AAC is requested first. If that encoder refuses the clip, the app tries AAC-LC. The job file name ends in `_compressed`. The library original is not changed.
- Work order PDF and re-write PDF use the same headings, including Part/Material, Issue/Problem, and Details/Measurements/Notes. Page numbers read like **Page 1 of 3**.
- The materials list and special notes are printed only in `{work order}_Materials.pdf`.
- The checklist is printed only in `{work order}_Checklist.pdf`.
- Client and technician signatures are drawn on a pad that turns the phone sideways. They are saved as `client_signature.png` and `technician_signature.png`, printed at the end of the work order and rewrite PDFs, and also written to `{work order}_Signatures.pdf`.
- Speak uses on-device speech recognition.
- The word legal at the bottom of the home screen opens the yard-sign photo.
- Share folder zips the job. Checked files can be shared or deleted. Rename keeps the original extension. `job.json`, the checklist, the materials file, and the signature images cannot be deleted from the file list.
