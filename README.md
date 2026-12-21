<div align="center">

<img src="website/assets/poise.png" width="76" alt="Poise icon">

# Poise

**English** | [简体中文](README.zh-CN.md)

A local-first Flutter body journal for Android, iOS, and Web.

[Website](https://poise.onepeak.cn/en/) · [Live Web Demo](https://poise.onepeak.cn/demo/?demo=1&lang=en) · [GitHub Releases](https://github.com/FinnWang-CN/Poise/releases/latest) · [GitCode Mirror](https://gitcode.com/FinnWang/Poise/releases)

</div>

Poise helps you track weight, body fat, BMI, and imported body composition metrics without requiring an account or cloud server. Both English and Simplified Chinese interfaces are built in — switch anytime under **Settings → Language → English / 中文 / System**. English mode uses `kg` consistently, while Chinese mode also supports toggling `kg` / `斤`.

## Screenshots

<table align="center">
  <tr>
    <td align="center"><strong>Body Calendar</strong></td>
    <td align="center"><strong>Trends</strong></td>
    <td align="center"><strong>Settings</strong></td>
  </tr>
  <tr>
    <td><img src="website/assets/calendar-en.webp" width="250" alt="Poise English body calendar"></td>
    <td><img src="website/assets/trend-en.webp" width="250" alt="Poise English trends"></td>
    <td><img src="website/assets/settings-en.webp" width="250" alt="Poise English settings"></td>
  </tr>
</table>

<p align="center">
  Dark mode:
  <a href="website/assets/calendar-en-dark.webp">Calendar</a> ·
  <a href="website/assets/trend-en-dark.webp">Trends</a> ·
  <a href="website/assets/settings-en-dark.webp">Settings</a>
  &nbsp;|&nbsp;
  Details:
  <a href="docs/screenshots/file-import-en.png">File import</a> ·
  <a href="docs/screenshots/editor-en.png">Entry editor</a> ·
  <a href="docs/screenshots/editor-en-dark.png">Entry editor (dark)</a>
</p>

<p align="center"><sub>Screenshots show fictional demo data.</sub></p>

## Features

### Body Calendar & Record Comparison
- Monthly calendar displaying the latest weight for each day, with swipe and button month navigation and smooth directional transitions (respects system reduced-motion settings).
- Filter daily entries by **All day**, **Morning**, **Afternoon**, or **Evening**.
- Multiple timed entries per day with manual add, edit, and delete (optional body fat percentage and notes; future timestamps are disallowed).
- Side-by-side **Record Comparison** for any two entries from Calendar or Trends, showing differences in weight, BMI, body fat, and imported metrics (missing or incompatible values are omitted; percentage metrics report percentage points).

### Trends, Posters & Exports
- Smooth trend charts for weight, body fat, BMI, and imported body composition metrics across **7 / 30 / 90 / 365 days**, including goal line, period delta, and logged-day count.
- **Trend Poster** export for sharing recent progress.
- **Annual Body Review** in two formats: a full long poster and a **3:4 chapter card deck**, with single-card or batch gallery save, multi-image share, and an optional AI-generated year-end note.
- **Monthly Calendar Poster** export featuring a scannable link to the official site.
- **CSV Table Export** (UTF-8, ready for Excel and WPS) for either the selected month or all records.

### Data Sources
- **Direct Bluetooth Smart Scales**: connects directly to common BLE scales without vendor clouds, covering:
  - **Fitdays / ICOMON** (including `JZ_Fitdays`)
  - **Xiaomi** (Mi Scale 1/2, `MIBFS` / `MIBCS`; Xiaomi S400 encrypted broadcasts cannot be read directly)
  - **QNScale / Renpho**
  - **Yunmai**
  - **Huawei / Honor** (models using encrypted HiLink pairing such as Scale 3 should sync through system health instead)
  - **Standard BLE GATT** (`0x181D` Weight Scale / `0x181B` Body Composition)
  - Includes foreground auto-connect and an animated weighing sheet when stepping onto a bound scale, local single-frequency BIA estimation (body fat, muscle, body water, bone mass, BMR, body age), **bidirectional body profile sync** (height, sex, birth year) between Settings and the Scale page, and raw BLE packet diagnostics with one-tap copy.
- **Health Connect & HealthKit**: read-only sync for weight, body fat, and optional height with source-ID deduplication and foreground auto-sync; see [docs/HEALTH.md](docs/HEALTH.md).
- **Keep**: in-app authorization (including `health_query` scope verification), encrypted local credentials, and preview-and-confirm daily weight/body-fat import; see [docs/KEEP.md](docs/KEEP.md).
- **Fitdays `.xlsx` Import**: local spreadsheet picker, field preview, deduplication, and extended body metric trends; see [docs/FILE_IMPORT.md](docs/FILE_IMPORT.md).

### Optional AI Assistant (Poise AI)
- Supports **Gemini**, **OpenAI (GPT)**, **DeepSeek**, **Qwen**, and custom **OpenAI-compatible** API endpoints. API keys are stored encrypted on-device and never included in JSON backups.
- Streaming chat grounded in your selected body-data window (7 / 30 / 90 / 365 days).
- Inline rendered data charts (line, dual-line, and monthly bar charts) exportable as PNG images.
- User-confirmed actions to create **system Calendar events** or set **Clock alarms** (with `.ics` export fallback where direct write is unavailable).
- Optional **Pin AI chat tab** setting (**Settings → Poise AI → Pin AI chat tab**) that places an AI tab right beside Trends in the bottom bar / desktop sidebar and automatically hides the floating button on Calendar.

### Local-First Design
- Device-local persistence with no mandatory account or telemetry.
- Versioned JSON backup export and paste-to-import with validation and overwrite confirmation.
- **Light / Dark / System** appearance, compact keyboard-aware bottom-sheet forms, narrow-screen (`320px`) responsiveness, and an optional **Support the author** section in Settings.

## Download & Install

- **Android (8.0+)**: available on [GitHub Releases](https://github.com/FinnWang-CN/Poise/releases/latest) and [GitCode Mirror](https://gitcode.com/FinnWang/Poise/releases). Download the **`arm64-v8a`** APK for modern 64-bit devices, or **`armeabi-v7a`** for older 32-bit devices. New releases can be installed over previous builds without losing local records (test-signed).
- **iOS (14.0+)**: unsigned IPA packages (`unsigned.ipa`) are built via macOS CI for sideloading with **Sideloadly**, **AltStore**, **SideStore**, or **TrollStore**. Free Apple ID signatures expire every 7 days and do not include HealthKit entitlements.

## Development & Build

Built with **Flutter 3.29.3 / Dart 3.7.2**.

```sh
flutter pub get
flutter run -d chrome
# Android: connect a device with USB debugging enabled or start an emulator
flutter run -d <device-id>
# iOS: requires macOS with Xcode and CocoaPods
flutter run -d <ios-device-id>
```

Testing and release builds:

```sh
flutter analyze
flutter test
flutter build web --release --pwa-strategy=none --no-web-resources-cdn
# Create android/testing.keystore first following docs/HEALTH.md
flutter build apk --release --split-per-abi
```

Serve the Web build over HTTP instead of opening `index.html` directly:

```sh
python3 -m http.server 4173 --directory build/web
```

The Web build bundles local fonts and CanvasKit with no external CDN dependency. Note that iOS IPAs must be built on macOS with Xcode.

## Data Conventions & Privacy

- Weight is stored internally in `kg` (`10–500`), body fat as a nullable percentage (`> 0` and `< 100`).
- Time-of-day periods: Morning `00:00–11:59`, Afternoon `12:00–17:59`, Evening `18:00–23:59`.
- Calendar and Trends group entries by local device date using the last entry of each day. Missing days are never zero-filled.
- `BMI = kg / height(m)²` is recalculated dynamically whenever height changes.
- **JSON Backup (`version: 3`)**: includes `heightCm`, `goalKg`, `unit`, optional `isMale` and `birthYear`, `records`, `healthSamples`, and `keepSamples`. Backward-compatible with backup schemas `1` and `2`. Keep login tokens and AI API keys are excluded from backups; duplicate IDs, invalid values, and unsupported schemas are rejected.
- Data is stored via `shared_preferences`; clearing app/browser storage or uninstalling may erase records, so back up regularly. If local storage fails to parse, Poise blocks writes to protect existing data and offers a retry option.

## Documentation & Website

- [Health Connect & HealthKit Setup](docs/HEALTH.md)
- [Keep Integration](docs/KEEP.md)
- [Fitdays `.xlsx` File Import](docs/FILE_IMPORT.md)
- [Design Notes](docs/DESIGN.md) · [Implementation Plan](docs/PLAN.md) · [Validation Notes](docs/VALIDATION.md)

The official website lives in `website/` (static HTML/CSS/JavaScript, no build step), hosted at [https://poise.onepeak.cn/](https://poise.onepeak.cn/) via GitHub Pages and mirrored on [GitCode (AtomGit)](https://gitcode.com/FinnWang/Poise). `website/release.json` stores release metadata and checksums and is updated automatically by CI. Preview locally with:

```sh
python3 -m http.server 8080 --directory website
```

## Third-Party Licenses

- Packages include `flutter`, `fl_chart`, `flutter_blue_plus`, `health`, `excel`, `file_picker`, `flutter_secure_storage`, `qr`, `shared_preferences`, and `http` (refer to each locked package's `LICENSE`).
- Keep artwork is used solely to identify the data source; brand rights belong to their owner. See [assets/integrations/README.md](assets/integrations/README.md).
- The bundled font is a subset of Noto Sans CJK SC under the SIL Open Font License. See [assets/fonts/LICENSE.txt](assets/fonts/LICENSE.txt).
