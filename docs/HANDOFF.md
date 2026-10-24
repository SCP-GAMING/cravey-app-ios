# Handoff

The Cravey App is a local Android app for field technicians. Current build is **1.14.0** (`versionCode` 44). Install `dist/FieldJobKit.apk` over the copy already on the phone. Every build is signed with `signing/debug.keystore` (alias `androiddebugkey`, password `android`). Do not replace that file. A new certificate makes Android refuse the update. Raise `versionCode` on every new APK or Android will refuse the install. 1.14.0 moves photos, videos, receipts, and PDFs to another job on this phone, and copies files to the phone with MediaStore or a folder the technician picks. Originals in the job stay put when saving to the phone. Nothing is uploaded. 1.13.0 makes the planner one scrolling page, adds a weekly schedule PDF, and lets a pin's number, address, and exact spot be edited. 1.12.0 adds an Equipment screen on each job and an equipment PDF, and adds Share and Print to every saved-PDF dialog and to each PDF row. 1.11.0 imports a job zip into an Imported archive and does not change the job until items are moved. Share folder leaves that folder out of the zip. 1.10.0 stores vendor, amount, category, date, and note for each receipt photo in `receipts.json`, with job totals, an all-jobs monthly total, and CSV or photo-zip export. 1.9.0 adds a job status (In progress, Completed, Needs return), searches the saved text inside each job, and builds a weekly materials PDF from the planner. 1.8.0 keeps PDF rows and boxes on one page, opens the planner map on Georgia, and replaces the job photo lists with a Gallery card and screen. 1.7.0 shows driving miles for each planner day (home, stops, and home) and keeps a mileage log on the phone, outside job folders and outside the Sunday reset. Logged miles are a driving route or a number entered by hand. 1.6.0 adds Navigate on the planner pin and chip menus, a customer phone field with dial and text, and optional photos with captions on the work order PDF. 1.5.0 keeps planner pins in step with job renames and deletes, and opens or starts a job from a pin. 1.4.2 draws a white Cravey logo directly on the navy top bar (72dp, or 40dp on the signature screen). 1.4.1 put the original logo on that bar with a white plate. 1.4.0 puts the saved home address on the planner map as a gold star, shows miles from home on each job, and adds a job-to-job distance checker. Distance lookups send coordinates only. 1.3.0 adds the weekly planner under the map and clears every pin and day assignment on Sunday at 12:00 AM local time. planner.json stays in the app's private files, so it is never in a Share folder zip. 1.2.0 added the Job planner map: a continental US map and red work-order pins. Internet is allowed only for map tiles, address lookup, and coordinate-only road distances. Job files are never uploaded. 1.1.0 adds Settings: light, dark, or match system (light stays the default), a home address stored only on the phone, and technician names that fill in a new job. Settings stay out of job.json, PDFs, stamps, and the share zip. 1.0.25 was a visual restyle only. 1.0.14 added an in-app photo viewer with annotation. That was removed. Photos open in another app again.

Package id stays `com.fieldjobkit.app`. The launcher name is **The Cravey App**. Job folders stay in `Documents/FieldJobKit` so existing jobs are not moved.

## What it does

Enter a work order, tap **Start job**, and the app creates `Photos`, `Videos`, `Receipts`, `PDFs`, `job.json`, and `.nomedia`. Gallery and camera media are copied and compressed. Originals on the phone are left alone. Two PDFs: a service report and a re-write sheet. The last job reopens on the next launch. No account and no cloud. `INTERNET` is used only by the Job planner, for map tiles and address lookup.

## Current home screen and paperwork

- **Start job** stays light until a work order number is typed, then it fills in. Do not force that button solid while the field is empty.
- Job details include **Customer address**, saved in `job.json` as `customerAddress`. The copy icon in that field copies the address. It prints on the PDFs as **Address**. Older job files without the field stay blank.
- Search and “Newest first. Hold a job for 3 seconds to rename or delete it.” sit under **Start job** and above **On this phone**. Hold a job, then **Rename** changes the work order number and the folder name. **Delete job** is still in that menu.
- **Receipts**, under Materials, stores compressed receipt photos in `Receipts`. Each one is stamped in the bottom right with the work order number and the job details (customer, city, date, technicians). Tap a row for vendor, amount, category, date, and note. Those details live in `receipts.json` (with a `.bak` copy). The home **Receipts** tile totals every job by month and exports a CSV or a renamed photo zip from the app cache.
- Photos and videos taken with the in-app camera get a small work order number in the bottom right. Gallery copies are compressed without that stamp.
- The word **legal** at the bottom of the home list is plain text. It opens the uploaded yard-sign photo (`legal_notice.jpg`). Back returns home.
- A gear on the home top bar opens **Settings**. **Light** is the default. **Dark** and **Match system** apply immediately and survive a restart. The signature pad stays white with dark ink, and PDFs stay white pages. Saved technician names fill Technician 1 and Technician 2 only when a new job is created. Editing them on a job does not change the saved names. The home address is a private preference for a later map feature. It is not geocoded and it is not written into the job.
- Rewrite form and rewrite PDF labels are **Part/Material**, **Issue/Problem**, and **Details/Measurements/Notes**.
- **Signatures** on the job screen collects a client signature, then a technician signature. They are saved as `client_signature.png` and `technician_signature.png` in the job folder and printed in a Signatures section on the work order and the rewrite PDF. Signing also writes `{folder}_Signatures.pdf`. Saving either of those PDFs refreshes that file when signatures are already saved.
- **Checklist** on the job screen opens a list for that job. Items are typed or dictated with Speak, checked, edited, or removed. Progress reads like “3 of 7 completed”. The list is `checklist.json` in the job folder, separate from `job.json`. **Save checklist PDF** writes `{folder}_Checklist.pdf` with the same header as the other sheets. That list is not printed on the work order, rewrite, materials, or signatures PDF.
- **Materials** sits directly under the Checklist button. Parts are typed or dictated, checked off when picked up, and special notes sit under the list. Both are saved in `materials.json`. **Save materials PDF** writes a PDF with the same logo, header, and work-order number as the other sheets. That list and those notes are not printed on the work order or the rewrite PDF.
- **Signatures** turn the phone to landscape and hide the bottom company line so the pad is as large as the screen allows. Leaving the page returns the phone to its normal orientation.
- Work-order PDF header puts **WORK ORDER** immediately left of the job number. The rewrite PDF title is **Re-write Sheet**. The closing line is exactly `Please approve revised scope and update Work order`.
- Saved PDFs do not change by themselves. Open the job and save the PDF again to pick up header or label changes.
- Both PDFs number every page at the bottom, such as **Page 1 of 3**. The count matches the pages in that save.
- Each photo, video, and PDF has **Delete**. Checked files can be deleted together from the bar at the bottom. The original on the phone is left alone. `job.json`, the checklist, and the signature files are not deleted this way.

