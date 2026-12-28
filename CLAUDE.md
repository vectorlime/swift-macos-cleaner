# Mac Cleaner

SwiftUI disk cleaner, macOS 27 only, no third-party dependencies. `CleanerCore/` is a Swift package that finds and removes things; `MacCleaner/` is the window.

## Commands

```sh
(cd CleanerCore && swift test)
xcodebuild -project MacCleaner.xcodeproj -scheme MacCleaner -configuration Release \
  -derivedDataPath build -destination "generic/platform=macOS" -quiet build
```

`./install.sh` builds the app and replaces `/Applications/MacCleaner.app`; run it only when asked.

Warnings are errors in both parts. Files added to `MacCleaner/` join the target by themselves; do not list them in `project.pbxproj`.

## Never run the app on real data

It deletes files permanently. To check the window, start the built binary (`build/Build/Products/Release/MacCleaner.app/Contents/MacOS/MacCleaner`, not with `open`) with:

- `HOME` set to a temporary directory filled with sample files;
- `SHELL` set to an executable script that prints `PATH=<stubs>:/usr/bin:/bin:/usr/sbin:/sbin`. The app asks the shell for `PATH`, so this is how fake tools get in;
- the argument `-projectFolders '("<temporary home>/Projects")'`. The settings are read from the real user even with another `HOME`, so without it the app searches the project folders the user has chosen. Do not change the settings in the window: they are saved for the real user.

`HOME` alone is not enough: simulators, containers and models are removed through `xcrun`, `podman`, `docker`, `ollama` and `rustup`, which reach the real ones. A tool without a stub is still found in `/opt/homebrew/bin` and other usual places. Stub them all, and make `xcode-select` exit with 1.

## Rules

- A new or changed removal rule needs a test in `CleanerCoreTests` for both what is removed and what must be kept. Use `Sandbox`; it provides the temporary home and fake tools.
- When a check cannot be done (a tool fails, git gives an error), keep the item.
- Before removal `DiskCleaner.remove` searches again and drops what has changed. Do not bypass it.
- `CleanerCore` has no interface texts: it returns cases such as `CleanItem.Label` and `Notice`, and `MacCleaner/Texts.swift` turns them into words.
- Every interface text needs a Russian translation in `Localizable.xcstrings`. The English text is the key.
- Keep `README.md` and `README.ru.md` in step.
