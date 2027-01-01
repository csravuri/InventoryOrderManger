# 04 — Android Build, Run & Release (Local & Production)

Flutter app lives in [`mobile/`](../mobile) with package ID **`com.csravuri.iomanager`** (matching the legacy .NET MAUI Play Store listing).

---

## Part A — Local Setup & Running

### 1. One-Time Tooling Check
On this PC, Flutter `3.35.7`, Android SDK `37.0.0`, Android Studio, and 3 emulators (`Pixel_9_Android`, `pixel_7_-_api_36`, `pixel_7_pro_-_api_36`) are already installed.

Accept pending Android SDK licenses once:
```powershell
flutter doctor --android-licenses
```

Verify everything is green:
```powershell
flutter doctor
```

### 2. Run Static Checks & Unit Tests
```powershell
cd d:\Applications\InventoryOrderManger\mobile
flutter pub get
flutter analyze
flutter test
```

### 3. Run in Offline Demo Mode (Fastest UI Check — No Server Needed)
Start an emulator (or connect your Android phone via USB with **USB Debugging** enabled):

```powershell
flutter emulators --launch Pixel_9_Android
cd d:\Applications\InventoryOrderManger\mobile
flutter run
```

Tap **"Try Offline Demo Shop (2 Shops)"** on the login screen to test:
- Hamburger menu & switching between `Main Shop (Demo)` and `Branch 2 (Demo)`
- Price-pack cheapest combination solver (e.g., `Blue Ball Pen`: `1=₹17`, `3=₹50`, `5=₹80`)
- Negative stock warnings, customer dues/advances, stock audits, reports, and WhatsApp bill text

### 4. Run Connected to Local API + Supabase Auth

> **Local `http://` note:** Debug builds already allow plain HTTP via `android:usesCleartextTraffic="true"` in [`mobile/android/app/src/debug/AndroidManifest.xml`](../mobile/android/app/src/debug/AndroidManifest.xml) (**debug only** — release builds stay HTTPS-only!).

Start the API first (`cd api; npm run dev`), then run Flutter:

- **Android Emulator** (uses `10.0.2.2` to reach your PC's `localhost`):
  ```powershell
  cd d:\Applications\InventoryOrderManger\mobile
  flutter run `
    --dart-define=SUPABASE_URL=https://YOUR_DEV_REF.supabase.co `
    --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_YOUR_DEV_KEY `
    --dart-define=API_BASE_URL=http://10.0.2.2:3000
  ```

- **Physical Android Phone** (same Wi-Fi; replace IP if your PC's LAN IP changes — currently `192.168.0.102`):
  ```powershell
  cd d:\Applications\InventoryOrderManger\mobile
  flutter run `
    --dart-define=SUPABASE_URL=https://YOUR_DEV_REF.supabase.co `
    --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_YOUR_DEV_KEY `
    --dart-define=API_BASE_URL=http://192.168.0.102:3000
  ```
  Allow incoming TCP port `3000` in Windows Defender Firewall on **Private** networks if the phone cannot reach the API.

### 5. Build a Debug APK to Share/Install Manually
```powershell
cd d:\Applications\InventoryOrderManger\mobile
flutter build apk --debug `
  --dart-define=SUPABASE_URL=https://YOUR_DEV_REF.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_YOUR_DEV_KEY `
  --dart-define=API_BASE_URL=http://192.168.0.102:3000
```
Output: `mobile\build\app\outputs\flutter-apk\app-debug.apk`

---

## Part B — Production Build & Google Play Release

### 1. Check Version Code Before Every Upload
The legacy .NET MAUI app was **`1.5` (versionCode `5`)**. Google Play rejects any upload whose `versionCode` is not strictly higher than the previous upload!

[`mobile/pubspec.yaml`](../mobile/pubspec.yaml) is already bumped to **`2.0.0+6`** (above legacy `1.5` build `5`). Increment `+N` on every subsequent Play Store upload.

### 2. Signing Keystore (Critical for Play Store Updates!)
- **If updating the existing `com.csravuri.iomanager` Play Store listing:**
  - Use the **exact same upload keystore** you used for the legacy MAUI app — or if **Play App Signing** is enabled and you lost the upload key, request an **Upload Key Reset** in Play Console.
- **If generating a new upload keystore:**
  ```powershell
  keytool -genkey -v -keystore d:\secrets\io-manager-upload.jks `
    -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
  ```
  Back up the `.jks` file and passwords safely offline (never commit to Git!).

Create `mobile\android\key.properties` (already in `.gitignore`):
```properties
storePassword=YOUR_STORE_PASSWORD
keyPassword=YOUR_KEY_PASSWORD
keyAlias=upload
storeFile=d:/secrets/io-manager-upload.jks
```

`mobile/android/app/build.gradle.kts` already loads `android/key.properties` when present (template at [`mobile/android/key.properties.example`](../mobile/android/key.properties.example)), falling back to debug signing only if `key.properties` doesn't exist yet.

### 3. Build the Production App Bundle (AAB)
Use **HTTPS** and your **production** Supabase project + Oracle VPS domain:

```powershell
cd d:\Applications\InventoryOrderManger\mobile
flutter clean
flutter pub get
flutter analyze
flutter test

flutter build appbundle --release `
  --dart-define=SUPABASE_URL=https://YOUR_PROD_REF.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_YOUR_PROD_KEY `
  --dart-define=API_BASE_URL=https://iomanager.ineedpg.in
```
Output: `mobile\build\app\outputs\bundle\release\app-release.aab`

*(To sideload a release build onto your own phone for testing first, run `flutter build apk --release` with the same `--dart-define` flags.)*

### 4. Play Console Release Checklist
1. Open Google Play Console → your **`IO Manager`** app (`com.csravuri.iomanager`).
2. Start with **Testing → Internal testing** (install on your own phone + 1–2 shop worker phones first).
3. Verify **Data Safety** form (account email, shop inventory/orders, camera/gallery photos, optional customer phone numbers).
4. Smoke test on real phones before promoting to Production:
   - Sign in with production Supabase Auth
   - Create two shops, switch via hamburger menu, confirm zero data leakage
   - Record items, price packs, and a photo (verify Supabase Storage URL loads)
   - Turn on **Airplane Mode**, complete a counter sale + customer payment + stock audit
   - Turn Airplane Mode **off**, run **Sync Now**, confirm data arrives on a second phone without duplicates
   - Share a bill via WhatsApp
5. Promote from **Internal testing → Production**.

---

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Connection refused` on emulator | Use `10.0.2.2:3000`, not `localhost:3000`, and ensure `api/` is running. |
| `Cleartext HTTP traffic not permitted` | Add `android:usesCleartextTraffic="true"` to `src/debug/AndroidManifest.xml` (debug only). |
| Phone times out reaching PC IP | Confirm phone & PC share Wi-Fi, allow port `3000` in Windows Firewall, check IP with `ipconfig`. |
| WhatsApp button doesn't open WhatsApp | Confirm WhatsApp is installed; Android 11+ `<queries>` for `whatsapp` and `https` are already in `AndroidManifest.xml`. |
| Play Store says version code already used | Bump `+N` in `mobile/pubspec.yaml` (`version: 2.0.0+6` → `+7`, etc.) and rebuild AAB. |