## Key decisions

- Public `Documents/FieldJobKit` after the user chooses that folder once (`ACTION_OPEN_DOCUMENT_TREE`, persisted URI permission). A fresh install gets EACCES on files the previous install created; the folder choice is what opens them again. All-files access remains in the manifest for the same install. Otherwise jobs stay in app storage, where they were created.
- Signing key is `signing/debug.keystore`. Debug and release both use it so an update installs over the app already on the phone.
- Photos: long edge 1920, JPEG from quality 83 down to 60, target at most 2 MB. Videos (1.0.18 test profile): H.264 High, long edge 640 with aspect kept, 15 fps, about 975 kbps, yuv420p. Audio AAC about 64 kbps, 48 kHz, stereo, HE-AAC when the encoder allows it. Every video is re-encoded. The job file name ends in `_compressed`. Gallery originals stay on the phone. Camera photos and videos are stamped with the work order number after compression. Receipt photos use the same photo compression plus a job-detail stamp.
- Screen watermark alpha is 0.38. PDF watermark is stronger than the first faint version, with a solid logo on a white plate at the top left of each page.
- Bottom fine print on every screen: `Cravey Contractors LLC- Revised on 10/17/2026`.
- An earlier 1.0.10 made **Start job** always dark. That was reverted. 1.0.10 was rebuilt from the 1.0.9 behavior, keeping the light-until-typed button.

## Important files

- `app/src/main/java/com/fieldjobkit/app/ui/HomeScreen.kt` — start form, search, job list, legal link
- `app/src/main/java/com/fieldjobkit/app/ui/LegalScreen.kt` — yard-sign page
- `app/src/main/java/com/fieldjobkit/app/ui/PaperworkScreens.kt` — work order and rewrite forms, including Speak
- `app/src/main/java/com/fieldjobkit/app/ui/ChecklistScreen.kt` — per-job checklist, Speak, and progress
- `app/src/main/java/com/fieldjobkit/app/pdf/WorkOrderPdf.kt` and `RewritePdf.kt` — the two templates
- `app/src/main/java/com/fieldjobkit/app/data/JobRepository.kt` and `MediaCompressor.kt` — folders and compression
- `app/src/main/res/drawable-nodpi/logo_cravey.png` — watermark and PDF logo
- `app/src/main/res/drawable-nodpi/logo_white.png` — white top-bar logo, made by `tools/make_white_logo.py`
- `app/src/main/res/drawable-nodpi/legal_notice.jpg` — legal page image
- `dist/FieldJobKit.apk` — the file to install

Build: `export ANDROID_HOME="$HOME/android-sdk" ANDROID_SDK_ROOT="$HOME/android-sdk" && ./gradlew testDebugUnitTest assembleDebug`, then copy the debug APK to `dist/FieldJobKit.apk`.

## iOS

`ios/CraveyApp.xcodeproj` is a SwiftUI app for iOS 17, version 1.0.20 (build 23). `ios/CraveyCore` holds the shared rules (`job.json`, checklist, materials, folder names, search, rename, zip, the 640 / 15 fps / ~1 Mbps video targets). The app target has the screens, Photos picker, camera, share sheet, on-device Speak, checklist, materials, sideways signature pads, and the separate work order, rewrite, materials, checklist, and signatures PDFs. Jobs live in the app Documents folder at `FieldJobKit`, visible in Files as On My iPhone → The Cravey App → FieldJobKit. This environment cannot compile SwiftUI. Open the project in Xcode on a Mac, set a development team, and run it on an iPhone. See `ios/README.md`.

## Left to do

This environment has no phone, so the UI, camera, compression, speech, share sheet, and printed PDFs have not been checked on a device. The legal page is only the uploaded photo. There is no signed release build. Further PDF layout changes still need a fresh save of each PDF.
