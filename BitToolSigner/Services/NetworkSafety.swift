import Combine
import Network
import SwiftUI

/// Reads local OS path changes only. A path isn't proof of Internet access,
/// and an unavailable path isn't proof that all radios have been turned off.
@MainActor
final class NetworkSafety: ObservableObject {
    enum Status: Equatable {
        case unknown, unavailable, connected

        init(_ status: NWPath.Status) {
            switch status {
            case .satisfied: self = .connected
            case .unsatisfied: self = .unavailable
            case .requiresConnection: self = .unknown
            @unknown default: self = .unknown
            }
        }

        var title: LocalizedStringKey {
            self == .connected ? "Network connection detected" : "Network status unknown"
        }
    }

    struct Snapshot {
        let status: Status
        let id = UUID()

        func requiresConfirmation(previous: UUID?) -> Bool {
            status != .unavailable && id != previous
        }
    }

    @Published private(set) var snapshot = Snapshot(status: .unknown)
    private var monitor: NWPathMonitor?

    func start() {
        guard monitor == nil else { return }
        #if DEBUG && targetEnvironment(simulator)
        let process = ProcessInfo.processInfo
        if process.arguments.contains("--bittool-signer-ui-tests"),
           let run = process.environment["BITTOOL_SIGNER_UI_TEST_RUN"], UUID(uuidString: run) != nil {
            snapshot = Snapshot(status: process.arguments.contains("--connected-fixture") ? .connected : .unavailable)
            return
        }
        #endif
        let observer = NWPathMonitor()
        monitor = observer
        observer.pathUpdateHandler = { [weak self, weak observer] path in
            // Delivery is serialized on main. Ignore late events after suspension.
            MainActor.assumeIsolated {
                guard let self, let observer, self.monitor === observer else { return }
                self.snapshot = Snapshot(status: Status(path.status))
            }
        }
        observer.start(queue: .main)
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
        snapshot = Snapshot(status: .unknown)
    }
}

private struct NetworkBanner: View {
    @EnvironmentObject private var network: NetworkSafety

    var body: some View {
        if network.snapshot.status == .connected {
            Label("Network connection detected", systemImage: "exclamationmark.triangle.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .frame(maxWidth: .infinity)
                .background(.orange.opacity(0.24), in: Rectangle())
                .background(Palette.background, in: Rectangle())
                // Center across the full window, including a side status area.
                .ignoresSafeArea(.container, edges: .horizontal)
                .accessibilityIdentifier("network.banner")
        }
    }
}

/// A request is a Boolean, never a closure capturing a password or mnemonic.
/// A setup flow can reuse its preceding confirmation only if the same path
/// observation is still current. Signing always requires fresh consent.
private struct NetworkConfirmation: ViewModifier {
    @EnvironmentObject private var network: NetworkSafety
    @EnvironmentObject private var store: AppStore
    @Binding var requested: Bool
    let previous: UUID?
    let onCancel: () -> Void
    let perform: (UUID?) -> Void
    @State private var showWarning = false
    @State private var epoch: UUID?

    func body(content: Content) -> some View {
        content
            .onChange(of: requested) { _, value in
                guard value else { return }
                requested = false
                let current = network.snapshot
                if current.requiresConfirmation(previous: previous) {
                    epoch = store.securityEpoch
                    showWarning = true
                } else {
                    perform(current.status == .unavailable ? nil : previous)
                }
            }
            .alert(network.snapshot.status.title, isPresented: $showWarning) {
                Button("Cancel", role: .cancel) { onCancel() }
                Button("Continue", role: .destructive) {
                    guard epoch == store.securityEpoch else { return }
                    perform(network.snapshot.id)
                }
            } message: {
                Text("For your security, disconnect Wi-Fi, cellular data and any wired network before continuing.")
            }
            .onChange(of: store.securityEpoch) { _, _ in reset() }
            .onDisappear { reset() }
    }

    private func reset() {
        epoch = nil
        requested = false
        showWarning = false
    }
}

extension View {
    func networkBanner() -> some View {
        // Reserve a separate row so a sheet's navigation bar cannot slide
        // under the warning when the system status area moves to one side.
        VStack(spacing: 0) {
            NetworkBanner()
            self
        }
    }

    func confirmNetworkRisk(requested: Binding<Bool>, previous: UUID? = nil,
                            onCancel: @escaping () -> Void = {},
                            perform: @escaping (UUID?) -> Void) -> some View {
        modifier(NetworkConfirmation(requested: requested, previous: previous, onCancel: onCancel, perform: perform))
    }
}
