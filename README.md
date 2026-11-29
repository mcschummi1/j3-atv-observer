# J3 ATV Observer (com.cgs.atvobserver) – binary patch project

This repository contains the original compiled APK of **J3 ATV Observer v1.1.6-Mk1**
(package `com.cgs.atvobserver`, minSdk 28, targetSdk 36) and a reproducible
apktool/smali patch pipeline that fixes and upgrades it. No original Kotlin
source is available; all changes are made at the smali/manifest level.

| Path | Content |
|---|---|
| `original/base.apk` | Unmodified input APK (sha256 `c35d7f8374bb1b210939edd2e3a195947bbd6808164f67e316931a1def769625`) |
| `reference/jadx/` | jadx 1.x decompilation of the app's own package (read-only reference) |
| `reference/smali/` | apktool 2.12.0 baksmali of the app's own package, untouched |
| `reference/AndroidManifest.decoded.xml` | Decoded original manifest |
| `docs/ANALYSIS.md` | Code map of the recording pipeline |

More sections (root cause, build, CI, signing) are added in later commits.

## Pocket-mode fix (v1.1.7)
Root cause analysis with quoted code: [`docs/ROOT_CAUSE.md`](docs/ROOT_CAUSE.md).
In short: the foreground service was declared `foregroundServiceType="location"` only, so on
Android 11+ the microphone is silenced as soon as the screen turns off; the 65 dB engine gate then
turns silence into "engine off / RPM 0", and the ride itself was only written to the database when
"End Ride" was tapped in a still-alive Activity.

## New vehicle + native device support (v1.2.0)
* **CFMoto CF500-A Forest (2010)** joins ATV / Motocross / Daelim / App-Test as a 5th vehicle
  (Config screen gets a 5th yellow button). Default profile from the real bike: 19.0 L tank,
  105 °C critical coolant temp, `YTX20L-BS (12V 18Ah)` battery, 6.0 L/100 km fuel baseline,
  7500/8500 rpm rev-limit warning band. Drivetrain model matches the real
  bike (wet auto-centrifugal clutch, CVT L/H/N/R): the AI engine gets the centrifugal-clutch CVT
  branch and Test-Track shows `CVT Auto (L/H/N/R) | Auto-Centrifugal`.
* **Galaxy S24 (Exynos 2400)** is now detected natively (models `SM-S92x`) as a flagship tier
  alongside the existing S22 profile (large 8192-sample audio buffer, max-precision Vulkan path).
* All other devices keep working through the existing profiles (J3, A71 rooted, S22, Razr 40) and
  the RAM/core-based **universal auto-tier** fallback (phones and tablets without a dedicated
  profile): [`docs/DEVICES.md`](docs/DEVICES.md).
* `RideRecord.VEHICLES` (journal/DB vehicle normalisation) includes `CFMOTO_500A`.

## Building
```bash
./scripts/build.sh                      # dedicated local key (auto-created in .keystore/), output in ./out
KEYSTORE_FILE=... KEYSTORE_PASSWORD=... KEY_ALIAS=... KEY_PASSWORD=... ./scripts/build.sh
```

### Signing keys (dedicated)
Every published APK must carry the same signing certificate, or Android refuses the
update-over-install. Two dedicated keys exist:
* **CI release key** – `SIGNING_KEYSTORE_BASE64` + `SIGNING_KEYSTORE_PASSWORD` / `SIGNING_KEY_ALIAS`
  / `SIGNING_KEY_PASSWORD` repository secrets, used by the pre-release workflow. Generate (or
  replace) it with `./scripts/make_signing_key.sh` – it prints the exact `gh secret set` commands.
  Changing it invalidates every installed build (uninstall before the first install of a
  differently-signed build).
* **Local build key** – if `KEYSTORE_FILE` is unset, `build.sh` keeps a dedicated key in
  gitignored `.keystore/j3atv-local.p12` and reuses it for every local build, so local builds
  update over each other instead of needing an uninstall each time. Local and CI builds have
  different certificates and cannot update over each other.
