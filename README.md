# LocalScan

A free, offline document scanner for Android, iOS, Windows, macOS and Linux. Take a photo of a document or import an image, straighten and clean it up, and save it as a PDF.

No account, ads, watermark, page limit or cloud upload. Your scans stay on your device.

> **Status: planning / early development.** The features below describe the target app. The [roadmap](#roadmap) shows what is done.

## Why

Most scanner apps put basic features behind a subscription, stamp a watermark on exports, or upload documents to a server. LocalScan does the same job locally, with every feature unlocked.

## Features

### Version 1

- **Capture:** scan with the phone camera, or import JPG and PNG files
- **Edge detection:** find the page corners automatically, with draggable handles to correct them
- **Perspective correction:** turn an angled photo into a flat, rectangular page
- **Filters:** original, enhanced color, grayscale, and black and white with shadow removal
- **Multi-page documents:** add, reorder, rotate, retake and delete pages
- **PDF export:** A4, Letter or fit-to-image, with a choice of quality
- **Library:** name, search, rename and delete saved documents
- **Share and print:** use the system share sheet and print dialog

### Later

- OCR in English and Bangla, with searchable PDFs
- Merge and split PDFs
- Signatures and annotations
- App lock and password-protected PDFs
- Backup and restore to a folder you choose

## Platform support

| Platform | Camera scan | Import images | Export PDF |
|---|---|---|---|
| Android | Planned | Planned | Planned |
| iOS | Planned | Planned | Planned |
| Windows | Later (webcam) | Planned | Planned |
| macOS | Later (webcam) | Planned | Planned |
| Linux | Not planned | Planned | Planned |

On desktop, the main workflow is importing photos.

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
Export PDF  ->  save, share or print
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
| Local database | SQLite through `drift` |
| State management | `flutter_riverpod` |
| OCR (later) | Tesseract, which has English and Bangla language data |

Check each package's current platform support and license on [pub.dev](https://pub.dev) before adding it.

## Getting started

These steps apply once the Flutter project has been created in this repository.

### Requirements

- Flutter SDK, stable channel
- Android: Android Studio with the Android SDK
- iOS and macOS: a Mac with Xcode
- Windows: Visual Studio with the "Desktop development with C++" workload
- Linux: `clang`, `cmake`, `ninja-build`, `pkg-config` and `libgtk-3-dev`

Run `flutter doctor` to check your setup.

### Create the project (first time only)

```bash
flutter create --project-name localscan --platforms=android,ios,windows,macos,linux .
```

### Run

```bash
flutter pub get
flutter devices
flutter run -d <device-id>
```

### Build

```bash
flutter build apk --release       # Android
flutter build ipa --release       # iOS, on a Mac with signing set up
flutter build windows --release   # on Windows
flutter build macos --release     # on macOS
flutter build linux --release     # on Linux
```

To install on your own Android phone, copy over `build/app/outputs/flutter-apk/app-release.apk` and open it. No Play Store account is needed.

## Planned project structure

```text
lib/
├── main.dart
├── app/                  # theme, routing
├── features/
│   ├── capture/          # camera and image import
│   ├── editor/           # corners, crop, filters, rotation
│   ├── document/         # page list and reordering
│   ├── library/          # saved documents and search
│   └── export/           # PDF, share, print
├── services/
│   ├── image_processor.dart
│   ├── pdf_service.dart
│   └── storage_service.dart
└── data/                 # database and models
test/
```

Run image processing in a background isolate so the interface stays responsive.

## Storage

Files live in the app's private data folder. The database holds only names, page order, corner positions and filter settings.

```text
documents/
└── <document-id>/
    ├── originals/        # untouched photos
    ├── processed/        # cropped and filtered pages
    └── exports/          # generated PDFs
```

Uninstalling the app can delete this folder, so export anything important first.

## Privacy

- No analytics, tracking, accounts or servers
- Camera permission is used only for scanning
- Release builds should not request Android's `INTERNET` permission
- Documents leave the device only when you share or export them

Scans are not encrypted by the app in version 1. They rely on your device's own lock and encryption.

## Roadmap

- [ ] **1. Basic PDF:** import images, reorder them, export a PDF
- [ ] **2. Scanning:** camera capture, corner detection, perspective correction
- [ ] **3. Clean-up:** filters, rotation, shadow removal
- [ ] **4. Library:** saved documents, search, rename, share, print
- [ ] **5. Desktop:** drag and drop, keyboard shortcuts, installers
- [ ] **6. OCR:** English and Bangla text, searchable PDFs
- [ ] **7. Extras:** merge and split, signatures, app lock, backup

## Testing

```bash
flutter analyze
flutter test
```

Keep a set of sample photos for corner detection: good light, low light, shadows, a white page on a white table, crumpled paper and receipts.

## Contributing

Open an issue before starting a large change. Keep pull requests small, and do not add dependencies that send data off the device.

## License

Intended for release under the MIT License. Add a `LICENSE` file before publishing.
