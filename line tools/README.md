# Preset checker

Select **Line tools** in Xcode and run the macOS command-line target. It reads the bundled `defaultPresets.xml` with the same parser as the iOS app and reports counts of categories, presets and reusable chunks. A parsing failure or a tag mapping that points to a missing preset produces a nonzero exit status.

The shared OSM structures conditionally compile their GLMap integration. Both targets build from the same sources.
