import SwiftUI

/// The example has no access to a wallet, roll buffer or random generator.
struct DiceGuide: View {
    let length: DiceRolls.Length
    var resuming = false
    let start: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var playback = Date()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Get a physical six-sided die")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 8) {
                        Text(length == .twelve ? "12 words" : "24 words")
                        Text(verbatim: "·")
                        Text("\(length.target) rolls in total").fontWeight(.semibold)
                            .foregroundStyle(.tint)
                            .accessibilityIdentifier("dice.guide.target")
                    }
                    .font(.subheadline)
                }
                VStack(spacing: 0) {
                    HStack {
                        Text("Demo only. Don’t copy.")
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 8)
                        if !reduceMotion {
                            Button { playback = Date() } label: {
                                Label("Replay", systemImage: "arrow.counterclockwise")
                                    .font(.footnote.weight(.semibold))
                                    .frame(minHeight: 44)
                            }
                            .foregroundStyle(Brand.mint)
                            .accessibilityIdentifier("dice.guide.replay")
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
                    .frame(minHeight: 50)
                    demonstration
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .background {
                    RadialGradient(colors: [Color(red: 0.10, green: 0.38, blue: 0.28), Brand.ink],
                                   center: UnitPoint(x: 0.47, y: 0.29), startRadius: 0, endRadius: 260)
                }
                .clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))

                VStack(alignment: .leading, spacing: 12) {
                    instruction(1, "Roll once and read the top face.")
                    instruction(2, "Tap that number once. Then roll again.")
                }
            }
            .padding(Metrics.pagePadding)
            .readableWidth(520)
        }
        .background(Palette.background)
        .bottomActionBar(maxWidth: 520) {
            Button(action: start) { ActionLabel(resuming ? "Resume Entry" : "Start Entering Rolls") }
                .prominentAction()
                .accessibilityIdentifier(resuming ? "dice.guide.resume" : "dice.guide.start")
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { playback = Date() }
        }
    }

    @ViewBuilder private var demonstration: some View {
        if reduceMotion || scenePhase != .active {
            DiceExample(frame: DiceDemoFrame(time: 2.3), target: length.target)
        } else {
            // A finite schedule stops drawing after the second example tap.
            let dates = (0...180).map { playback.addingTimeInterval(Double($0) / 30) }
            TimelineView(.explicit(dates)) { tick in
                DiceExample(frame: DiceDemoFrame(time: tick.date.timeIntervalSince(playback)), target: length.target)
            }
            .id(playback)
        }
    }

    private func instruction(_ number: Int, _ title: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: String(number))
                .font(.subheadline.bold())
                .foregroundStyle(.tint)
                .frame(width: 28, height: 28)
                .background(Color.accentColor.opacity(0.13), in: Circle())
            Text(title).font(.body).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Two scripted throws, each followed by exactly one tap after the die rests.
struct DiceDemoFrame {
    let second: Bool
    let phase: Double
    var face: Int { second ? 2 : 4 }
    var count: Int { (second ? 1 : 0) + (phase >= 2.1 ? 1 : 0) }

    init(time: TimeInterval) {
        second = time >= 3
        phase = min(3, max(0, time - (second ? 3 : 0)))
    }

    var roll: Double {
        let p = min(1, max(0, (phase - 0.15) / 1.15))
        return 1 - (1 - p) * (1 - p)
    }

    var lift: Double {
        // Ballistic arcs with a smaller rebound after each contact.
        func arc(_ start: Double, _ duration: Double) -> Double {
            let p = (phase - start) / duration
            return max(0, 4 * p * (1 - p))
        }
        return arc(0.15, 0.70) + 0.24 * arc(0.85, 0.31) + 0.05 * arc(1.16, 0.14)
    }

    var reach: Double {
        let p = min(1, max(0, (phase - 1.5) / 0.6))
        return p * p * (3 - 2 * p)
    }
    var pointerOpacity: Double {
        let fade = second ? 1 : min(1, max(0, (2.96 - phase) / 0.3))
        return min(1, reach * 3) * fade
    }
    var press: Double { max(0, 1 - abs(phase - 2.1) / 0.18) }
    var ripple: Double { min(1, max(0, (phase - 2.1) / 0.5)) }
}

struct DiceExample: View {
    let frame: DiceDemoFrame
    let target: Int

    var body: some View {
        VStack(spacing: 12) {
            GuideDie(frame: frame)
                .frame(height: 148)
            HStack(spacing: 14) {
                GeometryReader { proxy in
                    Capsule().fill(.white.opacity(0.16))
                        .overlay(alignment: .leading) {
                            Capsule().fill(Brand.mint)
                                .frame(width: proxy.size.width * CGFloat(frame.count) / CGFloat(target))
                        }
                }
                .frame(height: 5)
                Text(verbatim: "\(frame.count) / \(target)")
                    .font(.system(.headline, design: .rounded).monospacedDigit())
                    .foregroundStyle(Brand.mint)
            }
            VStack(spacing: 10) {
                ForEach(0..<2) { row in
                    HStack(spacing: 10) {
                        ForEach(1...3, id: \.self) { column in
                            key(row * 3 + column)
                        }
                    }
                    .zIndex(row == 0 ? 1 : 0)
                }
            }
            .padding(.bottom, 24)
        }
        .padding(.horizontal, 18)
    }

    private func key(_ number: Int) -> some View {
        let matching = frame.face == number
        let lit = matching && frame.phase >= 2.1
        return HStack(spacing: 6) {
            Image(systemName: "die.face.\(number)")
            Text(verbatim: String(number))
        }
        .font(.system(size: 20, weight: .semibold, design: .rounded))
        .frame(maxWidth: .infinity, minHeight: 44)
        .foregroundStyle(lit ? Brand.ink : .white)
        .background(lit ? Brand.mint : .white.opacity(0.12), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1))
        .scaleEffect(matching ? 1 - 0.08 * frame.press : 1)
        .overlay {
            if matching {
                ZStack {
                    Circle().stroke(Brand.mint.opacity(1 - frame.ripple), lineWidth: 2)
                        .frame(width: 20, height: 20)
                        .scaleEffect(1 + 2.3 * frame.ripple)
                        .opacity(frame.phase >= 2.1 ? 1 : 0)
                    Image(systemName: "hand.point.up.left.fill")
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.7), radius: 2, y: 2)
                        .scaleEffect(1 - 0.12 * frame.press)
                        .offset(x: 13 + 20 * (1 - frame.reach), y: 14 + 24 * (1 - frame.reach))
                        .opacity(frame.pointerOpacity)
                }
                .offset(x: 12, y: 8)
            }
        }
        .zIndex(matching ? 1 : 0)
    }
}
