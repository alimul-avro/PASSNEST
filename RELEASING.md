# Releasing PASSNEST

Installed apps update themselves only to a release that is signed with the project's own key.

1. Raise the version in `pubspec.yaml` and in `lib/core/app_version.dart`, and describe the changes in the changelog.
2. Push the tag `v<version>`. GitHub builds both apps and creates a **draft** release.
3. On the PC that holds the keys, sign `PASSNEST-v<version>-android-unsigned.apk` with the Android key
   (`apksigner sign`) as `PASSNEST-v<version>-android.apk`. Upload it and delete the unsigned file from the draft.
4. Write `SHA256SUMS.txt` with one line for each file (`sha256sum *.zip *.apk`), and sign it:
   `dart run tool/sign_release.dart sign <update.key> SHA256SUMS.txt`. Upload it.
5. Write the release notes, because the app shows them under "What's new". Then publish the draft.

Keep these file names. Installed apps look for them:
`PASSNEST-v<version>-win64-portable.zip`, `PASSNEST-v<version>-android.apk` and `SHA256SUMS.txt`.
