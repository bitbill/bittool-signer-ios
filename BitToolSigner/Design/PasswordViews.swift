import SwiftUI
import UIKit

/// The symbol reports the current state. The label names the action.
struct SecretVisibilityLabel: View {
    let revealed: Bool

    var symbol: String { revealed ? "eye" : "eye.slash" }

    var body: some View {
        Label(revealed ? "Hide secret" : "Show secret", systemImage: symbol)
    }
}

/// Secure text entry for wallet passwords. `isNew` avoids iOS strong-password
/// suggestions that would store the wallet password in a synced keychain.
/// Revealed text is hidden again as soon as the app leaves the foreground.
struct PasswordField: View {
    private let kind: Kind
    let identifier: String
    var placeholder: String { kind.placeholder }
    @Binding var text: String
    /// A secret being set for the first time. iOS AutoFill is kept away from
    /// these: its strong-password flow replaces what is typed, which for a BIP39
    /// passphrase silently produces a different wallet.
    var isNew = false
    /// Whether the field draws its own box. A bare `SecureField` on a card is
    /// indistinguishable from body text until it has focus, so the box is the
    /// default and a caller opts out only where the container already draws
    /// one — a `Form` row.
    var chrome: Chrome = .box

    @State private var revealed = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isSceneCaptured) private var isSceneCaptured

    init(_ kind: Kind, text: Binding<String>, isNew: Bool = false,
         chrome: Chrome = .box, identifier: String? = nil) {
        self.kind = kind
        self.identifier = identifier ?? kind.rawValue
        _text = text; self.isNew = isNew; self.chrome = chrome
    }

    /// `box` draws the field; `plain` leaves it to the container.
    enum Chrome { case box, plain }

    /// Which secret the field asks for. The raw value is the English source
    /// text and doubles as the accessibility identifier, so the field is
    /// addressable the same way in every language.
    enum Kind: String {
        case walletPassword = "Wallet password"
        case confirmPassword = "Confirm password"
        case currentWalletPassword = "Current wallet password"
        case newPassword = "New password"
        case confirmNewPassword = "Confirm new password"
        case passphrase = "BIP39 passphrase"
        /// The passphrase of a SLIP-39 backup, which is not a BIP39 one.
        case slip39Passphrase = "Passphrase"
        case confirmPassphrase = "Confirm passphrase"

        var title: LocalizedStringKey {
            switch self {
            case .walletPassword: "Wallet password"
            case .confirmPassword: "Confirm password"
            case .currentWalletPassword: "Current wallet password"
            case .newPassword: "New password"
            case .confirmNewPassword: "Confirm new password"
            case .passphrase: "BIP39 passphrase"
            case .slip39Passphrase: "Passphrase"
            case .confirmPassphrase: "Confirm passphrase"
            }
        }

        /// The placeholder for the UIKit-backed field, which needs a resolved
        /// string rather than a key.
        var placeholder: String { NSLocalizedString(rawValue, bundle: AppText.bundle, comment: "") }
    }

    @ViewBuilder private var input: some View {
        switch kind {
        case .passphrase, .slip39Passphrase, .confirmPassphrase:
            // Keep the same UITextField when switching secure entry for a passphrase.
            MaskedTextField(placeholder: placeholder, identifier: identifier, text: $text, secure: !revealed, isNew: isNew)
        default:
            // Preserve the surrounding form's SwiftUI focus, submit label and next action.
            Group {
                if revealed {
                    let plain = TextField(kind.title, text: $text)
                        .textContentType(isNew ? .oneTimeCode : .password)
                    if #available(iOS 18, *) {
                        plain.writingToolsBehavior(.disabled)
                    } else {
                        plain
                    }
                } else {
                    SecureField(kind.title, text: $text)
                        .textContentType(isNew ? nil : .password)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier(identifier)
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            input.frame(maxWidth: .infinity).privacySensitive()
            Button {
                revealed.toggle()
            } label: {
                SecretVisibilityLabel(revealed: revealed)
                    .labelStyle(.iconOnly)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .padding(.vertical, -6)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(identifier + ".reveal")
        }
        .passwordFieldBox(chrome)
        .onChange(of: scenePhase) { _, phase in if phase != .active { revealed = false } }
        .onChange(of: isSceneCaptured) { _, captured in if captured { revealed = false } }
        .onChange(of: kind) { _, _ in revealed = false }
        .onChange(of: text.isEmpty) { _, empty in if empty { revealed = false } }
        .onDisappear { revealed = false }
    }
}

/// One UITextField, kept alive across reveals: secure entry is a property on it
/// rather than a different view, so nothing typed is lost when it is switched.
private struct MaskedTextField: UIViewRepresentable {
    let placeholder: String
    let identifier: String
    @Binding var text: String
    let secure: Bool
    let isNew: Bool

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.placeholder = placeholder
        field.accessibilityIdentifier = identifier
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        if #available(iOS 18, *) { field.writingToolsBehavior = .none }
        field.smartDashesType = .no
        field.smartQuotesType = .no
        field.smartInsertDeleteType = .no
        field.clearButtonMode = .never
        // No AutoFill on a secret being set here: iOS would offer (and insert) a
        // generated strong password, and a passphrase that iOS invented is a
        // different wallet, saved to the synced keychain. On iOS 26 an empty
        // content type with empty password rules no longer prevents it: the
        // import screen still got the "Use Strong Password?" sheet on focus. iOS
        // never generates a password for a one-time-code field; Ownbit's import
        // passphrase field (`BILPassphraseField`) does the same.
        field.textContentType = isNew ? .oneTimeCode : .password
        field.isSecureTextEntry = secure
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        // Nothing else on this screen dismisses the keyboard, and the field sits
        // right above the action bar, so it carries its own Done button.
        let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 0, height: 44))
        bar.items = [UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
                     UIBarButtonItem(barButtonSystemItem: .done, target: context.coordinator,
                                     action: #selector(Coordinator.done(_:)))]
        bar.sizeToFit()
        field.inputAccessoryView = bar
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.text = $text
        // The same field serves a BIP39 and a SLIP-39 passphrase when the backup
        // type is switched, so its name follows the kind.
        if field.placeholder != placeholder { field.placeholder = placeholder }
        if field.accessibilityIdentifier != identifier { field.accessibilityIdentifier = identifier }
        // Never write into a field someone is typing in: a stale value from an
        // update that happens between keystrokes would wipe what they just typed.
        if !field.isFirstResponder, field.text != text { field.text = text }
        if field.isSecureTextEntry != secure {
            // iOS clears a focused field when secure entry flips; put it back.
            let current = field.text
            field.isSecureTextEntry = secure
            field.text = current
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        @objc func changed(_ field: UITextField) { text.wrappedValue = field.text ?? "" }
        @objc func done(_ sender: UIBarButtonItem) {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
    }
}

/// Live checklist for the wallet password policy.
struct PasswordRequirementsView: View {
    let password: String
    let confirmation: String

    var body: some View {
        let evaluation = PasswordPolicy.evaluate(password)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(index < strength(evaluation) ? color(evaluation) : Color(uiColor: .systemFill))
                        .frame(height: 4)
                }
            }
            .animation(.smooth(duration: 0.2), value: strength(evaluation))
            .accessibilityHidden(true)
            requirement("8 to 64 characters", met: evaluation.hasValidLength)
            requirement("3 of: uppercase, lowercase, number, symbol", met: evaluation.categories >= 3)
            requirement("Passwords match", met: !confirmation.isEmpty && password == confirmation)
        }
        .font(.footnote)
    }

    private func strength(_ evaluation: PasswordPolicy.Evaluation) -> Int {
        guard !password.isEmpty else { return 0 }
        guard evaluation.isValid else { return 1 }
        return password.count >= 16 && evaluation.categories == 4 ? 4 : password.count >= 12 ? 3 : 2
    }

    private func color(_ evaluation: PasswordPolicy.Evaluation) -> Color {
        switch strength(evaluation) {
        case 1: Palette.warning
        case 2: Color(uiColor: .systemYellow)
        default: Palette.success
        }
    }

    private func requirement(_ text: LocalizedStringKey, met: Bool) -> some View {
        Label {
            Text(text).foregroundStyle(met ? .primary : .secondary)
        } icon: {
            Image(systemName: met ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(met ? Palette.success : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(met ? "Met" : "Not met")
    }
}

/// Wallet name, identity color and ID; used wherever a wallet must be recognised
/// before entering its password.
struct WalletIdentityHeader: View {
    let walletID: UUID
    var size: CGFloat = 56
    @EnvironmentObject private var store: AppStore

    var body: some View {
        HStack(spacing: 14) {
            WalletAvatar(identity: store.avatarIdentity(for: walletID), name: store.walletLabel(for: walletID), size: size)
            VStack(alignment: .leading, spacing: 3) {
                Text(store.walletLabel(for: walletID)).font(.headline)
                Text("Fingerprint \(store.fingerprint(for: walletID))")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}


private extension View {
    /// An outlined box, because a filled one does not work here. The call to
    /// action directly below is a capsule that is greyed out until something
    /// is typed, so a grey filled field beside a grey filled button is two
    /// lozenges and no clue which one accepts text. An outline is unambiguous:
    /// the fill matches whatever is behind it — the card on the pairing page,
    /// the page itself during setup — and the border is the field.
    @ViewBuilder func passwordFieldBox(_ chrome: PasswordField.Chrome) -> some View {
        switch chrome {
        case .plain: self
        case .box:
            padding(.horizontal, 14)
                .padding(.vertical, 13)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color(uiColor: .opaqueSeparator), lineWidth: 1.5))
        }
    }
}
