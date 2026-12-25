import CleanerCore
import SwiftUI

/// Confirmation, progress and report of a removal.
struct RemovalSheet: View {
    @Environment(CleanerModel.self) private var model

    var body: some View {
        if let removal = model.removal {
            VStack(alignment: .leading, spacing: 12) {
                switch removal.stage {
                case .confirmation: confirmation(removal)
                case .running: progress(removal)
                case .finished: report(removal)
                }
            }
            .padding(20)
            .frame(width: 600, height: 420)
        }
    }

    @ViewBuilder
    private func confirmation(_ removal: CleanerModel.Removal) -> some View {
        Text("Delete \(removal.size.asSize)?").font(.title2).bold()
        Text("Files are deleted permanently, not moved to the Trash.")
            .foregroundStyle(.secondary)
        List(removal.entries) { entry in
            HStack {
                Text(entry.item.label.text).lineLimit(1).truncationMode(.middle)
                    .help(entry.item.label.text)
                Spacer()
                Text(entry.item.size > 0 ? entry.item.size.asSize : "—").monospacedDigit()
            }
        }
        HStack {
            Spacer()
            Button("Cancel", role: .cancel) { model.removal = nil }
                .keyboardShortcut(.cancelAction)
            Button("Delete", role: .destructive) { model.remove() }
                .buttonStyle(.borderedProminent)
                .tint(.red)
        }
    }

    @ViewBuilder
    private func progress(_ removal: CleanerModel.Removal) -> some View {
        let current = removal.entries.first { removal.outcomes[$0.id] == nil }
        Spacer()
        ProgressView(
            value: Double(removal.outcomes.count), total: Double(removal.entries.count)
        ) {
            Text("Deleting…").font(.title2).bold()
        } currentValueLabel: {
            Text(current?.item.label.text ?? "").lineLimit(1).truncationMode(.middle)
        }
        Spacer()
    }

    @ViewBuilder
    private func report(_ removal: CleanerModel.Removal) -> some View {
        Text("Done").font(.title2).bold()
        Text(
            "Free on disk: was \(removal.freeBefore.asSize), now \(removal.freeAfter.asSize)"
        ).monospacedDigit()
        if removedWithPodman(removal) {
            Text("To return the space to the disk, run: podman machine ssh sudo fstrim -a")
                .foregroundStyle(.secondary).textSelection(.enabled)
        }
        if removal.problems.isEmpty {
            Spacer()
        } else {
            List(removal.problems) { entry in
                VStack(alignment: .leading) {
                    Text(entry.item.label.text).lineLimit(1).truncationMode(.middle)
                    Text(removal.outcomes[entry.id]?.text ?? "").foregroundStyle(.secondary)
                    if entry.item.tool == "ollama", case .failed = removal.outcomes[entry.id] {
                        Text("ollama must be running: ollama serve").foregroundStyle(.secondary)
                    }
                }
                .textSelection(.enabled)
            }
        }
        HStack {
            Spacer()
            Button("Close") { model.finishRemoval() }.keyboardShortcut(.defaultAction)
        }
    }

    private func removedWithPodman(_ removal: CleanerModel.Removal) -> Bool {
        removal.entries.contains {
            $0.item.tool == "podman" && removal.outcomes[$0.id] == .removed
        }
    }
}
