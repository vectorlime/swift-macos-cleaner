import Foundation

/// Outdated parts of Xcode, old simulators.
extension Finder {
    private static let xcodeUsage = CleanItem.Usage.process(["-x", "Xcode|xcodebuild|Simulator"])

    func xcodeParts() async -> Findings {
        // Debug files of connected devices, one directory for each system version.
        var items = ["iOS", "watchOS", "tvOS", "visionOS"].flatMap { platform in
            Files.subdirectories(
                environment.inHome("Library/Developer/Xcode/\(platform) DeviceSupport")
            )
            .outdated { Self.deviceSupportVersion($0.baseName) }
            .map { item($0, usage: Self.xcodeUsage) }
        }
        // Without developer tools xcrun would offer to install them.
        if await environment.run("xcode-select", ["-p"]).succeeded {
            items += await simulatorSystems()
            items += await orphanSimulators()
        }
        return Findings(items: items)
    }

    /// Version from "iPhone18,2 27.2.1 (24B156)" and "17.0 (21A329)".
    static func deviceSupportVersion(_ name: String) -> Version {
        Version(name.split(separator: " ").first { $0.contains(".") && $0.first?.isNumber == true } ?? "")
    }

    private func simctl<Value: Decodable>(_ arguments: [String], as type: Value.Type) async -> Value? {
        let result = await environment.run("xcrun", ["simctl"] + arguments)
        guard result.succeeded else { return nil }
        return try? JSONDecoder().decode(type, from: Data(result.lines.joined(separator: "\n").utf8))
    }

    private struct Runtime: Decodable {
        let identifier: String
        let runtimeIdentifier: String
        let version: String
        let deletable: Bool
        let sizeBytes: Int64?
        let lastUsedAt: String?

        /// "iOS" from "com.apple.CoreSimulator.SimRuntime.iOS-26-5".
        var platform: String {
            let name = runtimeIdentifier.split(separator: ".").last ?? ""
            return String(name.prefix { $0 != "-" })
        }
    }

    private func simulatorSystems() async -> [CleanItem] {
        let runtimes = await simctl(["runtime", "list", "-j"], as: [String: Runtime].self) ?? [:]
        return Dictionary(grouping: runtimes.values.filter(\.deletable), by: \.platform)
            .values.flatMap { $0.outdated { Version($0.version) } }
            .map { runtime in
                CleanItem(
                    label: .simulatorSystem(platform: runtime.platform, version: runtime.version),
                    size: runtime.sizeBytes ?? 0, age: runtime.lastUsedAt.flatMap(daysSince),
                    usage: Self.xcodeUsage,
                    command: ["xcrun", "simctl", "runtime", "delete", runtime.identifier])
            }
    }

    private struct DeviceList: Decodable {
        struct Device: Decodable {
            let udid: String
            let name: String
            let isAvailable: Bool
        }
        let devices: [String: [Device]]
    }

    /// Simulators whose system is no longer installed.
    private func orphanSimulators() async -> [CleanItem] {
        let list = await simctl(["list", "devices", "unavailable", "-j"], as: DeviceList.self)
        return (list?.devices.values.flatMap(\.self) ?? [])
            .filter { !$0.isAvailable }
            .compactMap { device in
                let path = environment.inHome("Library/Developer/CoreSimulator/Devices/\(device.udid)")
                guard Files.isDirectory(path) else { return nil }
                return item(
                    path, label: .simulator(device.name), usage: Self.xcodeUsage,
                    command: ["xcrun", "simctl", "delete", device.udid])
            }
    }
}

/// Old emulators and outdated parts of the Android SDK.
extension Finder {
    private static let unusedEmulatorDays = 30
    private static let emulatorUsage = CleanItem.Usage.process(["-f", "qemu-system"])
    private static let gradleFiles = [
        "*.gradle", "*.kts", "*.kt", "*.groovy", "*.versions.toml", "*.properties", "*.yml",
        "*.yaml",
    ]

    func androidParts() async -> Findings {
        let sdk = environment.inHome("Library/Android/sdk")
        async let emulators = oldEmulators()
        async let images = systemImages(sdk)
        let components = await ["platforms", "sources", "build-tools", "ndk", "cmake"]
            .flatMap { kind in
                Files.subdirectories(sdk.appending(component: kind))
                    .outdated { Version($0.baseName) }
            }
            .concurrentFilter { await !isComponentNeeded($0.baseName) }
            .map { item($0, usage: Self.javaUsage) }
        return Findings(items: await emulators + images + components)
    }

    /// Build scripts of installed Flutter versions; they choose SDK versions for projects.
    func flutterGradleDirectories() -> [String] {
        var installations = Files.subdirectories(environment.inHome("fvm/versions"))
        if let flutter = environment.locate("flutter") {
            let program = URL(filePath: flutter).resolvingSymlinksInPath().path
            installations.append(program.parentPath.parentPath)
        }
        return installations.map { $0.appending(component: "packages/flutter_tools/gradle") }
            .filter(Files.exists)
    }

    /// True when a project mentions the version of the SDK component.
    private func isComponentNeeded(_ name: String) async -> Bool {
        let prefix = "android-"
        guard name.hasPrefix(prefix) else {
            return await isMentioned(
                "(^|[^0-9.])\(name.regexQuoted)([^0-9]|$)", in: ["*.sh"] + Self.gradleFiles)
        }
        guard let major = Version(name).numbers.first else { return true }
        // A bare number says nothing, so this looks for "compileSdk = 35" and the like.
        // Projects write 37 for android-37.0 as well.
        let version = String(name.dropFirst(prefix.count)).regexQuoted
        return await isMentioned(
            "(sdk|release|android).*[^0-9.](\(version)|\(major))([^0-9]|$)", in: Self.gradleFiles)
    }

    private func virtualDevices() -> [String] {
        Files.subdirectories(environment.inHome(".android/avd")).filter { $0.hasSuffix(".avd") }
    }

    private func oldEmulators() async -> [CleanItem] {
        await virtualDevices()
            .concurrentFilter { path in
                await Blocking.run { Files.ageInDays(path, $0) } >= days ?? Self.unusedEmulatorDays
            }
            .map { path in
                let name = String(path.dropLast(".avd".count))
                return item(
                    path, label: .emulator(name.baseName), usage: Self.emulatorUsage,
                    command: ["/bin/rm", "-rf", "--", path, name + ".ini"])
            }
    }

    /// Emulator systems that no emulator refers to.
    private func systemImages(_ sdk: String) async -> [CleanItem] {
        // Checked again before removal: an emulator may have been created.
        let isUsed: @Sendable (String) -> Bool = { path in
            let relative = String(path.dropFirst(sdk.count + 1))
            return virtualDevices().contains {
                Files.text($0.appending(component: "config.ini")).contains(relative)
            }
        }
        return Files.subdirectories(sdk.appending(component: "system-images"))
            .flatMap(Files.subdirectories).flatMap(Files.subdirectories)
            .filter { !isUsed($0) }
            .map { path in
                var item = item(path, usage: Self.emulatorUsage)
                item.isValid = { !isUsed(path) }
                return item
            }
    }
}
