# University Notes for iPhone

This beta uses the same `noori-1.html` source as the Android build. The iOS
build includes native Files import and export, JSON backup and restore, PDF
preview and sharing, and camera scanning on a supported iPhone. Voice recording,
automatic PDF folder indexing, class notifications and app lock are pending.

## Build for an iPhone

Use a Mac with Node.js 22 and a current version of Xcode.

```sh
cd mobile-ios
npm ci
npm run prepare:ios
npx cap open ios
```

The preparation command generates the Xcode project. Run it again after changes
to the shared HTML or iOS code. Build settings and assets managed by the script
come from the files in this directory and the shared app icon.

The **University Notes iOS** workflow compiles an unsigned app for the iPhone
Simulator. The resulting zip can run in a simulator on an Apple Silicon Mac.
For a physical iPhone, select an Apple development team in Xcode, plug in the
device, select it as the destination and run the app. If the chosen team cannot
register `com.noori.universitynotes`, configure an available bundle identifier.

To distribute the beta, enroll in the Apple Developer Program. Create the
app record in App Store Connect for the same bundle identifier, select the
team in Xcode, increment the build number, and archive and upload the signed
build. Use TestFlight for physical-device testing before submitting for review.
Verify the iOS privacy policy and metadata in App Store Connect before submission.

On an iPhone, check that notes persist after relaunch, that Android JSON backups
can be restored, and that the Files picker can import and export PDFs. Test
camera permission, multiple scanned pages, sharing, and both left-to-right and
right-to-left layouts before inviting testers.
