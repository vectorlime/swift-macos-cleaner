import Foundation

/// Containers and images of podman and docker. Volumes are never touched.
extension Finder {
    private static let defaultContainerDays = 14

    private var containerDays: Int { days ?? Self.defaultContainerDays }

    func containers() async -> Findings {
        async let podman =
            environment.isInstalled("podman") ? podmanItems() : Findings()
        async let docker = isRealDocker() ? dockerItems() : Findings()
        return await podman + docker
    }

    /// False for podman under the name of docker.
    private func isRealDocker() async -> Bool {
        guard environment.isInstalled("docker") else { return false }
        let version = await environment.run("docker", ["--version"], mergeErrors: true)
        return !version.lines.contains { $0.localizedCaseInsensitiveContains("podman") }
    }

    private struct EngineError: Error {
        let notice: Notice
    }

    /// Output of the engine, split into fields.
    private func rows(
        _ engine: String, _ arguments: [String], fields: Int
    ) async throws(EngineError) -> [[String]] {
        let result = await environment.run(engine, arguments, mergeErrors: true)
        guard result.succeeded else {
            throw EngineError(
                notice: .engineDown(engine: engine, message: result.lines.first ?? ""))
        }
        return result.lines
            .map { $0.split(separator: "|", omittingEmptySubsequences: false).map(String.init) }
            .filter { $0.count == fields }
    }

    private func container(_ engine: String, id: String, name: String, image: String) -> CleanItem {
        CleanItem(
            label: .container(engine: engine, name: name, image: image),
            command: [engine, "rm", id])
    }

    private func image(_ engine: String, id: String, size: String, name: String) -> CleanItem {
        let reference = name.contains("<none>") ? id : name
        return CleanItem(
            label: .image(engine: engine, reference: reference), size: parseSize(size) ?? 0,
            command: [engine, "rmi", reference])
    }

    private func podmanItems() async -> Findings {
        let until = "until=\(24 * containerDays)h"
        do throws(EngineError) {
            var items = try await rows(
                "podman",
                [
                    "ps", "-a", "--filter", "status=exited", "--filter", "status=created",
                    "--filter", until, "--format", "{{.ID}}|{{.Names}}|{{.Image}}",
                ], fields: 3
            ).map { container("podman", id: $0[0], name: $0[1], image: $0[2]) }
            // Old unused images, plus untagged leftovers of rebuilds of any age.
            var images: [[String]] = []
            for filter in [until, "dangling=true"] {
                images += try await rows(
                    "podman",
                    [
                        "images", "--filter", filter, "--filter", "containers=false",
                        "--format", "{{.ID}}|{{.Size}}|{{.Repository}}:{{.Tag}}",
                    ], fields: 3)
            }
            items += images.uniqued().map { image("podman", id: $0[0], size: $0[1], name: $0[2]) }
            return Findings(items: items)
        } catch {
            return Findings(notices: [error.notice])
        }
    }

    private func isOldDate(_ text: String) -> Bool {
        daysSince(text).map { $0 >= containerDays } ?? false
    }

    /// Docker cannot filter containers by age or images by use, so it is done here.
    private func dockerItems() async -> Findings {
        do throws(EngineError) {
            let containers = try await rows(
                "docker",
                [
                    "ps", "-a", "--no-trunc", "--format",
                    "{{.ID}}|{{.Names}}|{{.Image}}|{{.State}}|{{.CreatedAt}}",
                ], fields: 5)
            var usedImages: Set<String> = []
            if !containers.isEmpty {
                usedImages = Set(
                    try await rows(
                        "docker",
                        ["inspect", "--type", "container", "--format", "{{.Image}}"]
                            + containers.map { $0[0] }, fields: 1
                    ).flatMap(\.self))
            }
            var items =
                containers
                .filter { ["exited", "created", "dead"].contains($0[3]) && isOldDate($0[4]) }
                .map { container("docker", id: $0[0], name: $0[1], image: $0[2]) }
            items += try await rows(
                "docker",
                [
                    "image", "ls", "--no-trunc", "--format",
                    "{{.ID}}|{{.Size}}|{{.Repository}}:{{.Tag}}|{{.CreatedAt}}",
                ], fields: 4
            )
            .filter {
                !usedImages.contains($0[0]) && ($0[2].contains("<none>") || isOldDate($0[3]))
            }
            .map { image("docker", id: $0[0], size: $0[1], name: $0[2]) }
            items += try await rows(
                "docker", ["system", "df", "--format", "{{.Type}}|{{.Reclaimable}}"], fields: 2
            )
            .filter { $0[0] == "Build Cache" }
            .compactMap { parseSize($0[1]) }
            .filter { $0 > 0 }
            .map { size in
                CleanItem(
                    label: .buildCache(engine: "docker"), size: size,
                    command: ["docker", "builder", "prune", "--all", "--force"]
                        + (days.map { ["--filter", "until=\(24 * $0)h"] } ?? []))
            }
            return Findings(items: items)
        } catch {
            return Findings(notices: [error.notice])
        }
    }
}
