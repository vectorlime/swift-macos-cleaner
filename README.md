# Mac Cleaner

[Русская версия](README.ru.md)

A disk cleaner for a developer Mac: SwiftUI, no third-party libraries. The search rules come from [lisp-macos-cleaner](https://github.com/vectorlime/lisp-macos-cleaner).

## Install

Requires macOS 27 and Xcode 27.

```sh
./install.sh
```

The script builds the application and puts it into Applications. Start it like any other: from Launchpad, Spotlight or the Dock. For development, open `MacCleaner.xcodeproj` and press ⌘R.

## What it cleans

| Group | What is removed |
|---|---|
| Mac | application caches and logs from 10 MB, browser caches, the Trash, old installers, iPhone firmware and backups |
| Projects | builds of Rust, Flutter, Java, Kotlin, C, C++, Zig, Nim, `node_modules`, Python caches |
| Developer tools | package caches, podman and docker containers, models, unneeded versions of Flutter, Rust and Node.js, old parts of Xcode and the Android SDK |

Projects are searched in `~/Projects`; other folders and a minimum age are set in Settings (⌘,).

## Safety

- Files are deleted permanently, not moved to the Trash, and only after confirmation.
- Everything is searched again before removal: what has changed or become needed is skipped.
- What a running program is using is skipped too.
- Build folders with files under git, container volumes, Xcode archives and `.venv` are never removed.
- The newest version of each Xcode and Android component is kept.

macOS protects the Trash and iPhone backups. To see them, give the application Full Disk Access in Privacy & Security settings. It will probably have to be given again after each reinstall, because the application has no Apple developer signature.

## Structure

- [CleanerCore](CleanerCore): search and removal, no interface.
- [MacCleaner](MacCleaner): the window and translations (English and Russian).

Tests run in a temporary directory with fake tools and never touch real files:

```sh
cd CleanerCore && swift test
```

## License

[MIT](LICENSE)