Pipeline: `apktool d` → `patch -p1 < patches/*.patch` → compile `src/java` (against
`src/stubs` + android.jar) with javac/d8 → baksmali into `smali_classes17` → `apktool b` →
`zipalign -p 4` → `apksigner` → `tools/verify_refs.py` static link check.
Signature scheme: the output carries a **v2 and a v3 signature block**. `apksigner verify` (which
defaults to the manifest's minSdk 28) reports "v2 = false, v3 = true" because on API 28+ it verifies only
v3; with `--min-sdk-version 24 --max-sdk-version 27` it verifies v2. `apksigner` is invoked with
`--min-sdk-version 28`, so there is no v1 (JAR) signature. Every target device (Galaxy J3 Android 9 = API 28,
A71, S22, S24, Razr 40) is API 28+, and `minSdk 28` excludes older ones anyway.
Tools (apktool 2.12.0, build-tools 34, android-34 android.jar, baksmali 3.0.3) are downloaded to
`.tools/` on first run.

Ride journals are written to `Android/data/com.cgs.atvobserver/files/ride_journal/*.csv`
(readable over USB / `adb pull`).

## Ride profile fix (CGS Stage 1, slice A)
Rides inserted by the service journal (`PocketRecorder`) - both the "app closed before End Ride"
path and crash recovery of orphan journals - previously hard-coded `vehicleType="ATV"`,
`weatherCondition="Normal Dry"` and `estimatedFuelUsedL=0`. Now:
* the profile active in `cgs_atv_config/active_vehicle` **at ride start** is written into the
  journal header (`#J3ATV-JOURNAL v1 mode=POCKET vehicle=DAELIM ...`, an extra key=value token;
  the 32 data columns are unchanged and older readers still parse `mode=`) and used for the
  `ride_logs` row. Journals written before this fix have no `vehicle=` token; their recovery falls
  back to the profile active at recovery time and says so in `terrainSummary`.
* `weatherCondition` is `"Unknown"` (the column is free `TEXT NOT NULL`; the UI only displays it).
* `estimatedFuelUsedL` stays `0.0` because the frozen v5 column is `REAL NOT NULL` (no NULL
  possible without a schema change); `terrainSummary` carries `fuel=unknown weather=unknown` so it
  cannot be mistaken for a measured 0 L.
* The Android-free logic lives in `src/java/.../patch/RideRecord.java` and is covered by
  `tests/RecorderTest.java` (Daelim orphan recovery, legacy journal, no duplicate after `#END`).
  `scripts/build.sh` step 0 runs both host tests.

## Device compatibility (step 3)
Runtime capability detection for Galaxy J3 (Android 9) / A71 (rooted) / S22 / S24 Exynos /
Razr 40 (Android 16) plus the universal auto-tier for everything else (e.g. tablets),
OEM battery-manager steps and the `capabilities.json` report: [`docs/DEVICES.md`](docs/DEVICES.md).

## Sensors + filtering (step 4)
All available motion/environment sensors (incl. proximity) feed the service journal; an adaptive
DSP engine gate and a hand-weighted (not trained) event classifier reject transient noise.
Details, test output and what a real TFLite implementation would need: [`docs/AI_FILTERING.md`](docs/AI_FILTERING.md).

## CI: manual pre-release workflow
[`.github/workflows/prerelease.yml`](.github/workflows/prerelease.yml) – trigger via
**Actions → "Pre-release APK (manual)" → Run workflow** (`workflow_dispatch`) or, when manual
dispatch is not available (e.g. automation with app tokens), by committing/merging a change to
`release-request.txt` on `main` (the workflow also triggers on pushes touching that one file). It checks out the
repo, runs `scripts/build.sh` (tests → decode → patch → helpers → build → zipalign → sign), signs
with the universal key from secrets, and publishes a GitHub **pre-release** `v1.2.0-Mk1-multidevice-ci.<run>`
with the APK and its SHA-256. `versionCode = 100 + run number` (the owner-pinned `v1.1.7` release has
versionCode 17), so every workflow build is newer than the previous one; the release notes carry a
machine-readable `J3ATV-VersionCode: <n>` line that the in-app updater reads.

### Optional DIAG variant (side-by-side install)
`PACKAGE_SUFFIX=.diag ./scripts/build.sh` (or the workflow input `package_suffix`) builds the same app as
`com.cgs.atvobserver.diag`, launcher label "J3 ATV Observer DIAG", in-app updater disabled; default (empty)
= the normal build, unchanged. Used to tell a ghost copy of the package from other install problems:
[`docs/INSTALL_TROUBLESHOOTING.md`](docs/INSTALL_TROUBLESHOOTING.md). Not tested on a physical device.

## In-app updater
The main menu's version line shows the installed version and, when tapped, opens an update screen that
checks the public GitHub releases (pre-releases included), downloads the APK with progress, verifies the
`.sha256` asset and installs through a `PackageInstaller` session after explicit user confirmation, with a
clear message for signature conflicts. Release `versionCode` rule, verification steps, limits:
[`docs/IN_APP_UPDATER.md`](docs/IN_APP_UPDATER.md). **Not tested on a physical device or emulator.**

## Universal signing key
* Keystore: PKCS12, RSA 4096, SHA384withRSA, validity 10000 days (until 2054-03-03),
  alias `atv-observer-universal`, certificate SHA-256
  `14:69:38:1E:81:B7:4E:F2:21:07:9D:04:F3:F6:3D:9F:A3:64:86:47:22:DA:93:B9:54:EB:93:14:0C:58:34:F4`.
* Stored **only** as GitHub Actions repository secrets (never in git):
  `SIGNING_KEYSTORE_BASE64`, `SIGNING_KEYSTORE_PASSWORD`, `SIGNING_KEY_ALIAS`, `SIGNING_KEY_PASSWORD`.
  `.gitignore` blocks `*.jks`, `*.keystore`, `*.p12`, `keystore.b64`, `signing.env`.
* GitHub secrets cannot be read back. Keep an offline backup of the keystore + passwords; if the
  key is lost, future builds can no longer update installed copies.

### Installing (important)
The original APK is signed with an Android **debug** certificate
(`CN=Android Debug`, SHA-256 `f182cb4a…b749f`) whose private key is not available. Android refuses
to update an app with a different signing certificate, so:

1. **First universal-key build: uninstall the old J3 ATV Observer first** (this deletes its local
   ride database – export rides via the app's CSV export before uninstalling if you need them).
2. Install the pre-release APK.
3. All later builds from the workflow are signed with the same universal key and **update in place**
   (data kept), because the certificate matches and `versionCode` increases.

## Verification status
Static checks only: the APK rebuilds, zipaligns, `apksigner verify` passes (v3 scheme; see Building), `aapt2 dump
badging` parses it, `tools/verify_refs.py` resolves every cross-boundary smali reference, and the
filter / recorder / updater host unit tests pass. **It has not been installed or run on any physical device**
(Galaxy J3 / A71 / S22 / Razr 40) or emulator.
