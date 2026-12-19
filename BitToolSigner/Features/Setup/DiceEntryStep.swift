import SwiftUI

struct DiceEntryStep: View {
    @ObservedObject var model: WalletSetupModel
    @ObservedObject var rolls: DiceRolls
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingGuide = true
    @State private var showingDemo = false
    @State private var reviewing = false
    @State private var createRequested = false

    var body: some View {
        Group {
            if showingGuide && rolls.count == 0 {
                DiceGuide(length: rolls.length) { showingGuide = false }
            } else {
                entry
            }
        }
        .navigationTitle("Physical Dice (Advanced)")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(model.busy)
    }

    private var entry: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Roll a fair six-sided die and tap each result, including repeats. Never make up rolls. Anyone who guesses them can recover your phrase.")
                    Button {
                        reviewing = false
                        showingDemo = true
                    } label: {
                        Label("View Demo", systemImage: "play.circle")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("dice.guide.open")
                }
                Callout("Keep rolls private. Switching apps hides them. Going back or taking a screenshot clears them.", tone: .warning)
                VStack(spacing: 8) {
                    HStack {
                        Text(rolls.length == .twelve ? "12 words" : "24 words")
                        Spacer()
                        Text(verbatim: "\(rolls.count) / \(rolls.length.target)")
                            .monospacedDigit()
                            .accessibilityIdentifier("dice.progress")
                    }
                    .font(.headline)
                    ProgressView(value: Double(rolls.count), total: Double(rolls.length.target))
                        .accessibilityHidden(true)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                    ForEach(1...6, id: \.self) { face in
                        Button { rolls.append(face) } label: {
                            HStack {
                                Image(systemName: "die.face.\(face)").accessibilityHidden(true)
                                Text(verbatim: String(face))
                            }
                            .font(.title2.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("dice.face.\(face)")
                    }
                }
                .disabled(rolls.isComplete)
                HStack(spacing: 12) {
                    Button { reviewing.toggle() } label: {
                        SecretVisibilityLabel(revealed: reviewing)
                    }
                    .accessibilityIdentifier("dice.review")
                    Spacer()
                    Button { rolls.undo() } label: { Label("Delete", systemImage: "delete.backward") }
                        .accessibilityIdentifier("dice.undo")
                }
                .frame(minHeight: 44)
                .disabled(rolls.count == 0)
                if reviewing && rolls.count > 0 {
                    Text(verbatim: rolls.review)
                        .font(.body.monospaced()).environment(\.layoutDirection, .leftToRight)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardBackground()
                        .privacySensitive()
                        .accessibilityIdentifier("dice.digits")
                }
            }
            .disabled(model.busy)
            .padding(Metrics.pagePadding)
            .readableWidth()
        }
        .background(Palette.background)
        .bottomActionBar {
            if let error = model.error { Callout(verbatim: error, tone: .danger) }
            if rolls.needsConfirmation { patternWarning }
            Button { reviewing = false; createRequested = true } label: {
                ActionLabel("Create Recovery Phrase", busy: model.busy)
            }
            .prominentAction()
            .disabled(!rolls.canGenerate || model.busy)
            .accessibilityIdentifier("dice.create")
        }
        .confirmNetworkRisk(requested: $createRequested) { approval in
            model.networkApproval = approval
            model.startCreate(store: store, dice: rolls)
        }
        .onChange(of: rolls.count) { _, count in if count == 0 { reviewing = false } }
        .sheet(isPresented: $showingDemo) {
            NavigationStack {
                DiceGuide(length: rolls.length, resuming: true) { showingDemo = false }
                    .navigationTitle("Physical Dice (Advanced)")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showingDemo = false } }
                    }
            }
            .networkBanner()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { reviewing = false }
        }
        .onChange(of: store.securityEpoch) { _, _ in
            reviewing = false
            showingDemo = false
        }
        .onDisappear { reviewing = false }
        .recoveryScreenshotWarning { reviewing = false; rolls.clear() }
    }

    private var patternWarning: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("These rolls show a pattern. If you chose any numbers yourself, go back and start over.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                rolls.toggleConfirmation()
            } label: {
                Label("I used a physical die for every roll.",
                      systemImage: rolls.confirmedPhysicalRolls ? "checkmark.square.fill" : "square")
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("dice.confirmPhysical")
            .accessibilityAddTraits(rolls.confirmedPhysicalRolls ? .isSelected : [])
            .disabled(model.busy)
        }
        .padding(.horizontal, 14).padding(.top, 10)
        .background(Palette.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
