#if canImport(SwiftUI)
import SwiftUI
import Combine
import NumenRuntime
import NumenCore
import NumenNetwork

/// SwiftUI debug dashboard that subscribes to `DebugDashboardRecorder` and renders live metrics.
@MainActor
public struct DebugDashboardView: View {
    @StateObject private var viewModel: DebugDashboardViewModel
    @State private var entitySort: EntitySort = .id

    public init(recorder: DebugDashboardRecorder) {
        _viewModel = StateObject(wrappedValue: DebugDashboardViewModel(recorder: recorder))
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            ScrollView {
                VStack(spacing: 12) {
                    entityPanel
                    snapshotPanel
                    networkPanel
                    timelinePanel
                }
            }
        }
        .padding()
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Debug Dashboard")
                    .font(.title2).bold()
                Text("Tick \(viewModel.state.lastTick?.rawValue ?? 0) • Updated \(viewModel.state.lastUpdatedAt.formatted(date: .omitted, time: .standard))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle(isOn: $viewModel.isEnabled) {
                Text("Live")
            }
            .toggleStyle(.switch)
            .onChange(of: viewModel.isEnabled) { _, newValue in
                viewModel.setEnabled(newValue)
            }
        }
    }

    private var entityPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Entities (\(viewModel.state.entities.count))")
                    .fontWeight(.semibold)
                Spacer()
                Picker("Sort", selection: $entitySort) {
                    Text("ID").tag(EntitySort.id)
                    Text("Components").tag(EntitySort.components)
                }
                .pickerStyle(.segmented)
            }
            Divider()
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(sortedEntities(), id: \.id) { row in
                    HStack {
                        Text("E#\(row.id.rawValue)").monospaced()
                        Spacer()
                        Text("\(row.componentCount) components").foregroundStyle(.secondary)
                        if row.hasDebugOverlay { Tag("debug") }
                    }
                    .font(.subheadline)
                }
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
    }

    private var snapshotPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Snapshots")
                .font(.headline)
            Divider()
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(viewModel.state.snapshots.reversed(), id: \.tick) { snapshot in
                    HStack(spacing: 12) {
                        Text("T#\(snapshot.tick.rawValue)").monospaced()
                        Text(snapshot.reason).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(snapshot.entityCount) entities • \(snapshot.componentCount) comps")
                        Text(byteLabel(snapshot.payloadBytes))
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
    }

    private var networkPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Network")
                .font(.headline)
            Divider()
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(Array(viewModel.state.network.enumerated()), id: \.0) { _, row in
                    HStack(spacing: 12) {
                        Text(row.peerLabel).bold()
                        Text(row.role.rawValue)
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.blue.opacity(0.12)))
                        Spacer()
                        Text(row.state.description)
                        if let latency = row.latencyP95Millis {
                            Text("p95 \(latency, format: .number.precision(.fractionLength(1))) ms")
                        }
                        if let jitter = row.jitterMillis {
                            Text("jitter \(jitter, format: .number.precision(.fractionLength(1))) ms")
                        }
                        if let loss = row.packetLoss {
                            Text("loss \(loss, format: .percent)")
                                .foregroundStyle(loss > 0 ? .orange : .secondary)
                        }
                    }
                    .font(.subheadline)
                }
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
    }

    private var timelinePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tick Timeline")
                .font(.headline)
            Divider()
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(viewModel.state.timeline.suffix(20), id: \.frameIndex) { sample in
                    HStack(spacing: 12) {
                        Text("F#\(sample.frameIndex)").monospaced()
                        Text("ticks: \(sample.processedTicks)")
                        Text("lag: \(SimTime(rawValue: sample.lagMicros).millisecondsLabel) ms")
                        if sample.warnings.isEmpty == false {
                            Text(sample.warnings.map { $0.label }.joined(separator: ", "))
                                .foregroundStyle(.orange)
                                .font(.caption)
                        }
                    }
                    .font(.subheadline)
                }
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
    }

    private func sortedEntities() -> [DebugDashboardState.EntityRow] {
        switch entitySort {
        case .id:
            return viewModel.state.entities.sorted { $0.id.rawValue < $1.id.rawValue }
        case .components:
            return viewModel.state.entities.sorted { lhs, rhs in
                if lhs.componentCount == rhs.componentCount {
                    return lhs.id.rawValue < rhs.id.rawValue
                }
                return lhs.componentCount > rhs.componentCount
            }
        }
    }

    private func byteLabel(_ bytes: Int) -> String {
        if bytes > 1_000_000 { return String(format: "%.1f MB", Double(bytes) / 1_000_000.0) }
        if bytes > 1_000 { return String(format: "%.1f KB", Double(bytes) / 1_000.0) }
        return "\(bytes) B"
    }
}

@MainActor
final class DebugDashboardViewModel: ObservableObject {
    @Published var state: DebugDashboardState = .empty
    @Published var isEnabled: Bool = false

    private let recorder: DebugDashboardRecorder
    private var streamTask: Task<Void, Never>?

    init(recorder: DebugDashboardRecorder) {
        self.recorder = recorder
        streamTask = Task {
            let enabled = await recorder.isEnabled()
            await MainActor.run { self.isEnabled = enabled }
            let stream = await recorder.stream()
            for await next in stream {
                await MainActor.run {
                    self.state = next
                }
            }
        }
    }

    func setEnabled(_ enabled: Bool) {
        Task { await recorder.setEnabled(enabled) }
        isEnabled = enabled
    }

    deinit {
        streamTask?.cancel()
    }
}

private enum EntitySort: String, CaseIterable { case id, components }

private extension RuntimeLoopSample.Warning {
    var label: String {
        switch self {
        case let .overrun(by): return "overrun +\(by.rawValue)µs"
        case let .clampedTickBudget(processed): return "clamped x\(processed)"
        case let .clockDrift(by): return "drift \(by.rawValue)µs"
        }
    }
}

private extension NetworkConnectionState {
    var description: String {
        switch self {
        case .idle: return "idle"
        case .connecting: return "connecting"
        case .connected: return "connected"
        case .disconnecting: return "disconnecting"
        case .disconnected: return "disconnected"
        }
    }
}

private extension SimTime {
    var milliseconds: Double { Double(rawValue) / 1000.0 }
    var millisecondsLabel: String { String(format: "%.2f", milliseconds) }
}

private struct Tag: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.caption2).bold()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.orange.opacity(0.16)))
    }
}
#endif
