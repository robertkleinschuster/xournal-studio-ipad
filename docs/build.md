# Building, signing, distributing (no Xcode)

Built on a Mac that stays on OS X 10.9, the same way as Sofa's iOS app:

| Step | Tool |
|---|---|
| Compile, link | clang-22 (MacPorts) with `--no-default-config` and the iOS SDK (`~/Developer/SDKs/iPhoneOS27.2.sdk`), the SDK's libc++ headers, `ld64.lld` |
| Sign | `rcodesign` with the Apple Development certificate and the app's development profile |
| App ID, profile | `devportal profile create` (App Store Connect API) - `tools/ios profile` |
| Distribute | the development portal (`devportal publish`), over the tailnet, to the devices in the profile |

```sh
tools/core-test                  # the core and its tests (incl. the .xopp round trip and the git sync), on the Mac
tools/libgit2 ios|mac            # libgit2 1.9.7, pinned + checksummed (both tools call it when it is missing)
tools/ios profile                # once: App ID tools.robs.xournalstudio + "Xournal Studio Development" profile
tools/ios build                  # build/ios/XournalStudio.ipa
tools/ios publish "Neu: …"       # build + devportal publish (notes shown in the portal and the app's banner)
tools/ios testflight "NOTES"     # App Store signed build to TestFlight, NOTES = what changed (docs/testflight.md)
```

- Deployment target **iOS 26**: the core parses numbers with `std::from_chars` for `double`, which Apple's libc++
  has in the system only since iOS 26 (the SDK marks it so). The target iPad (10th generation) runs iPadOS 26 and 27.
- Secrets live outside the repo (it is public): the signing key and certificate (`XS_SIGNING_PEM`, default
  `~/.config/sofa-ios/dev-key.pem`), the profile (`XS_PROFILE`, default
  `~/.config/dev-portal/profiles/xournalstudio-dev.mobileprovision`).
- The update check's URL comes from `~/.config/dev-portal/portal.json` into `Info.plist`'s `DevPortalURL` at build
  time; without the file the app is built without an update check. The build number is the commit count.
  "Aktualisieren" opens the portal's `<page>/install` (Safari follows its redirect to the installer; an app opening
  the itms-services link itself leaves the install pending).
- libgit2 is linked statically (`build/deps/libgit2-ios`), with Security, Network, zlib and iconv from the SDK
  ([git-sync.md](git-sync.md) "libgit2").
- No asset catalog (no `actool` without Xcode): the icon is plain PNGs rendered from `res/icon.svg`.
- A new device: register it at the portal (its page explains how), then `tools/ios publish` again - only a build signed
  with the renewed profile runs on it.
