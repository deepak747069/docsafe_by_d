# DocSafe by D

Free private document saver app. Documents phone ke andar encrypted form me save hote hain. Default mode me koi cloud upload, ads ya tracking nahi hai.

## Features v1

- PIN setup and login
- Fingerprint unlock
- Add document from camera
- Pick from gallery
- Upload PDF/file
- Category/folder system
- View image documents inside app
- Open PDF/file documents
- Share documents through WhatsApp/email/Nearby Share
- Search documents
- Local encrypted storage
- Delete documents

## Important safety note

100% risk-free koi app guarantee nahi kar sakti. Is app ka design local-first hai, isliye documents app ke server par upload nahi hote. User ko apna phone, PIN aur backup safe rakhna hoga.

## Aapke PC par APK build karne ke steps

1. Flutter SDK install karo
2. Android Studio install karo
3. VS Code me Flutter extension install karo
4. Is folder ko open karo
5. PowerShell/terminal me run karo:

```powershell
flutter create . --platforms=android
flutter pub get
flutter run
```

APK banane ke liye:

```powershell
flutter build apk --release
```

APK yahan milega:

```text
build\app\outputs\flutter-apk\app-release.apk
```

Play Store ke liye AAB file:

```powershell
flutter build appbundle --release
```

AAB yahan milega:

```text
build\app\outputs\bundle\release\app-release.aab
```

## Android app name set karna

`android/app/src/main/AndroidManifest.xml` me app label set karo:

```xml
android:label="DocSafe by D"
```

Package name final rakhna:

```text
com.deepak.docsafebyd
```

## Logo

Logo file included hai:

```text
assets/logo.png
store_assets/app_icon_512.png
store_assets/feature_graphic_1024x500.png
```
