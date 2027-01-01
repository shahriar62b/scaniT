<img src="design/logo/logo.png" width="96" alt="scaniT logo">

# scaniT

[![Downloads](https://img.shields.io/github/downloads/shahriar62b/scaniT/total)](https://github.com/shahriar62b/scaniT/releases/latest)

A free, offline document scanner for Android and Windows. Take a photo of a document or import an image, straighten and clean it up, and save it as a PDF or JPG.

No account, ads, watermark, page limit or cloud upload. Your scans stay on your device.

## Install

Download it from **[shahriar62b.github.io/scaniT](https://shahriar62b.github.io/scaniT/)**, or from the [releases page](https://github.com/shahriar62b/scaniT/releases/latest):

- **Android 7 or newer:** open the `.apk` file on your phone and allow installing from your browser when asked. The `android.apk` file works on every phone; `arm64` (most phones) and `arm32` (older and low-cost phones) are smaller
- **Windows 10 or 11:** run `windows-setup.exe`. It is not signed with a paid certificate, so Windows may warn you: choose **More info**, then **Run anyway**
- **iPhone:** not available yet. A web version is planned

scaniT tells you when a new version is out, shows what changed, and installs it if you agree.

> **Status: version 1 is released and tested on Android and Windows.** The code can also target iOS, macOS and Linux, but those have not been built or tested. The [roadmap](#roadmap) shows what is done.

## Why

Most scanner apps put basic features behind a subscription, stamp a watermark on exports, or upload documents to a server. scaniT does the same job locally, with every feature unlocked.

## Features

### Version 1

- **Capture:** scan with the phone camera, or import JPG and PNG files
- **Edge detection:** find the page corners automatically, with draggable handles to correct them
- **Perspective correction:** turn an angled photo into a flat, rectangular page
- **Filters:** original, enhanced color, grayscale, and black and white with shadow removal
- **Multi-page documents:** add, reorder, rotate, retake and delete pages
- **Scan types:** a single page, a book or several pages in one document, or an ID card with front and back on one page
- **PDF export:** A4, Letter or fit-to-image, with a choice of quality
- **JPG export:** one image per page, or one per sheet for ID cards
- **Library:** name, search, rename and delete saved documents
- **Share and print:** send PDFs or JPGs to WhatsApp, Messenger, Drive or any other app through the system share sheet, or print them
- **Camera help:** tap to focus, and a warning when a photo looks blurry
- **App lock:** optional, using the device's fingerprint, face or PIN. scaniT locks after a minute away
- **Small footprint:** temporary files are removed automatically, and the settings show how much space scaniT uses. New photos can be stored smaller
- **Updates:** a quiet notice in the app when a new version is out, with its changelog

### Later

- A web version (PWA) for iPhone
- OCR in English and Bangla, with searchable PDFs
- Merge and split PDFs
- Signatures and annotations
- Password-protected PDFs
- Backup and restore to a folder you choose

## Platform support

| Platform | Camera scan | Import images | Export PDF |
|---|---|---|---|
| Android | Yes | Yes | Yes |
| iOS | Untested | Untested | Untested |
| Windows | Later (webcam) | Yes | Yes |
| macOS | Later (webcam) | Untested | Untested |
| Linux | Not planned | Untested | Untested (no share) |

On desktop, the main workflow is importing photos.

| Shortcut (Cmd on macOS) | Action |
|---|---|
| Ctrl+O | Import images |
| Ctrl+F | Search the library |
| Ctrl+E or Ctrl+P | Export or print the open document |
| Ctrl+S | Save the page being edited |
| Esc | Go back |

## How it works

```text
Camera or image file
        |
Detect page corners  ->  adjust by hand if needed
        |
Correct perspective
        |
Apply filter
        |
Arrange pages
        |
Export PDF or JPG  ->  save, share or print
```

Corner detection uses standard image processing, so it needs no AI service or internet connection:

1. Shrink a copy of the image for speed, convert it to grayscale and blur it.
2. Find edges with Canny, then find contours.
3. Pick the largest four-sided contour as the page.
4. If none is found, use the full image and let the user set the corners.
5. Warp the full-resolution original using the final corners.

The original photo is always kept, so crops and filters can be changed later without losing quality.

## Tech stack

| Purpose | Choice |
|---|---|
| App framework | [Flutter](https://flutter.dev) (Dart) |
| Camera | `camera` |
| Image import | `file_picker` |
| Image processing | OpenCV through `opencv_dart` |
| PDF creation | `pdf` |
| Printing | `printing` |
| Sharing | `share_plus` |
| Saving JPGs to the phone gallery | `gal` |
| App lock | `local_auth` |
| Local database | SQLite through `drift` |
| State management | `flutter_riverpod` |
| OCR (later) | Tesseract, which has English and Bangla language data |

Check each package's current platform support and license on [pub.dev](https://pub.dev) before adding it.

## Getting started

### Requirements

- Flutter SDK, stable channel
- Android: Android Studio with the Android SDK, plus Command-line Tools, NDK and CMake (3.31.6 works) from SDK Manager > SDK Tools
- iOS and macOS: a Mac with Xcode
- Windows: Visual Studio with the "Desktop development with C++" workload, and Developer Mode turned on (`start ms-settings:developers`), which Flutter needs for plugins
- Linux: `clang`, `cmake`, `ninja-build`, `pkg-config` and `libgtk-3-dev`

Run `flutter doctor` to check your setup.

### Run

```bash
flutter pub get
flutter devices
flutter run -d <device-id>
```

### Build

```bash
flutter build apk --release --target-platform android-arm,android-arm64   # Android phones
flutter build ipa --release       # iOS, on a Mac with signing set up
flutter build windows --release   # on Windows
flutter build macos --release     # on macOS
flutter build linux --release     # on Linux
```

To install on your own Android phone, copy over `build/app/outputs/flutter-apk/app-release.apk` and open it. No Play Store account is needed. An APK you build yourself has a different signing key from the official one, so uninstall the official app first. That deletes its scans, so export them before.

## Project structure

The code still uses the project's first name, `localscan`, for the Dart package and the app ID `com.shahriar.localscan`. Changing the app ID would make phones treat updates as a different app.

```text
lib/
├── main.dart
├── app/                  # theme, providers, dialogs, shortcuts
├── features/
│   ├── capture/          # camera and image import
│   ├── editor/           # corners, crop, filters, rotation
│   ├── document/         # page list and reordering
│   ├── library/          # saved documents and search
│   ├── export/           # PDF, JPG, share, print
│   ├── lock/             # app lock screen
│   ├── settings/         # settings screen
│   └── update/           # update banner and changelog
├── services/
│   ├── app_lock.dart
│   ├── card_layout.dart
│   ├── image_processor.dart
│   ├── export_service.dart
│   ├── storage_manager.dart
│   ├── storage_service.dart
│   └── updater.dart
└── data/                 # database and models
test/                     # unit and widget tests
integration_test/         # end-to-end test
tool/                     # Windows installer and release script
design/logo/              # logo, and the script that draws every icon
docs/                     # download page, served by GitHub Pages
```

Run image processing in a background isolate so the interface stays responsive.

After changing the tables in `lib/data/database.dart`, run `dart run build_runner build`.

## Storage

Files live in the app's private data folder. The database holds only names, page order, corner positions and filter settings.

```text
documents/
└── <document-id>/
    ├── originals/        # untouched photos
    ├── processed/        # cropped and filtered pages
    └── exports/          # generated PDFs and JPGs, removed after a day
```

Uninstalling the app can delete this folder, so export anything important first.

## Privacy

- No analytics, tracking, accounts or servers
- Camera permission is used only for scanning
- The internet is used only to look for new versions on GitHub, once a day, and to download one if you agree. It sends nothing about you or your documents, and you can turn it off in the settings
- Documents leave the device only when you share or export them

Scans are not encrypted by the app in version 1. The app lock keeps people out of the app but does not encrypt the files. They rely on your device's own lock and encryption.

## Roadmap

- [x] **1. Basic PDF:** import images, reorder them, export a PDF
- [x] **2. Scanning:** camera capture, corner detection, perspective correction
- [x] **3. Clean-up:** filters, rotation, shadow removal
- [x] **4. Library:** saved documents, search, rename, share, print
- [ ] **5. Desktop:** drag and drop, keyboard shortcuts and a Windows installer are done; macOS and Linux packages are not
- [ ] **6. OCR:** English and Bangla text, searchable PDFs
- [ ] **7. Extras:** merge and split, signatures, backup (app lock is done)
- [ ] **8. iPhone:** a web version (PWA) that runs in the browser

## Releasing

The steps are at the top of [tool/release.ps1](tool/release.ps1). The script needs the signing key, which is not in this repository.

## Testing

```bash
flutter analyze
flutter test
flutter test integration_test -d windows   # drives the real app
```

Keep a set of sample photos for corner detection: good light, low light, shadows, a white page on a white table, crumpled paper and receipts.

## Contributing

Open an issue before starting a large change. Keep pull requests small, and do not add dependencies that send data off the device.

## License

Free and open source under the [MIT License](LICENSE).
