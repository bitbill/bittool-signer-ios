import SwiftUI
import UniformTypeIdentifiers

struct ActivityTab: View {
    @EnvironmentObject private var store: AppStore
    @State private var confirmClear = false

    private var sections: [(day: Date, receipts: [SigningReceipt])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: store.receipts) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in (day, grouped[day]!.sorted { $0.date > $1.date }) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.receipts.isEmpty {
                    ContentUnavailableView {
                        Label("No Signatures Yet", systemImage: "signature")
                    } description: {
                        Text("Signatures you create on this device are listed here. BitTool Signer never broadcasts transactions.")
                    }
                    .background(Palette.background)
                } else {
                    List {
                        ForEach(sections, id: \.day) { section in
                            Section(header: Text(section.day, format: .dateTime.weekday(.wide).month().day().year())) {
                                ForEach(section.receipts) { receipt in
                                    NavigationLink(value: receipt) { ActivityRow(receipt: receipt) }
                                        .accessibilityIdentifier("activity.row")
                                }
                            }
                        }
                        Section {
                        } footer: {
                            Text("A local record of signatures created on this device. Check broadcast and confirmation in your other wallet.")
                        }
                    }
                    .listStyle(.insetGrouped)
                    .listBottomInset()
                }
            }
            .navigationTitle("Activity")
            .navigationDestination(for: SigningReceipt.self) { ActivityDetailView(receipt: $0) }
            .toolbar {
                if !store.receipts.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Clear", role: .destructive) { confirmClear = true }
                            .accessibilityIdentifier("activity.clear")
                    }
                }
            }
            .confirmationDialog("Clear all activity?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear Activity", role: .destructive) { store.clearHistory() }
            } message: {
                Text("This only removes the local records. It does not affect any transaction.")
            }
            .onChange(of: store.securityEpoch) { _, _ in confirmClear = false }
        }
    }
}

private extension SigningReceipt {
    // The engine sometimes prefixes the amount with the exact title already
    // shown on the line above. Keep the signed amount and all other text.
    var activitySubtitle: String? {
        guard let summary, !summary.isEmpty else { return nil }
        let prefix = title + ": "
        return summary.hasPrefix(prefix) ? String(summary.dropFirst(prefix.count)) : summary
    }
}

private struct ActivityRow: View {
    @State private var asset: ActivityAsset?
    let receipt: SigningReceipt
    @EnvironmentObject private var store: AppStore

