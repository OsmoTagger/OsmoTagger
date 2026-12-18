fastlane documentation
----

# Installation

Make sure you have the latest version of the Xcode command line tools installed:

```sh
xcode-select --install
```

For _fastlane_ installation instructions, see [Installing _fastlane_](https://docs.fastlane.tools/#installing-fastlane)

# Available Actions

### release_status

```sh
[bundle exec] fastlane release_status
```

Read the iOS release, TestFlight builds and signing status for OsmoTagger

### create_store_profile

```sh
[bundle exec] fastlane create_store_profile
```

Create and install an iOS App Store profile for an existing distribution certificate

### metadata

```sh
[bundle exec] fastlane metadata
```



### beta

```sh
[bundle exec] fastlane beta
```

Archive OpenStreetEditor with the installed App Store profile and upload to TestFlight

### upload_beta

```sh
[bundle exec] fastlane upload_beta
```

Upload a signed OsmoTagger IPA and set What to Test without submitting for review

### screenshots

```sh
[bundle exec] fastlane screenshots
```



### register_new_device

```sh
[bundle exec] fastlane register_new_device
```

Register new device

### load_profiles

```sh
[bundle exec] fastlane load_profiles
```



### refresh_profiles

```sh
[bundle exec] fastlane refresh_profiles
```



----


## Mac

### mac register_new_device

```sh
[bundle exec] fastlane mac register_new_device
```

Register new device

### mac refresh_profiles

```sh
[bundle exec] fastlane mac refresh_profiles
```



### mac load_profiles

```sh
[bundle exec] fastlane mac load_profiles
```



----

This README.md is auto-generated and will be re-generated every time [_fastlane_](https://fastlane.tools) is run.

More information about _fastlane_ can be found on [fastlane.tools](https://fastlane.tools).

The documentation of _fastlane_ can be found on [docs.fastlane.tools](https://docs.fastlane.tools).
