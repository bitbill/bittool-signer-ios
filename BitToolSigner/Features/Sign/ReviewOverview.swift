import SwiftUI

/// Signing and Activity use the same risk ordering and translations.
struct ReviewOverview: View {
    let review: TransactionReview

    var body: some View {
        let groups = ReviewWarningGroups(review)
        VStack(spacing: 10) {
            ReviewSummaryCard(review: review)
            ForEach(groups.critical.indices, id: \.self) { index in
                Callout(verbatim: ReviewText.sentence(groups.critical[index]), tone: .danger)
                    .accessibilityIdentifier("review.critical.\(index)")
            }
            ForEach(groups.warnings.indices, id: \.self) { index in
                Callout(verbatim: ReviewText.sentence(groups.warnings[index]), tone: .warning)
                    .accessibilityIdentifier("review.warning.\(index)")
            }
            // Spenders already identified beside the recipient need no second card.
            if let contract = review.contract, !ReviewSummaryCard.showsNotice(for: review) {
                ContractNotice(contract: contract)
            }
            if !groups.notes.isEmpty {
                ReviewNotes(notes: groups.notes)
                    .id(review.requestHash)
            }
        }
    }
}

private struct ReviewNotes: View {
    let notes: [String]
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("Additional information")
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(notes.count, format: .number)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                        .fixedSize()
                    Image(systemName: expanded ? "chevron.down" : "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Shown" : "Hidden")
            .accessibilityIdentifier("review.notes")

            if expanded {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(notes.indices, id: \.self) { index in
                        Divider()
                        Text(verbatim: ReviewText.sentence(notes[index]))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
        }
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
