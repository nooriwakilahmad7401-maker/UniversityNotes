# University Notes

An offline-first student organizer for Android, with Pashto, Dari and English interfaces.

## Features

Subjects, notes, trash, search, attendance, grades, timetables, calculator, document scanning and PDF library, voice recordings, exam preparation, classmates and optional device lock.

## Source of truth

- `noori-1.html`: current application source (HTML, CSS and JavaScript).
- `.github/workflows/android.yml`: active Android build; generates the native Capacitor project and plugins in an isolated directory.
- `privacy-policy.html`: public privacy policy.
- `app-icon.png`: launcher icon.
- `tests/regression.test.mjs`: Node regression suite.
- Root `android.yml` and the two `wakil.html` copies are legacy files, not the default application/build. Do not use them for a release without reviewing compatibility.

## Development and tests

Use Node.js 22. Run `node --test tests/regression.test.mjs` in the repository root. Open `noori-1.html` in a browser for web-only development. Native PDF scanning, file selection, recording and Android security need a real Android build.

GitHub Actions builds with Capacitor 8.5.3, Java 21, Android SDK 36 and Gradle 8.14.3. Pull requests run regression checks and an unsigned Android build. For a Play release, use the Android workflow's manual dispatch on the reviewed main branch, enable release signing and choose a version code higher than the one in Play Console. Never commit upload keys or passwords.

## User data and backup

Existing local storage keys and the Capacitor localhost origin must remain compatible with installed versions. A subject cannot be deleted while it contains active or trashed notes; restore and move notes first. Backups are JSON v1 (plain) or v2 (optional authenticated encryption). Encrypted export requires a matching password of 4–12 characters. Prefer 10–12 unpredictable characters; short passwords are easier to guess offline. Existing encrypted files with longer passwords remain restorable. Keep the password separately; there is no recovery service. The 8 MiB file limit also applies to encrypted exports, so their effective plaintext limit is smaller. PDFs, scans, audio and classmate contacts are not included in the current backup; export individual files where supported. Do not uninstall or clear storage before verifying independent copies.

## Release checklist

1. Run the regression suite and review Android release lint.
2. Test update over the installed production version without clearing app data.
3. Check note CRUD, trash, subject transfer, search, calculator, attendance, schedules and exam preparation.
4. Test plain/encrypted backup restore, incorrect passwords, corrupt files and low-storage behavior.
5. Test offline PDF import/export/scan/share, recording, Back navigation and device lock on real devices.
6. Review privacy policy and Play Data safety disclosures. Keep release artifacts in controlled storage or GitHub Releases; never publish signing secrets or debug packages as production releases.

## Remaining engineering work

Full media/contact backup with atomic restore; staged migration to a database; text-selectable multilingual PDFs; modular application/native sources; reproducible dependency lockfile; expanded UI/device tests; stricter CSP after removing inline event handlers. Keep legacy files until their consumers have been checked. These changes require separate migration and device testing before production.
