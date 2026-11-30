# PerSpaceLinkRouter

macOS AppKit app (Swift 5 plus Objective-C ScriptingBridge wrappers) that opens
web links in a browser window in the current Space of the display under the
mouse cursor. Derived from OpenHere by
Marc Schwieterman (GPL). `origin` is github.com/lubelski/PerSpaceLinkRouter and
`master` is the mainline.

The app runs as a resident menu bar agent. `LSUIElement` is set in Info.plist,
and the Dock icon is a runtime toggle via `NSApp.setActivationPolicy`. The
settings window is a SwiftUI sidebar and pages hosted in an AppKit window
(`SettingsWindow.swift`, with the pages in `SettingsView.swift` and
`AppLinksSettingsView.swift`, which also holds the rule edit sheet);
MainMenu.xib holds only the main menu. Launch
at login uses `SMAppService`, which sets the deployment target floor at
macOS 13.

## App Link Rules

- `BrowserManager.openURL` is the single entry point for links. It asks
  `AppLinkRouter` first; with no enabled rule matching, it falls through to
  the browser path unchanged.
- Built-in rules live in code (`AppLinkCatalog` in `AppLinkRule.swift`),
  each with a one-line summary in `AppLinkCatalog.summaries`. Rule ids are
  persisted, so never rename one.
- The catalog is the gallery. A built-in rule is in use only when the
  config's `order` names it; the rest wait in the gallery sheet
  (`AppLinkGalleryView.swift`). `AppLinkCatalog.seededIdentifiers` is the
  list a new install starts with, and every one of them can be removed. To
  add a gallery rule, add it to `rules` and `summaries`, give it cases in
  `bin/check-app-link-rules.swift`, and list it in the README. Don't add it
  to `seededIdentifiers`.
- A custom rule may carry a built-in rule's id, which happens when a release
  adds a gallery rule under an id a user already took. The custom rule
  wins, so tell the two apart with `AppLinkCatalog.isBuiltIn(rule)`, which
  compares content, never by id alone.
- Custom rules, the rules in use in match order, and the enabled set live in
  `~/Library/Application Support/PerSpaceLinkRouter/app-links.json` (the app
  is not sandboxed). `PERSPACELINKROUTER_APP_LINKS_FILE` overrides the
  path; use it with a scratch file for any testing, never the real file.
  Before the file exists the built-ins run with the old UserDefaults set
  (`enabledAppLinkRuleIdentifiers`), which the first write migrates; the
  window never writes UserDefaults any more.
- `AppLinkConfig.swift` (parse, validate, order, write, `AppLinkMatcher`)
  and `AppLinkConfigStore.swift` (load, save, watch) import only Foundation.
  `AppLinkRouter.destination` and "Test a link" both go through
  `AppLinkMatcher`, so keep matching logic there. A file that fails
  validation keeps the last good rules, and the window refuses to write
  while the file is invalid so it never overwrites hand edits.
- The file format is documented in the README for agents. A change to the
  schema needs a new `version`, a parser case, and README updates. The
  file is at version 4. Version 1, where the five seeded rules were in use
  whatever `order` said, version 2, which had no
  `requiresWindowOnCurrentSpace`, and version 3, which had it only in
  custom rules, are still read and are written back as 4.
- A rule with `requiresWindowOnCurrentSpace` opens in its app only when the
  app has a standard, unminimized window on the active Space of the display
  under the cursor; otherwise `AppLinkMatcher` passes it over, as it does a
  rule whose app is not installed. The window test is
  `DisplayLayout.visibleWindowFrames(of:on:)`, shared with the browser path
  in `BrowserManager.openInBrowser`, so keep the two on that one function.
  Only the Figma built-in sets it by default: Figma opens links in an
  existing window and macOS follows that window to its Space. Zoom and
  other apps that open a new window must not set it by default. "Test a
  link" and `app-links test` skip the window test.