    var body: some View {
        HStack(spacing: 12) {
            ReceiptLogo(receipt: receipt, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: ReviewText.phrase(receipt.title)).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let asset {
                    HStack(spacing: 5) {
                        if let token = asset.token {
                            Image(systemName: "info.circle.fill").foregroundStyle(Color.accentColor)
                                .accessibilityLabel("Known token")
                            if receipt.activitySubtitle?.contains(token.symbol) == true {
                                Text("Known token")
                            } else {
                                Text(verbatim: token.symbol).fontWeight(.semibold)
                            }
                        } else if asset.kind == .token || asset.kind == .mint {
                            Text("Unlisted token")
                        } else if let id = asset.tokenID, asset.kind != .ambiguous {
                            Text(verbatim: "#" + AddressFormatter.short(id, leading: 4, trailing: 4))
                        } else {
                            Text(asset.addressLabel)
                        }
                        Text(verbatim: AddressFormatter.short(asset.address)).monospaced()
                            .layoutPriority(1)
                    }
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text(receipt.date, format: .dateTime.hour().minute())
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .task(id: receipt) {
            // Keep the journal's existing retention limits. Only visible rows
            // with a stored request need a review, including pre-upgrade records.
            asset = nil
            guard receipt.chain != .bitcoin, let json = receipt.requestJSON,
                  let review = try? await store.review(storedRequest: json, expecting: receipt.requestHash),
                  !Task.isCancelled, review.chain == receipt.chain else { return }
            asset = ActivityAsset(review)
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let summary = receipt.activitySubtitle { parts.append(summary) }
        if let id = receipt.walletID { parts.append(store.walletLabel(for: id)) }
        return parts.joined(separator: " · ")
    }
}

private extension ActivityAsset {
    var tokenIDLabel: LocalizedStringKey {
        kind == .ambiguous ? "Token ID or raw amount" : "Token ID"
    }

    var addressLabel: LocalizedStringKey {
        switch kind {
        case .token: "Token contract"
        case .mint, .nftMint: "Mint"
        case .assetID: "Asset ID"
        case .nft: "NFT contract"
        case .multiToken: "ERC-1155 contract"
        case .ambiguous: "Contract (NFT or token)"
        }
    }
}

private struct ActivityAssetSection: View {
    let asset: ActivityAsset

    var body: some View {
        Section {
            if let token = asset.token {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(verbatim: token.symbol).font(.headline)
                        Spacer()
                        Label("Known token", systemImage: "info.circle.fill")
                            .font(.subheadline).foregroundStyle(Color.accentColor)
                    }
                    Text(verbatim: token.name).font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("activity.knownToken")
            } else if asset.kind == .token || asset.kind == .mint {
                Label("Unlisted token", systemImage: "questionmark.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("activity.unlistedToken")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(asset.addressLabel).font(.subheadline).foregroundStyle(.secondary)
                CopyableAddress(address: asset.address, font: .callout)
            }
            .accessibilityIdentifier("activity.assetContract")
            if let items = asset.items {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Items").font(.subheadline).foregroundStyle(.secondary)
                    Text(verbatim: items).font(.callout.monospaced())
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .accessibilityIdentifier("activity.items")
            } else if let id = asset.tokenID {
                VStack(alignment: .leading, spacing: 6) {
                    Text(asset.tokenIDLabel)
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text(verbatim: id).font(.callout.monospaced())
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityLabel(ReviewDisplay.spokenTokenID(id))
                }
                .accessibilityIdentifier("activity.tokenId")
            }
        } header: {
            Text("Asset")
        }
    }
}

private struct ReceiptLogo: View {
    let receipt: SigningReceipt
    var size: CGFloat
    private var brand: NetworkBrand? {
        receipt.chain == .evm ? NetworkBrand.evm(chainID: receipt.chainID) : receipt.chain.primaryNetwork
    }

    var body: some View {
        if let brand {
            NetworkLogo(network: brand, size: size)
        } else {
            GenericNetworkLogo(size: size)
        }
    }
}

/// One signature as it was made: the metadata, the request that went in and the
/// signature that came out. The request is reviewed again on this device rather
/// than replayed from a stored summary, so the decoded fields are the same ones
/// the review screen showed, and the signature can be handed back to the wallet
/// that asked for it.
struct ActivityDetailView: View {
    let receipt: SigningReceipt
    @EnvironmentObject private var store: AppStore
    @State private var decoded: TransactionReview?
    @State private var decodeError: String?
    @State private var showingQR = false
    @State private var exporting = false
    @State private var exportError: String?

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    ReceiptLogo(receipt: receipt, size: 56)
                    Text(verbatim: ReviewText.phrase(receipt.title)).font(.title3.weight(.bold)).multilineTextAlignment(.center)
                    if let summary = receipt.activitySubtitle {
                        Text(summary).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    receipt.resultType.map { StatusPill(verbatim: ReviewText.phrase($0), systemImage: "checkmark.seal.fill", color: Palette.success) }
                        ?? StatusPill(text: "Signature created", systemImage: "checkmark.seal.fill", color: Palette.success)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            if let decoded, decoded.chain == receipt.chain, let asset = ActivityAsset(decoded) {
                ActivityAssetSection(asset: asset)
            }
            Section {
                LabeledContent("Date", value: receipt.date.formatted(date: .abbreviated, time: .standard))
                LabeledContent("Network", value: receipt.networkName ?? receipt.chain.name)
                if let id = receipt.walletID {
                    LabeledContent("Wallet", value: store.wallet(id) == nil ? String(localized: "Deleted wallet", bundle: AppText.bundle) : store.walletLabel(for: id))
                }
                if let fingerprint = receipt.masterFingerprint ?? receipt.walletID.flatMap({ store.publicMetadata(for: $0)?.masterFingerprint }) {
                    LabeledContent("Fingerprint", value: fingerprint.uppercased())
                }
                if let risk = receipt.riskLevel, risk != "normal" {
                    LabeledContent("Risk", value: risk == "high" ? String(localized: "High risk", bundle: AppText.bundle) : String(localized: "Review advised", bundle: AppText.bundle))
                }
            }
            Section {
                HashText(value: receipt.requestHash)
            } header: {
                Text("Request fingerprint")
            } footer: {
                Text("BitTool Signer does not broadcast. Whether this transaction was sent or confirmed is only known to your other wallet and the network.")
            }
            input
            output
            if !receipt.hasPayloads {
                Section {
                } footer: {
                    Text("The request and signature are kept for the \(SigningReceipt.payloadRetention) most recent signatures. This one is older, so only its summary remains.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .listBottomInset()
        .navigationTitle("Signature")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: receipt.id) { await decode() }
        .sheet(isPresented: $showingQR) {
            SignatureQRSheet(receipt: receipt)
                .networkBanner()
        }
        .fileExporter(isPresented: $exporting, document: SignedResponseDocument(text: receipt.responseText ?? ""),
                      contentType: .plainText, defaultFilename: "bittool-signer-signature") { result in
            if case .failure(let error) = result { exportError = error.localizedDescription }
        }
    }

    // MARK: Input

    @ViewBuilder private var input: some View {
        if let json = receipt.requestJSON {
            Section {
                if let decoded {
                    ForEach(Self.essentials(of: decoded)) { line in
                        LabeledContent(line.label) { Text(verbatim: line.value).multilineTextAlignment(.trailing) }
                    }
                    NavigationLink {
                        SignedRequestView(review: decoded, title: receipt.title)
                    } label: {
                        Label("All Decoded Fields", systemImage: "list.bullet.rectangle.portrait")
                    }
                    .accessibilityIdentifier("activity.decoded")
                } else if let decodeError {
                    Label(decodeError, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Palette.warning)
                } else {
                    HStack(spacing: 10) { ProgressView(); Text("Decoding again…").foregroundStyle(.secondary) }
                }
                PayloadDisclosure(title: "Request Payload", text: json, identifier: "activity.request")
            } header: {
                Text("Input")
            } footer: {
                Text("The exact request that was signed. It is decoded again on this device, and its fingerprint must still match the one above.")
            }
        }
    }

    /// The few decoded facts worth repeating in a list row. Everything else is
    /// one tap away, whole, in All Decoded Fields.
    struct Essential: Identifiable {
        let id: String
        let label: LocalizedStringKey
        let value: String
    }

    static func essentials(of review: TransactionReview) -> [Essential] {
        var lines = [Essential(id: "action", label: "Action", value: ReviewText.phrase(review.display?.action ?? review.title))]
        if let display = review.display {
            if let amount = display.amount {
                lines.append(Essential(id: "amount", label: "Amount",
                                       value: ReviewText.amountLine(amount, display.symbol)))
            }
            if let counterparty = display.counterparty {
                // The engine's own caption ("Spender", "Operator", "To").
                lines.append(Essential(id: "counterparty", label: LocalizedStringKey(display.counterpartyLabel ?? "To"),
                                       value: AddressFormatter.looksLikeAddress(counterparty)
                                        ? AddressFormatter.short(counterparty, leading: 6, trailing: 6) : counterparty))
            }
            if let fee = display.fee {
                // The same distinction the pre-sign review makes: an energy
                // budget is not a ceiling on the whole fee, so the history
                // never captions it as one either.
                let energy = display.feeKind == "energyBudget"
                lines.append(Essential(id: "fee", label: energy ? "Energy budget" : "Network fee",
                                       value: energy ? ReviewText.shortDecimal(fee) : fee))
            }
        }
        return lines
    }

    // MARK: Output

    @ViewBuilder private var output: some View {
        if receipt.responseText != nil || receipt.responseFrames?.isEmpty == false {
            Section {
                if receipt.responseFrames?.isEmpty == false {
                    Button { showingQR = true } label: {
                        Label("Show QR Code", systemImage: "qrcode")
                    }
                    .accessibilityIdentifier("activity.showQR")
                }
                if let text = receipt.responseText, !text.isEmpty {
                    Button { exporting = true } label: {
                        Label("Export as File", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("activity.export")
                    PayloadDisclosure(title: "Signature Payload", text: text, identifier: "activity.signature")
                }
                if let exportError {
                    Text(verbatim: exportError).font(.footnote).foregroundStyle(Palette.danger)
                }
            } header: {
                Text("Output")
            } footer: {
                Text("The signature exactly as it was produced. Showing it again creates nothing new: the same code can be scanned by the wallet that made the request.")
            }
        }
    }

    private func decode() async {
        guard let json = receipt.requestJSON, decoded == nil else { return }
        do { decoded = try await store.review(storedRequest: json, expecting: receipt.requestHash) }
        catch {
            if !(error is CancellationError) { decodeError = error.localizedDescription }
        }
    }
}

/// The stored request reviewed again, laid out exactly as the review screen
/// lays it out. Nothing here can be signed: it is a record, not a request.
private struct SignedRequestView: View {
    let review: TransactionReview
    let title: String

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ReviewOverview(review: review)
                ReviewDetailsCard(fields: review.fields)
            }
            .padding(.horizontal, Metrics.pagePadding)
            .padding(.bottom, 20)
            .readableWidth()
        }
        .background(Palette.background)
        .navigationTitle("Signed Request")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The signature QR again, for a wallet that did not finish scanning it.
private struct SignatureQRSheet: View {
    let receipt: SigningReceipt
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    SignatureQRCode(frames: receipt.responseFrames ?? [], isPSBT: receipt.chain == .bitcoin, maxSide: 320)
                        .padding(.top, 8)
                    Callout("This is the signature that was already created. Scanning it again signs nothing new.")
                }
                .padding(Metrics.pagePadding)
                .readableWidth(520)
            }
            .background(Palette.background)
            .navigationTitle("Signature")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
