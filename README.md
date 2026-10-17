# The Cravey App for iOS

SwiftUI app that follows the Android app. There is no account, no cloud, and no network call. Jobs stay in the app's Documents folder, which the Files app shows as **On My iPhone → The Cravey App → FieldJobKit**.

`job.json` uses the same field names as the Android app, so a copied job folder can be read by either version.

## Open it

On a Mac with Xcode 16 or newer:

1. Open `ios/CraveyApp.xcodeproj`.
2. Select the CraveyApp target and set your Development Team.
3. Choose an iPhone running iOS 17 or newer, then Run.

The logic tests do not need a device:

```bash
cd ios/CraveyCore
swift test
```

## How the project is split

- `ios/CraveyCore` is a Swift package with the rules that do not need iOS: work-order names, `job.json`, folder layout, search, rename, zip, and the photo and video size limits.
- `ios/CraveyApp` is the SwiftUI app: screens, camera, Photos picker, share sheet, Files export, speech, and the two PDFs.

## What matches the Android app

- Start a job, search under the Start job button, newest jobs first, and hold a job for 3 seconds to delete it.
- Start job stays light until a work order number is typed.
- Photos are JPEG copies at a 1920 long edge, stepping from quality 83 down toward 60 until the file is about 2 MB or smaller.
- Videos are re-encoded with the system 1280 export. A video that is already that small is copied as-is. The library original is not changed, and a failed compress does not keep the full original.
- Work order PDF and re-write PDF use the same headings, including Part/Material, Issue/Problem, and Details/Measurements/Notes.
- Speak uses on-device speech recognition, so it does not need a network.
- The word legal at the bottom of the home screen opens the yard-sign photo.