- Every rule's row in the App Links list has a checkbox for
  `requiresWindowOnCurrentSpace`. A custom rule keeps it in the rule. A
  built-in rule's setting goes in the top-level
  `requiresWindowOnCurrentSpace` object (`AppLinkConfig.builtInWindowChecks`),
  and only when it differs from the code default, so an untouched rule
  follows the default in code. `AppLinkCatalog.isBuiltIn` ignores the flag,
  as it ignores `isEnabled`, so a changed built-in rule stays built-in.
- `bin/check-app-link-rules` checks the built-in patterns against sample
  URLs. `bin/check-app-link-config` checks parsing, validation, ordering,
  writing, matching, and the store (including reload when the file is
  replaced) against temp files. Run both after touching any of it, and add
  cases for the change.
- `PerSpaceLinkRouter app-links list|gallery|test|check|path` is handled in
  `AppDelegate.main()` by `AppLinksCommand` before `NSApplicationMain`, so
  it starts no window, status item, or updater. Only `argv[1] == "app-links"`
  takes that path. The commands only read. When the config file is absent,
  `list` and `test` read the app's UserDefaults, so give them a scratch file.
- Before adding a rule, check how the app's URL handler parses what it gets.
  Electron apps keep their handler in `Contents/Resources/app.asar` (or a
  downloaded module), which `strings` can search for `open-url`. Figma only
  accepts https URLs whose host is exactly `www.figma.com`; Discord only
  accepts the `discord:` scheme and routes on the path.
- Never log URLs or matched text. Errors from `NSWorkspace.open` can carry
  the URL, so log the domain and code only.

## Agent Workflow

- Work in a new git worktree on a branch. Never commit directly to `master`.
- Commit and push as you go.
- Open a PR (not a draft) for the review record.
- Verify the change with a local Release build, then merge the PR autonomously
  and delete the branch.

## Building

- Build locally with Xcode. There is no CI.
- The active developer directory may point at Command Line Tools. Prefix
  commands with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`
  instead of switching it, which needs sudo.
- Release build:
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project PerSpaceLinkRouter.xcodeproj -target PerSpaceLinkRouter -configuration Release build`
- The Set Version build phase stamps versions from git history:
  CFBundleShortVersionString from the latest tag and CFBundleVersion from the
  commit count. The placeholder values in `PerSpaceLinkRouter/Info.plist` are not the
  real ones.
- The app is ad-hoc signed with the hardened runtime and the entitlements in
  `PerSpaceLinkRouter-AdHoc.entitlements`: `automation.apple-events` and
  `cs.disable-library-validation`. Without the second one an ad-hoc build
  can't load Sparkle.framework, because the hardened runtime only loads
  libraries signed by the same team and an ad-hoc signature has no team.
  Developer ID builds use `PerSpaceLinkRouter.entitlements`, which leaves it
  out.
- Sparkle comes in as a Swift package. The Sign Sparkle build phase signs the
  framework and its helpers again with the build's identity. Xcode applies
  `OTHER_CODE_SIGN_FLAGS` to the embedded framework too, and the designated
  requirement below breaks the framework's signature.
- Only a build from `bin/release` updates itself. The script passes
  `SPARKLE_FEED_URL` and `SPARKLE_PUBLIC_KEY` to the build, which writes them
  into Info.plist. A plain build leaves both empty, and `AppUpdater` then
  never starts Sparkle.
- Ad-hoc signing normally keys TCC grants to the build's cdhash, so every
  rebuild would reset the Accessibility and Automation grants. To prevent
  that, `OTHER_CODE_SIGN_FLAGS` sets an explicit designated requirement,
  `designated => identifier "com.lubelski.PerSpaceLinkRouter"`, which any build of
  the app satisfies. Trade-off: any ad-hoc binary on this machine that claims
  the identifier inherits the grants. Signing with a real certificate
  (set `CODE_SIGN_IDENTITY` and remove the flag) is strictly stronger and
  supersedes this.
- If macOS prompts for Accessibility in a loop while System Settings shows
  the app as approved, the TCC entry is stale. Clear it with
  `tccutil reset Accessibility com.lubelski.PerSpaceLinkRouter` and grant again.

