import SwiftUI

/// Display preferences only. The original frames, exported file and Activity
/// record never change. Older saved responses use this same rendering path.
struct SignatureQRCode: View {
    let frames: [String]
    let isPSBT: Bool
    let maxSide: CGFloat
    @Binding var displayedPayload: QRPayloadView?
    @EnvironmentObject private var store: AppStore
    @State private var format = Format.original
    @State private var interval = 250
    @State private var alternate: [String]?
    @State private var error: String?
    @State private var loading = false

    private enum Format: Int { case original = 0, animated = 180, lowDensity = 90 }

    init(frames: [String], isPSBT: Bool, maxSide: CGFloat, displayedPayload: Binding<QRPayloadView?> = .constant(nil)) {
        self.frames = frames
        self.isPSBT = isPSBT
        self.maxSide = maxSide
        _displayedPayload = displayedPayload
    }

    var body: some View {
        let visible = alternate ?? frames
        VStack(spacing: 12) {
            QRCodeView(frames: visible, maxSide: maxSide, interval: .milliseconds(interval))
            if isPSBT {
                VStack(spacing: 4) {
                    HStack {
                        Label("QR format", systemImage: "qrcode")
                        Spacer()
                        if loading { ProgressView().controlSize(.small) }
                        Picker("QR format", selection: $format) {
                            Text("Original").tag(Format.original)
                            if frames.count == 1 {
                                Text("Animated QR").tag(Format.animated)
                            }
                            Text("Low-density QR").tag(Format.lowDensity)
                        }
                        .accessibilityIdentifier("signature.qr.format")
                    }
                    if visible.count > 1 {
                        HStack {
                            Label("Playback speed", systemImage: "speedometer")
                            Spacer()
                            Picker("Playback speed", selection: $interval) {
                                Text(verbatim: "0.5×").tag(500)
                                Text(verbatim: "1×").tag(250)
                                Text(verbatim: "1.5×").tag(167)
                            }
                            .accessibilityIdentifier("signature.qr.speed")
                        }
                    }
                }
                .font(.subheadline)
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: maxSide)
                .task(id: format) { await changeFormat(format) }
                if let error { Callout(verbatim: error, tone: .warning) }
            }
        }
    }

    private func changeFormat(_ choice: Format) async {
        if choice == .original {
            alternate = nil; displayedPayload = nil; loading = false
            return
        }
        error = nil; loading = true
        do {
            let result = try await store.engine.run(operation: "reframePSBT", parameters: [
                "frames": frames, "fragmentLength": choice.rawValue
            ])
            guard !Task.isCancelled, format == choice else { return }
            guard let replacement = result["frames"] as? [String], !replacement.isEmpty,
                  let payload = QRPayloadView(result), payload.isPSBT else {
                throw AppIssue.message(String(localized: "Unable to encode signature response.", bundle: AppText.bundle))
            }
            alternate = replacement; displayedPayload = payload; loading = false
        } catch {
            guard !Task.isCancelled, format == choice else { return }
            self.error = error.localizedDescription
            format = .original
        }
    }
}
