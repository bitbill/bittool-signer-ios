import SwiftUI
import Testing
@testable import BitToolSigner

/// The BIP39 passphrase can be read back: a mistyped one opens a different
/// wallet with no error at all, so it must be possible to check it.
@MainActor
struct PassphraseFieldTests {
    @Test func eyeSymbolReportsTheCurrentVisibility() {
        #expect(SecretVisibilityLabel(revealed: false).symbol == "eye.slash")
        #expect(SecretVisibilityLabel(revealed: true).symbol == "eye")
    }

    /// iOS 26 offered "Use Strong Password?" on the passphrase field despite an
    /// empty content type; a generated passphrase opens a different wallet. A
    /// one-time-code field is never offered a generated password.
    @Test func aNewPassphraseFieldIsNotOfferedAGeneratedPassword() throws {
        let source = try String(contentsOf: #require(URL(string: "file://" + #filePath))
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("BitToolSigner/Design/PasswordViews.swift"), encoding: .utf8)
        #expect(source.contains("field.textContentType = isNew ? .oneTimeCode : .password"))
    }

    /// The field is addressed by its English source text whatever the
    /// interface language is, so the UI tests keep working when it is
    /// translated.
    @Test func theAccessibilityIdentifierStaysTheEnglishSourceText() {
        for kind in [PasswordField.Kind.walletPassword, .confirmPassword, .currentWalletPassword,
                     .newPassword, .confirmNewPassword, .passphrase, .slip39Passphrase, .confirmPassphrase] {
            let field = PasswordField(kind, text: .constant(""))
            #expect(field.identifier == kind.rawValue)
            #expect(!field.placeholder.isEmpty, "\(kind.rawValue) resolves a placeholder")
        }
        #expect(PasswordField.Kind.walletPassword.rawValue == "Wallet password")
        #expect(PasswordField.Kind.confirmPassphrase.rawValue == "Confirm passphrase")
    }
}
