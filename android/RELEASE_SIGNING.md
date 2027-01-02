# Android release signing (Vistar Pulse / Productivity)

Android only installs a build as an **update** when it is signed with the same
key as the installed one and has a higher `versionCode`. Until December 2026
the app was signed with the build machine's debug key.

## One-time: create the upload key (keep it forever)

Run this on the machine that builds the app. `keytool` is not on PATH, so use
the copy that ships with Android Studio. It asks for a password, and for your
name and organisation. Pick a strong password and **store it in the company
password manager**.

```
"C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkeypair -v -keystore C:\keys\vistar-productivity-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias vistar-productivity
```

Then create `android/key.properties` (git-ignored, never commit it) with these
four lines:

```
storeFile=C:/keys/vistar-productivity-release.jks
storePassword=<the password>
keyAlias=vistar-productivity
keyPassword=<the password>
```

> **Create `key.properties` in Notepad, never from PowerShell.** PowerShell's
> `>`/`Out-File`/`Set-Content` write a byte-order mark or UTF-16, which Gradle
> cannot read (the build then silently falls back to the debug key or fails),
> and a command line puts the password in your shell history. In Notepad, use
> *Save as* → *Save as type: All files* → name `key.properties` (not
> `key.properties.txt`), encoding UTF-8. Use forward slashes in `storeFile`.

**Back up `vistar-productivity-release.jks` and the password** somewhere safe,
outside this PC.

## Google Play (app id `com.vistarlogitek.productivity`)

Play takes an **app bundle**, not an APK:

1. Raise `version:` in `pubspec.yaml`. The number after `+` is the
   `versionCode` and must go up for every upload (Play refuses a number it has
   seen), e.g. `1.0.1+2` → `1.0.2+3`.
2. Build:

   ```
   flutter build appbundle --release --dart-define=API_BASE_URL=https://api.vistarlogitek.com
   ```

   Without an address the build stops; the app adds `/api/v1/dpl` itself. Add
   `--dart-define=ET_APP_ID=... --dart-define=ET_WRITE_KEY=...` only if usage
   analytics should be on (then update the privacy policy and Data safety).
3. The build prints which key it used; it must say the release key (Play
   rejects a debug-signed bundle). Check the signer with
   `"C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -printcert -jarfile build\app\outputs\bundle\release\app-release.aab`.
4. Upload `build/app/outputs/bundle/release/app-release.aab` in Play Console
   (rename it per app first, e.g. `Productivity-play-1.0.1+2.aab`: the first
   bundle uploaded to a Play app fixes its upload key forever).

The keystore above is the **upload key**. On the first upload, accept *Play App
Signing*: Google keeps the key that signs the app phones download. If the upload
key is lost, Play support can reset it, but keep the backup anyway.

Live trip tracking uses a location foreground service
(`FOREGROUND_SERVICE_LOCATION`): Play Console asks for a *Foreground service
permissions* declaration (what the driver sees, and a short video) before the
first release on Android 14+.

## Hand-built APKs

`flutter build apk --release --dart-define=API_BASE_URL=https://api.vistarlogitek.com` signs with the same key. Apps installed from Play
are signed by Google's key, so a hand-built APK can't install over a Play
install (or the other way round): once the app is on Play, install it from
Play only. Phones with an older debug-signed `com.example.productivity_tracker`
APK keep it as a separate app and should uninstall it.

The privacy policy for the store listing is `web/privacy-policy.html`, served
at https://productivity-frontend.flutter-developer.workers.dev/privacy-policy
once deployed.
