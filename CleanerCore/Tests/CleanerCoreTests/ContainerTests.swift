import Testing

@testable import CleanerCore

struct ContainerTests {
    private static let podman = #"""
        case "$*" in
          ps*) echo "c1|old-db|postgres:16" ;;
          images*until=*) echo "i1|69.1 MB|docker.io/library/nginx:1" ;;
          images*dangling*) echo "i2|1.5 GB|<none>:<none>" ;;
          *) log "podman $*" ;;
        esac
        """#

    private static let docker = #"""
        now="$(date -u '+%Y-%m-%d %H:%M:%S +0000 UTC')" old="2020-01-01 00:00:00 +0000 UTC"
        case "$*" in
          --version) echo "Docker version 29.0.0" ;;
          ps*) echo "d1|old-web|web:1|exited|$old"
               echo "d2|new-web|web:1|exited|$now"
               echo "d3|live|live:1|running|$old" ;;
          inspect*) printf '%s\n' sha256:web sha256:web sha256:live ;;
          "image ls"*) echo "sha256:web|10MB|web:1|$old"
               echo "sha256:live|10MB|live:1|$old"
               echo "sha256:stale|1.5GB|stale:1|$old"
               echo "sha256:fresh|10MB|fresh:1|$now"
               echo "sha256:none|8.3kB|<none>:<none>|$now" ;;
          "system df"*) echo "Images|1GB (50%)"; echo "Build Cache|2GB" ;;
          *) log "docker $*" ;;
        esac
        """#

    @Test func podmanRemovesOldAndUntagged() async throws {
        let sandbox = try Sandbox(tools: ["podman": Self.podman])
        let findings = await sandbox.search(.containers)
        #expect(findings.notices == [.sharedLayers])
        #expect(findings.items.first?.size == 1_500_000_000)
        await sandbox.remove(findings, .containers).forEach { #expect($0 == .removed) }
        #expect(
            sandbox.log == [
                "podman rm c1", "podman rmi docker.io/library/nginx:1", "podman rmi i2",
            ])
    }

    @Test func dockerKeepsUsedAndFresh() async throws {
        let sandbox = try Sandbox(tools: ["docker": Self.docker])
        await sandbox.clean(.containers)
        #expect(
            sandbox.log == [
                "docker rm d1", "docker rmi stale:1", "docker rmi sha256:none",
                "docker builder prune --all --force",
            ])
    }

    @Test func podmanUnderTheNameOfDockerIsIgnored() async throws {
        let sandbox = try Sandbox(tools: ["docker": "echo podman version 5"])
        let findings = await sandbox.search(.containers)
        #expect(findings.items.isEmpty && findings.notices.isEmpty)
    }

    @Test func stoppedEngineIsReported() async throws {
        let sandbox = try Sandbox(tools: ["podman": "echo no connection >&2; exit 125"])
        #expect(
            await sandbox.search(.containers).notices == [
                .engineDown(engine: "podman", message: "no connection")
            ])
    }
}
