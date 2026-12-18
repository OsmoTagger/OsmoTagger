# OsmoTagger

## Discussion and help

* You can ask all questions and suggestions in the OsmoTagger [telegram chat](https://t.me/OsmoTagger_chat).
* You can follow the news in the [telegram channel](https://t.me/OsmoTagger).
* You can create an issue in the repository using the [link](https://github.com/OsmoTagger/OsmoTagger/issues).

## Resources

OsmoTagger is an open-source project for editing OpenStreetMap maps on iOS, utilizing the fast and powerful [GLMap framework](https://globus.software) for displaying OpenStreetMap maps.

* Explore the [GLMap documentation](https://globus.software/docs/objc/api/latest/index.html) to familiarize yourself with its features.
* Find the OpenStreetMap API documentation [here](https://wiki.openstreetmap.org/wiki/API_v0.6).

## Build and run

Open `OsmoTagger.xcodeproj` and select the **OpenStreetEditor** scheme. Xcode resolves GLMap and XMLCoder using the shared Swift package lockfile. The app targets iOS 15.2 and later. The hosted tests target iOS 17 and later.

A build without credentials displays the bundled overview map and can use local presets and drafts. **Load area** requests editable data from the selected OpenStreetMap server. Detailed GLMap tiles require a map key. Signing in and publishing require an OAuth application.

### Optional credentials

Create `OsmoTagger/Config.local.xcconfig` next to `Config.xcconfig`. Copy only the settings you use, replacing the example values. The local file is ignored by Git. Values are included in the built app and can be read from it.

```xcconfig
GLMAP_API_KEY = your_map_key
OSM_CLIENT_ID = your_production_client_id
OSM_CLIENT_SECRET = your_production_client_secret
OSM_DEV_CLIENT_ID = your_test_client_id
OSM_DEV_CLIENT_SECRET = your_test_client_secret
```

If upgrading from `ApiKeys.swift`, the corresponding fields in order are `glAPIKey`, `prodClienID`, `prodClientSecret`, `devClientID` and `devClientSecret`. The app no longer compiles a file from the developer’s Downloads folder.

* Obtain a key from the [GLMap developer portal](https://user.getyourmap.com/).
* Register separate OAuth applications for [OpenStreetMap](https://www.openstreetmap.org/oauth2/applications) and the [test server](https://master.apis.dev.openstreetmap.org/oauth2/applications) as needed. The app requests `read_prefs` and `write_api` and uses `https://osmotagger.github.io/oauth2/` as its redirect URI. Forks using a different app identifier must configure universal links for that identifier and keep the redirect URI, callback and Associated Domains entitlement in sync.

The app moves each server’s existing OAuth token from UserDefaults to the iOS Keychain when that account is first accessed. Signing out removes the token for that server.

### Local changes

The Changes tray lists edits stored on this device. Tap the circle beside each row to include or exclude it from publication. To discard an edit or restore an object marked for deletion, swipe its row. Resolve pending changes before switching between the production and test servers.

The first successful write migrates `savedNodes.data` and `deletedNodes.data` to `pendingChanges.json` in Documents. Legacy files are preserved. Older builds will see the old state if you downgrade. Back up the app’s Documents directory before switching builds.

### Tests

Run **Product → Test** or substitute an installed simulator name in this command.

```sh
xcodebuild -project OsmoTagger.xcodeproj -scheme OpenStreetEditor \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
```

Publication tests use temporary draft directories, local OSM fixtures and simulated API responses. They do not publish changes.