## Releasing

- `bin/release <version>` tags, builds, signs with Developer ID, notarizes,
  staples, zips, signs the update feed, pushes the tag, and creates the
  GitHub release with generated notes. The release has the zip and
  `appcast.xml`, the feed Sparkle reads from the latest release, so
  publishing a release ships the update to installed copies. `bin/release --check` reports what is missing.
  `--dry-run` does everything except tag and publish; `--adhoc` ad-hoc
  signs and skips notarization (Gatekeeper blocks such builds on other
  Macs, so only use it until the certificate exists).
- Tag before build is deliberate: the Set Version phase reads the newest
  tag. The script removes the tag if anything fails before publishing.
- Developer ID builds override `OTHER_CODE_SIGN_FLAGS` to `--timestamp`,
  dropping the ad-hoc designated-requirement workaround. Existing TCC grants
  still match because they were stored as
  `identifier "com.lubelski.PerSpaceLinkRouter"`.
- One-time setup, in order:
  1. Apple Developer Program membership on the Apple ID signed into Xcode.
  2. Xcode > Settings > Accounts > Manage Certificates > + > Developer ID
     Application. `security find-identity -v -p codesigning` should then
     list it.
  3. Notarization credentials, one of:
     - An App Store Connect API key, in `NOTARY_KEY_FILE`, `NOTARY_KEY_ID`,
       and `NOTARY_ISSUER_ID`, or in `~/.appstoreconnect/notary.conf` as
       three `KEY=VALUE` lines. This is the way to release with the screen
       locked or with no one at the Mac. The top of `bin/release` has the
       details.
     - An app-specific password from account.apple.com, stored for
       notarytool:
       `xcrun notarytool store-credentials PerSpaceLinkRouter --apple-id <id> --team-id <TEAM>`.
       It works for a person at the Mac. macOS does not open it while the
       screen is locked.
  4. `gh auth login` if needed.
  5. A Sparkle signing key in the Keychain, made with Sparkle's
     `generate_keys`. Its public half is in `bin/sparkle-public-key.txt`. It
     is the key AI Meter and Claude FM use. Back the private half up: without
     it, installed copies can't be updated.
- Sparkle compares `CFBundleVersion`, the commit count, so release from
  `master` only.

## TODO

- [x] Modernize the settings window UI. Done: SwiftUI `Form` with
  `.formStyle(.grouped)` hosted via `NSHostingController` in the AppKit
  lifecycle (`SettingsView.swift`), with permission/default-browser status
  rows, an activation delay stepper, and the dead `activateInNewWindow` /
  `activateInExistingWindow` defaults removed.
- [ ] Maybe: remove Safari Technology Preview support — not yet decided,
  don't do this without checking in. Touches:
  `Browsers/SafariTechnologyPreview.{h,m}`,
  `Browsers/SafariTechnologyPreviewSupport.h`,
  `PerSpaceLinkRouter-Bridging-Header.h`, `BrowserManager.swift` (bundle id
  constant, `supportedBrowsers`, `supportedBrowserOrder`), `project.pbxproj`,
  `bin/generate-scripting-bridge-headers`, and the README browser list.
- [ ] Add Firefox support. Firefox has no AppleScript/ScriptingBridge
  dictionary, so the `SBApplication` approach can't work. Candidate: a
  `Process`-based `Browser` implementation that execs
  `Firefox.app/Contents/MacOS/firefox --new-window <url>` / `--new-tab <url>`,
  which remotes into the running instance (the app is not sandboxed, so
  spawning is fine; never use `open -n` — Firefox profiles lock). The
  AX-based Space detection is browser-agnostic and needs no changes. Must
  verify before shipping: which window `--new-tab` targets when windows exist
  in multiple Spaces, and whether focus stealing respects the activation
  throttle.
- [x] Retake the README screenshots. Done: `images/settings.png` (SwiftUI
  settings window) and `images/menubar.png` (menu bar with the new glyph)
  replace the OpenHere-era `select-browser.png`.
