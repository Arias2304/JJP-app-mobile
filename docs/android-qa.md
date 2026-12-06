# Android QA: APK instalable

This is an internal QA-only APK process. It does not publish to Google Play,
deploy Firebase, include a local server, test accounts, service accounts,
tokens, or private keys.

## Configuration inspected

- The Android Application ID and namespace are the definitive
  `co.jjpingenieria.app` (Firebase app `1:981377785080:android:33a1223886a58867ddaf0d`).
  It cannot change once published on Google Play. `google-services.json` and
  `lib/firebase_options.dart` were generated with
  `flutterfire configure --project=jjp-julian-260913 --platforms=android --android-package-name=co.jjpingenieria.app`.
  The previous app `com.example.jjp_ingenieria` stays registered in Firebase
  (still listed in `google-services.json`) so already-installed QA builds keep
  working; remove it only after every tester has the new APK.
- Installs of the old ID and the new ID are **different apps** on a device:
  testers must uninstall the old one. Each install registers its own FCM token.
- SHA-1/SHA-256: not required today (Email/Password auth only; no Google
  Sign-In, phone auth, App Check or Dynamic Links). Register the QA and Play
  App Signing certificates before adding any of those.
- The Firebase client configuration points to `jjp-julian-260913`. The
  repository cannot establish whether this is development, staging, or
  production. Before distributing, the project owner must confirm that it is
  suitable for QA. If it is the only project, tests can affect real data: use
  non-sensitive test data and never weaken Firestore or Storage rules.
- Flutter configures Firebase Auth, Firestore, Storage, Functions and FCM. The
  Android channel `general_notifications`, Android 13+ permission, and FCM
  token registration, refresh, and logout deactivation already exist.
- Camera and gallery use `image_picker`; no unnecessary storage permission was
  added. Evidence is limited to five JPG, PNG, or WEBP files of 10 MB each.
- `INTERNET` is now in the main manifest, so release APKs have the network
  access required by Firebase. It was previously debug/profile-only.

`google-services.json` and Flutter Firebase options are client configuration,
not server credentials. Firebase Rules must still stay restrictive. Never add a
service-account JSON to the app or Git.

## QA signing

Release no longer uses Android's public debug key. It requires a QA key supplied
outside the repository; without it, `flutter build apk --release` fails before
packaging. That prevents an accidentally debug-signed release APK.

An owner must create a **QA-only** key with `keytool`, store the key and its
passwords in the approved secret manager, and preserve them. An update can only
install over an existing app when it is signed with the same key. Do not reuse a
production key or leave a newly created QA key only on one workstation.

On a secure build host:

1. Copy `android/qa-signing.properties.example` to
   `android/qa-signing.properties`.
2. Fill its values and place the keystore at the referenced path, or set
   `QA_STORE_FILE`, `QA_STORE_PASSWORD`, `QA_KEY_ALIAS`, and `QA_KEY_PASSWORD`
   as environment variables.
3. Confirm both local secrets remain ignored by Git.

## Local build and manual install

From `mobile_app/`:

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The signed APK is `build/app/outputs/flutter-apk/app-release.apk`. The base
version is in `pubspec.yaml` (`0.1.0+1`); increment its build number for every
distributed build. Profile displays the installed package version and build.

Transfer the APK to the phone, allow installs for the application opening the
file, then complete Android's installer. Install newer APKs signed by the same
QA key over the existing app. Do not share the APK outside the QA group.

## GitHub Actions

The manual **Build Android QA APK** workflow validates, tests, signs, and
uploads a downloadable artifact for 14 days. Configure these repository secrets
before running it:

- `ANDROID_QA_KEYSTORE_BASE64`: Base64 content of the QA keystore.
- `ANDROID_QA_KEYSTORE_PASSWORD`
- `ANDROID_QA_KEY_ALIAS`
- `ANDROID_QA_KEY_PASSWORD`

It does not use Firebase App Distribution or Google Play. Missing secrets stop
the workflow; it will not produce an unsigned artifact.

## Firebase App Distribution (manual)

After creating approved testers or an internal group in Firebase, an authenticated
operator can distribute the already-signed APK with Firebase CLI:

```bash
firebase appdistribution:distribute build/app/outputs/flutter-apk/app-release.apk \
  --app 1:981377785080:android:51beedf5ae09decbddaf0d \
  --groups qa-internal \
  --release-notes "QA: describe changes and build number"
```

The group, testers, and notes need project-owner approval. Do not automate this
distribution until credentials and an approval process are separated.

## Physical-device checklist

- [ ] Install the APK and open it without a computer.
- [ ] Sign in and confirm the dashboard for the role.
- [ ] Open the drawer and navigate permitted modules.
- [ ] Create a project and task, then submit progress for the correct role.
- [ ] Take/select and upload a photo, then view it in the gallery.
- [ ] Approve progress and consult the calendar.
- [ ] Accept Android 13+ notifications, receive a push, and open it.
- [ ] Sign out, reopen, sign in, and confirm the previous device deactivates.
- [ ] Repeat on Wi-Fi and mobile data, including a temporary loss of network.
- [ ] Close and reopen the app during each critical flow.
