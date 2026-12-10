# TestFlight (no Xcode)

Besides the development portal ([build.md](build.md)), the app goes to TestFlight - for testers whose devices are not
registered (fellow students), with no expiry of the profile but 90 days per build. Built on the OS X 10.9 Mac like
every build; the two things only Xcode has are replaced:

| Xcode does | Here |
|---|---|
| asset catalog (`actool`): App Store Connect refuses an app without `Assets.car` and `CFBundleIconName` | `.github/workflows/asset-catalog.yml` on a macOS runner compiles `res/icon.svg` whenever it changes and commits `res/ios/` (Assets.car, the icon PNGs, actool's partial Info.plist, the icon's SHA-256); `tools/ios testflight` refuses a catalog of an older icon |
| upload (Transporter, altool) | App Store Connect's Build Upload API (WWDC25): `devportal testflight upload` - announce the build, reserve the file, PUT its parts, commit with its MD5, wait for processing |
| distribution signing | `devportal testflight setup`: an Apple Distribution certificate made through the API (its key made here, `~/.config/dev-portal/distribution.pem`, never in the repo) and the App Store profile; `rcodesign` signs |
| Info.plist keys Xcode adds | `tools/ios` (`store_info`): `DTSDKName`/`DTSDKBuild`/`DTPlatform*` from the SDK, `DTXcode`/`DTXcodeBuild` of Xcode 27.2 (the archive the SDK came from), `ITSAppUsesNonExemptEncryption = NO` (only iOS's HTTPS: exempt) |

Both builds carry the privacy manifest `res/PrivacyInfo.xcprivacy` (no tracking, no data collected; the reasons for
UserDefaults, file timestamps and boot time). The TestFlight build has no update check against the portal, no
`get-task-allow`, and `beta-reports-active`.

```sh
tools/ios store-profile      # once (and yearly): certificate + "Xournal Studio App Store" profile
tools/ios testflight "NOTES" # clean tree only (the build number is the commit count): build store, upload, wait;
                             # NOTES (German, required): what the build changed or fixed - its "What to Test" starts
                             # with "Neu in diesem Build:" and them, then res/testflight.json's general text
tools/ios testflight-public  # external testers: test information, public link, newest build to beta review
devportal testflight status tools.robs.xournalstudio   # app record, certificate, groups, link, uploads, review
```

After processing, the internal group "Intern" (made on the first upload; gets every build; team members as testers,
no review) offers the build in the TestFlight app.

## External testers: the public link

`tools/ios testflight-public` (`devportal testflight public`) writes the test information from `res/testflight.json`
(description, feedback address, "What to Test", notes for the reviewer; public, testers read it) and the privacy
policy's URL ([privacy.md](privacy.md) on GitHub), the beta review's contact from `~/.config/dev-portal/contact.json`
(name, phone, e-mail: only Apple sees it, so never in the repo), makes the external group "Öffentlich" with a public
link (no limit: Apple's 10,000) once, puts the newest build into it and submits it to Apple's beta review. The link
exists at once; it offers a build after the review approved it (the first of a version: about a day; later builds of
the same version mostly without a person). Once `contact.json` exists, `tools/ios testflight` does the same for every
new build.

## Once, by hand

- **The app record** in App Store Connect (Apps, +, New App: iOS, name "Xournal Studio", German, bundle id
  `tools.robs.xournalstudio`, any SKU). The API cannot create apps.

## Notes

- The TestFlight build and the portal's build share the bundle id: installing one replaces the other on a device;
  the library (the app's Documents) stays.
- The build number must grow with every upload: it is the repository's commit count, so a new commit comes first.
