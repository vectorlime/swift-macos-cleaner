import Foundation
import Testing

@testable import CleanerCore

struct VersionTests {
    @Test func parsing() {
        #expect(Version("android-37.0").numbers == [37, 0])
        #expect(Version("1.9").isOlder(than: Version("1.10")))
        #expect(Version("1").isOlder(than: Version("1.0")))
        #expect(!Version("2.0").isOlder(than: Version("2.0")))
        #expect(Finder.deviceSupportVersion("iPhone18,2 27.2.1 (24B156)").numbers == [27, 2, 1])
        #expect(Finder.deviceSupportVersion("17.0 (21A329)").numbers == [17, 0])
        #expect(parseSize("69.1 MB") == 69_100_000)
        #expect(parseSize("1GB (50%)") == 1_000_000_000)
        #expect(parseSize("0B") == 0)
        #expect(parseSize("unknown") == nil)
        #expect(daysSince("1970-01-01 00:00:00 +0000 UTC") ?? 0 > 20000)
        #expect(daysSince("yesterday") == nil)
    }

    private static let rustup = #"""
        case "$*" in
          "override list") echo "no overrides" ;;
          "toolchain list")
            echo "stable-aarch64-apple-darwin (active, default)"
            printf '%s-aarch64-apple-darwin\n' nightly nightly-2025-06-12 1.85 1.70 ;;
          *) log "rustup $*" ;;
        esac
        """#

    @Test func toolchains() async throws {
        let sandbox = try Sandbox(tools: ["rustup": Self.rustup])
        for name in ["stable", "nightly", "nightly-2025-06-12", "1.85", "1.70"] {
            try sandbox.directories(".rustup/toolchains/\(name)-aarch64-apple-darwin")
        }
        for name in ["v16.20.2", "v18.20.4", "v20.1.0", "v22.3.0", "v23.2.0"] {
            try sandbox.directories(".nvm/versions/node/" + name)
        }
        try sandbox.directories("fvm/versions/3.1.0", "fvm/versions/3.2.0")
        try sandbox.file("Projects/mobile/.fvmrc", #"{ "flutter": "3.1.0" }"#)
        try sandbox.file(".nvm/alias/default", "23.2.0\n")
        try sandbox.file("Projects/js/.nvmrc", "22\n")
        try sandbox.file("Projects/js/package.json", #"{ "engines": { "node": ">=18.0" } }"#)
        try sandbox.file("Projects/app/rust-toolchain.toml", #"channel = "1.85""#)
        try sandbox.file("Projects/app/check.sh", "cargo +nightly-2025-06-12 fmt")

        let findings = await sandbox.search(.sdk)
        #expect(
            findings.labels == [
                .path("~/fvm/versions/3.2.0"),
                .path("~/.rustup/toolchains/nightly-aarch64-apple-darwin"),
                .path("~/.rustup/toolchains/1.70-aarch64-apple-darwin"),
                .path("~/.nvm/versions/node/v16.20.2"), .path("~/.nvm/versions/node/v20.1.0"),
            ])
        #expect(findings.notices.isEmpty)
        await sandbox.remove(findings, .sdk).forEach { #expect($0 == .removed) }
        #expect(
            sandbox.log == [
                "rustup toolchain uninstall nightly-aarch64-apple-darwin",
                "rustup toolchain uninstall 1.70-aarch64-apple-darwin",
            ])

        try sandbox.file("Projects/js/.nvmrc", "lts/*\n")
        try sandbox.directories(".nvm/versions/node/v16.20.2")
        let names = await sandbox.search(.sdk).items.compactMap(\.path)
        #expect(!names.contains { $0.contains(".nvm") })
    }

    private static let xcrun = #"""
        runtime() { # id, platform, version, deletable
          echo "\"$1\": {\"deletable\": $4, \"identifier\": \"$1\", \"sizeBytes\": 1073741824,"
          echo "\"lastUsedAt\": \"2026-01-01T00:00:00Z\", \"version\": \"$3\","
          echo "\"runtimeIdentifier\": \"com.apple.CoreSimulator.SimRuntime.$2-${3/./-}\"}"
        }
        case "$*" in
          "simctl runtime list -j")
            echo "{"
            runtime R-IOS-9 iOS 9.3 true; echo ,
            runtime R-IOS-26 iOS 26.5 true; echo ,
            runtime R-IOS-LOCKED iOS 8.0 false; echo ,
            runtime R-TV-18 tvOS 18.0 true
            echo "}" ;;
          "simctl list devices unavailable -j")
            echo '{"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-15-0": [{'
            echo '"udid": "11111111-2222-3333-4444-555555555555", "isAvailable": false,'
            echo '"name": "iPad Pro (M5)"}]}}' ;;
          *) log "xcrun $*" ;;
        esac
        """#

    @Test func xcode() async throws {
        let sandbox = try Sandbox(tools: ["xcrun": Self.xcrun, "xcode-select": "exit 0"])
        let support = "Library/Developer/Xcode/iOS DeviceSupport"
        let id = "11111111-2222-3333-4444-555555555555"
        try sandbox.directories(
            support + "/iPhone18,2 9.3.1 (13E238)", support + "/iPhone12,1 27.2 (24B1)",
            "Library/Developer/CoreSimulator/Devices/" + id)
        let findings = await sandbox.search(.xcode)
        #expect(
            findings.labels == [
                .path("~/\(support)/iPhone18,2 9.3.1 (13E238)"),
                .simulatorSystem(platform: "iOS", version: "9.3"), .simulator("iPad Pro (M5)"),
            ])
        await sandbox.remove(findings, .xcode).forEach { #expect($0 == .removed) }
        #expect(sandbox.log == ["xcrun simctl runtime delete R-IOS-9", "xcrun simctl delete \(id)"])
        #expect(!sandbox.exists(support + "/iPhone18,2 9.3.1 (13E238)"))
    }

    @Test func android() async throws {
        let sandbox = try Sandbox()
        let sdk = "Library/Android/sdk"
        for name in ["33", "34", "35", "36", "37.0"] {
            try sandbox.directories("\(sdk)/platforms/android-\(name)")
        }
        for name in ["9.1.1", "27.0.1", "28.0.1", "30.0.1"] {
            try sandbox.directories("\(sdk)/ndk/\(name)")
        }
        let images = sdk + "/system-images"
        try sandbox.directories(
            images + "/android-35/google/arm64", images + "/android-36/google/arm64")
        try sandbox.file(
            "Projects/mobile/android/app/build.gradle",
            "compileSdkVersion 33 // 134\nversion = \"0.4.34\"\n")
        try sandbox.file(
            "fvm/versions/3.1.0/packages/flutter_tools/gradle/flutter.kt",
            #"compileSdk = 36; ndkVersion = "27.0.1""#)
        try sandbox.file(
            ".android/avd/new.avd/config.ini",
            "image.sysdir.1=system-images/android-36/google/arm64/")
        try sandbox.directories(".android/avd/old.avd")
        try sandbox.files(".android/avd/old.ini", ".android/avd/new.ini")
        try sandbox.makeOld(".android/avd/old.avd")

        let findings = await sandbox.search(.android)
        #expect(
            findings.labels == [
                .emulator("old"), .path("~/\(images)/android-35/google/arm64"),
                .path("~/\(sdk)/platforms/android-34"), .path("~/\(sdk)/platforms/android-35"),
                .path("~/\(sdk)/ndk/9.1.1"), .path("~/\(sdk)/ndk/28.0.1"),
            ])
        await sandbox.remove(findings, .android).forEach { #expect($0 == .removed) }
        #expect(!sandbox.exists(".android/avd/old.avd") && !sandbox.exists(".android/avd/old.ini"))
        #expect(sandbox.exists(".android/avd/new.avd") && sandbox.exists("\(sdk)/ndk/27.0.1"))
    }

    @Test func unknownProjectsGiveAWarning() async throws {
        let sandbox = try Sandbox()
        try sandbox.directories("fvm/versions/3.2.0")
        for roots in [[], [sandbox.home + "/missing"]] {
            let options = SearchOptions(roots: roots)
            #expect(
                await sandbox.search(.sdk, options: options).notices == [.projectsNotChecked])
        }
    }
}
