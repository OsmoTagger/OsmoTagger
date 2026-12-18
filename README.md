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

### Editing tags

Tap a tag to edit its value in place. Preset fields keep their keys even when the value is empty. Use **Add tag** for a new key and value. Tap a suggestion to fill a field, the checkmark to save or the cross to cancel. Swipe a tag to remove it.

**Presets** shows recent choices for the selected object type. Search by name, a synonym such as `coffee shop` or a tag such as `amenity=cafe`. Defaults fill missing tags. The editor asks before replacing an existing value with a fixed preset tag.

Undo and redo work across the editor and preset screens while the same object stays open. Applying a preset counts as one step. The app keeps up to 50 steps in memory and saves the resulting edits on the device.

### Opening hours

Tap **Opening hours** in a preset or the tag list, or choose `opening_hours` when adding a tag. Start with a template and tap the days that share the same hours. To give Saturday different hours, deselect it from its current group and add a schedule for the remaining days. Use local clock times at the place. An end time earlier than the start continues into the next day. **Add a break** splits a daytime period into two editable periods.

The editor previews the resulting tag and supports **24/7**, closed days and **Closed on public holidays** (`PH off`). **Save** records the entire edit as one undo step. **Cancel** leaves the tag untouched.

Seasonal rules, solar times, comments and other expressions that cannot be represented safely open in **OSM text**. The editor preserves the original text until you make an edit. Review manual syntax before saving. The app does not validate the full OSM grammar.

### Local changes

The **Changes** tray lists edits stored on this device. Tap a row to compare the original and new tags. Use the arrow beside a tag to revert that change, the map button to locate the object or **Edit tags** to continue editing. For an object marked for deletion, use **Undo deletion** to restore it.

Tap the circle beside each row to include or exclude it from publication. Swipe its row to discard the entire edit. Resolve pending changes before switching between the production and test servers.

The first successful write migrates `savedNodes.data` and `deletedNodes.data` to `pendingChanges.json` in Documents. Legacy files are preserved. Older builds will see the old state if you downgrade. Back up the app’s Documents directory before switching builds.

### Tests

Run **Product → Test** or substitute an installed simulator name in this command.

```sh
xcodebuild -project OsmoTagger.xcodeproj -scheme OpenStreetEditor \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
```

Publication tests use temporary draft directories, local OSM fixtures and simulated API responses. They do not publish changes.
