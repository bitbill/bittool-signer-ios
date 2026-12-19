import XCTest

/// End-to-end flows against isolated simulator fixtures (never production vaults).
///
/// Restore uses a public, unfunded BIP39 test vector. Creation uses fresh random
/// phrases that are read into local memory only: never log them, put them in
/// failure messages or attach screenshots while words or word choices are visible.
final class BitToolSignerUITests: XCTestCase {
    private let publicRecoveryPhrase = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"
    private let fixturePassword = "Public-Test-Password1!"
    private let tronTokenTransfer = "UR:TRON-SIGN-REQUEST/OXAOHDTEBKAOAEADCPAYAEAEAEAEAEAEAEAEFZVTWKWKSAPAEEHTPLADAYCTBGPTADBKEHJYKKJOIHDMIOJLJLIOJZIHHSJOINJKDMIAJLJNDLJOJPJLJYJLIAJLJZDMGHJPINIOIOIHJPGUJNHSJPJYFXJLJTJYJPHSIAJYBGJYBKBZFPSPHKMEBYWZNSCKCKAMBGIHQZPEMUWDCTDIGETSLEBGBZFPOLBBYAAXRPZCKSASLNOXDWKSWPNSLBKTVAUETTFNCPFYPTAHNSRKAEAEAEAEAEAEAEAEAEAEAEAEBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAERFHSGLJOLANBWNSAPAEEMHADLAOTSRFLAXADAATAADDYOYADLECSDWYKCSSRYKAEYKAEWKAEWKAHGOFPSPHKMEBYWZNSCKCKAMBGIHQZPEMUWDCTDIGETSLERTYLRHMT"
    private let publicSigningRequest = "UR:ETH-SIGN-REQUEST/OSADTPDAGDMYCNHYNLVAVSFZFYONCAGYWPFMSOFWPFAOHDECFWINJYGUINIOJTIHJPCXJOKPIDJZINIACXGOGACXIYINKSJYKPJPIHDMCXGLJLCXIYKPJTIEJKCXJLJPCXJOIHJPJNINJKJKINJLJTJKDMAXAXAAADAHTAADDYOEADLECSDWYKCSFNYKAEYKAEWKAEWKAOCYJKSKTNBKAMGHMKHDWSZCCNDNFZEOVEKIMHAEFSFPWPEEWPPLTNMWATJKGDKPIDJZINIACXJYIHJKJYCXIYINKSJYKPJPIHFWHGMKCH"
    /// Fixture 1 approving unlimited USDT to Permit2, whose address is in the
    /// bundled known-contract library at the same address on every EVM network.
    private let approveKnownSpenderRequest = "UR:ETH-SIGN-REQUEST/OLADTPDAGDNDCAWMGTFRKIGRPMNDUTDNBTKGFSSBJNAOHDJOAOYAJNADATLRFRNYSGAELPAAPDCHSPAELFWDHNMWTNSELBMDLGDMVWCNOECXIDAMNLFEMSSEFSLSCKSTLAROFYASHYOSQDAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAECPTYJKAXBSBYJNUEWLYNQZFTSTLUOTZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMZMRTAXAAAAADAHTAADDYOEADLECSDWYKCSFNYKAEYKAEWKAEWKAOCYJKSKTNBKAMGHMKHDWSZCCNDNFZEOVEKIMHAEFSFPWPEEWPPLTNMWDIFDNSZE"
    /// The same approval to an address the library does not list.
    private let approveUnlistedSpenderRequest = "UR:ETH-SIGN-REQUEST/OLADTPDAGDNDCAWMGTFRKIGRPMNDUTDNBTKGFSSBJNAOHDJOAOYAJNADATLRFRNYSGAELPAAPDCHSPAELFWDHNMWTNSELBMDLGDMVWCNOECXIDAMNLFEMSSEFSLSCKSTLAROFYASHYOSQDAEAEAEAEAEAEAEAEAEAEAEAEBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEBSFWFZRTAXAAAAADAHTAADDYOEADLECSDWYKCSFNYKAEYKAEWKAEWKAOCYJKSKTNBKAMGHMKHDWSZCCNDNFZEOVEKIMHAEFSFPWPEEWPPLTNMWMEWZMEJO"

    override func setUpWithError() throws { continueAfterFailure = false }

    // MARK: - Welcome and setup

    @MainActor
    func testDiceAndNetworkWarning() throws {
        let app = launch(connected: true)
        XCTAssertTrue(app.descendants(matching: .any)["network.banner"].firstMatch.waitForExistence(timeout: 5))
        openSetup(.create, in: app)
        let alert = app.alerts["Network connection detected"]
        XCTAssertTrue(app.buttons["setup.create"].label.contains("Random (Recommended)"))
        XCTAssertTrue(app.buttons["setup.dice"].label.contains("Physical Dice (Advanced)"))
        tap(app.buttons["setup.learnMore"], in: app)
        XCTAssertTrue(app.navigationBars["How Your Phrase Is Generated"].waitForExistence(timeout: 5))
        XCTAssertTrue(element(containing: "secure random number generator in iOS", in: app).exists)
        let diceInfo = element(containing: "SHA-256", in: app)
        XCTAssertTrue(scrollToExistence(diceInfo, in: app))
        XCTAssertTrue(scrollToExistence(element(containing: "Your own rolls supply all the randomness", in: app), in: app))
        tap(app.buttons["Done"], in: app)
        XCTAssertFalse(alert.exists)
        tap(app.buttons["setup.create"], in: app)
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Cancel"].tap()
        XCTAssertFalse(app.buttons["recovery.reveal"].exists)
        tap(app.buttons["setup.dice"], in: app)
        let count = app.staticTexts["dice.progress"]
        let target = app.staticTexts["dice.guide.target"]
        let start = app.buttons["dice.guide.start"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertEqual(target.label, "99 rolls in total")
        XCTAssertFalse(count.exists || app.buttons["dice.face.1"].exists || app.buttons["dice.create"].exists)
        tap(app.buttons["dice.guide.replay"], in: app)
        tap(start, in: app)
        XCTAssertFalse(start.exists)
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertEqual(count.label, "0 / 99")
        app.buttons["dice.face.2"].tap()
        XCTAssertFalse(app.staticTexts["dice.digits"].exists)
        app.buttons["dice.review"].tap()
        XCTAssertEqual(app.staticTexts["dice.digits"].label, "2")
        tap(app.buttons["dice.guide.open"], in: app)
        let resume = app.buttons["dice.guide.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["dice.digits"].exists)
        tap(app.buttons["dice.guide.replay"], in: app)
        tap(resume, in: app)
        XCTAssertTrue(resume.waitForNonExistence(timeout: 5))
        XCTAssertEqual(count.label, "1 / 99")
        XCTAssertFalse(app.staticTexts["dice.digits"].exists)
        tap(app.buttons["dice.review"], in: app)
        XCTAssertEqual(app.staticTexts["dice.digits"].label, "2")
        app.buttons["dice.undo"].tap()
        XCTAssertEqual(count.label, "0 / 99")
        app.buttons["dice.face.3"].tap()
        tap(app.buttons["dice.review"], in: app)
        XCTAssertTrue(app.staticTexts["dice.digits"].exists)
        backgroundAndReactivate(app)
        XCTAssertEqual(count.label, "1 / 99")
        XCTAssertFalse(app.staticTexts["dice.digits"].exists)
        tap(app.buttons["dice.review"], in: app)
        XCTAssertEqual(app.staticTexts["dice.digits"].label, "3")
        // Let the app-switcher privacy window finish dismissing before tapping Back.
        XCTAssertTrue(app.navigationBars.buttons["BackButton"].firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 5))
        goBack(in: app)
        XCTAssertTrue(app.buttons["setup.dice"].waitForExistence(timeout: 5))
        app.buttons["12 words"].tap()
        tap(app.buttons["setup.dice"], in: app)
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertEqual(target.label, "50 rolls in total")
        tap(start, in: app)
        // safeAreaBar can briefly expose a second, redacted button while resuming.
        let create = app.buttons.matching(identifier: "dice.create").matching(
            NSPredicate(format: "label == %@", "Create Recovery Phrase")
        ).firstMatch
        let confirmPhysical = app.buttons["dice.confirmPhysical"]
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertEqual(count.label, "0 / 50")
        for i in 0..<49 { app.buttons["dice.face.\(i % 6 + 1)"].tap() }
        XCTAssertFalse(create.isEnabled)
        XCTAssertFalse(confirmPhysical.exists)
        app.buttons["dice.face.2"].tap()
        XCTAssertTrue(confirmPhysical.waitForExistence(timeout: 3))
        XCTAssertFalse(create.isEnabled)
        confirmPhysical.tap()
        XCTAssertTrue(create.isEnabled)
        tap(app.buttons["dice.undo"], in: app)
        XCTAssertFalse(confirmPhysical.exists)
        tap(app.buttons["dice.face.2"], in: app)
        XCTAssertFalse(create.isEnabled)
        confirmPhysical.tap()
        XCTAssertTrue(create.isEnabled)
        backgroundAndReactivate(app)
        XCTAssertTrue(confirmPhysical.firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(count.label, "50 / 50")
        XCTAssertFalse(create.isEnabled)
        tap(confirmPhysical, in: app)
        XCTAssertTrue(create.isEnabled)
        create.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Cancel"].tap()
        XCTAssertEqual(count.label, "50 / 50")
        create.tap()
        alert.buttons["Continue"].tap()
        XCTAssertTrue(app.buttons["recovery.reveal"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["backup.continue"].isEnabled)
        let words = revealWords(in: app)
        XCTAssertEqual(words.first, "unveil")
        backgroundAndReactivate(app)
        assertStep(2, of: 4, in: app)
        XCTAssertTrue(app.buttons["recovery.reveal"].waitForExistence(timeout: 5))
        XCTAssertTrue(revealWords(in: app) == words)
        tap(app.buttons["backup.continue"], in: app)
        assertStep(3, of: 4, in: app)
        let blanks = blankPositions(in: app)
        let chips = chipLabels(in: app)
        let first = try XCTUnwrap(blanks.first)
        fill([first], words: words, in: app)
        backgroundAndReactivate(app)
        assertStep(3, of: 4, in: app)
        XCTAssertEqual(blankPositions(in: app), blanks)
        XCTAssertTrue(chipLabels(in: app) == chips)
        assertBlanksEmpty(blanks, in: app)
        tap(app.buttons["verification.showPhrase"], in: app)
        XCTAssertTrue(revealWords(in: app) == words)
    }

    @MainActor
    func testCompletedDiceEntrySurvivesBackground() throws {
        let app = launch()
        openSetup(.create, in: app)
        tap(app.buttons["setup.dice"], in: app)
        tap(app.buttons["dice.guide.start"], in: app)
        // Public SeedSigner test vector. Never use actual wallet data.
        let vector = "655152231316521321611331544441236164664431121534415633526456254462245546236542364246312613322234612"
        for face in vector { app.buttons["dice.face.\(face)"].tap() }
        let count = app.staticTexts["dice.progress"]
        let review = app.buttons["dice.review"]
        let digits = app.staticTexts["dice.digits"]
        // safeAreaBar can briefly expose a second, redacted button while resuming.
        let create = app.buttons.matching(identifier: "dice.create").matching(
            NSPredicate(format: "label == %@", "Create Recovery Phrase")
        ).firstMatch
        XCTAssertEqual(count.label, "99 / 99")
        XCTAssertTrue(create.isEnabled)
        tap(review, in: app)
        XCTAssertTrue(digits.waitForExistence(timeout: 5))
        XCTAssertTrue(digits.label.replacingOccurrences(of: " ", with: "") == vector)
        backgroundAndReactivate(app, minimumDuration: 125)
        XCTAssertTrue(create.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(count.label, "99 / 99")
        XCTAssertFalse(digits.exists)
        XCTAssertTrue(create.isEnabled)
        tap(review, in: app)
        XCTAssertTrue(digits.waitForExistence(timeout: 5))
        XCTAssertTrue(digits.label.replacingOccurrences(of: " ", with: "") == vector)
        tap(create, in: app)
        assertStep(2, of: 4, in: app)
        XCTAssertTrue(app.buttons["recovery.reveal"].exists)
    }

    @MainActor
    func testPassphraseVisibilityResetsOnBackground() throws {
        let app = launch()
        openSetup(.create, in: app)
        scrollClear(of: app.buttons["setup.create"], app.switches["setup.usePassphrase"], in: app)
        setSwitch(app.switches["setup.usePassphrase"], on: true, in: app)
        let field = app.secureTextFields["BIP39 passphrase"]
        let reveal = app.buttons["BIP39 passphrase.reveal"]
        scrollClear(of: app.buttons["setup.create"], field, in: app)
        typeWhenFocused("Demo-Only", into: field, in: app)
        tap(reveal, in: app)
        XCTAssertTrue(app.textFields["BIP39 passphrase"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["BIP39 passphrase"].value as? String == "Demo-Only")
        XCTAssertTrue(app.secureTextFields["Confirm passphrase"].exists)
        backgroundAndReactivate(app)
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        tap(reveal, in: app)
        XCTAssertTrue(app.textFields["BIP39 passphrase"].value as? String == "Demo-Only")
    }

    @MainActor
    func testOnlineImportConfirmation() throws {
        let app = launch(connected: true)
        openSetup(.restore, in: app)
        let alert = app.alerts["Network connection detected"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        openSetup(.restore, in: app)
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Continue"].tap()
        let input = app.textViews["recovery.input.visible"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText(publicRecoveryPhrase)
        // The same confirmation covers validation, but expires on background.
        tap(app.buttons["setup.import"], in: app)
        assertStep(2, of: 2, in: app)
        backgroundAndReactivate(app)
        type(fixturePassword, into: app.secureTextFields["Wallet password"])
        type(fixturePassword, into: app.secureTextFields["Confirm password"])
        tap(app.buttons["setup.finish"], in: app)
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["setup.finish"].exists)
    }

    @MainActor
    func testOnlineSigningConfirmation() throws {
        let app = launch(fixtures: 1, connected: true)
        app.tabBars.buttons["Scan"].tap()
        tap(app.buttons["signing.paste"], in: app)
        typePayload(publicSigningRequest, into: app.textViews["signing.payload"], in: app)
        tap(app.buttons["signing.decode"], in: app)
        let sign = app.buttons["signing.authorize"]
        XCTAssertTrue(sign.waitForExistence(timeout: 20))
        app.buttons["signing.risk"].tap()
        sign.tap()
        type(fixturePassword, into: app.secureTextFields["Wallet password"])
        let alert = app.alerts["Network connection detected"]
        app.buttons["authorize.sign"].tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Cancel"].tap()
        XCTAssertFalse(app.staticTexts["signature.title"].exists)
        app.buttons["authorize.sign"].tap()
        alert.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["signature.title"].waitForExistence(timeout: 30))
    }

    @MainActor
    func testOnboardingKeepsImportIntentAndIsShownOnce() throws {
        let app = launch()
        XCTAssertFalse(app.tabBars.firstMatch.exists, "No tabs before the first wallet exists.")
        // The welcome links open the bundled documents in a sheet, not a browser.
        tap(app.buttons["welcome.privacy"], in: app)
        XCTAssertTrue(app.navigationBars["Privacy Policy"].waitForExistence(timeout: 5))
        XCTAssertTrue(element(containing: "collects nothing", in: app).waitForExistence(timeout: 5))
        app.buttons["legal.done"].tap()
        XCTAssertTrue(app.buttons["welcome.import"].waitForExistence(timeout: 5))
        app.buttons["welcome.import"].tap()
        XCTAssertTrue(app.staticTexts["Offline by Design"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Skip"].exists, "Safety guidance has no Skip.")
        for page in 1...3 {
            XCTAssertTrue(element(labeled: "Page \(page) of 3", in: app).waitForExistence(timeout: 3))
            app.buttons["onboarding.next"].tap()
        }
        assertStep(1, of: 2, in: app)
        XCTAssertTrue(app.navigationBars["Import Wallet"].exists, "The Import choice must survive the introduction.")

        let input = app.textViews["recovery.input.visible"]
        input.tap(); input.typeText("abandon abandon abandon")
        XCTAssertTrue(app.descendants(matching: .any)["recovery.status"].label.contains("3 words"))
        tap(app.buttons["setup.import"], in: app)
        XCTAssertTrue(element(containing: "Invalid recovery phrase", in: app).waitForExistence(timeout: 10))

        app.navigationBars["Import Wallet"].buttons["Cancel"].tap()
        let discard = app.buttons["Discard"]
        XCTAssertTrue(discard.waitForExistence(timeout: 3), "Typed words must not be dropped without confirmation.")
        discard.tap()
        XCTAssertTrue(app.buttons["welcome.create"].waitForExistence(timeout: 5))
        app.buttons["welcome.create"].tap()
        assertStep(1, of: 4, in: app)
        XCTAssertFalse(app.staticTexts["Offline by Design"].exists, "The introduction is shown once.")
    }

    @MainActor
    func testImportSealsWalletAndOpensWallets() throws {
        let app = launch()
        openSetup(.restore, in: app)
        let input = app.textViews["recovery.input.visible"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap(); input.typeText(publicRecoveryPhrase)
        XCTAssertTrue(app.descendants(matching: .any)["recovery.status"].label.contains("12 words"))
        tap(app.buttons["setup.import"], in: app)

        assertStep(2, of: 2, in: app)
        let finish = app.buttons["setup.finish"]
        XCTAssertFalse(finish.isEnabled)
        type(fixturePassword, into: app.secureTextFields["Wallet password"])
        type("Mismatch-Password1!", into: app.secureTextFields["Confirm password"])
        XCTAssertFalse(finish.isEnabled, "Mismatched passwords must not seal the wallet.")
        clear(app.secureTextFields["Confirm password"], count: 19)
        type(fixturePassword, into: app.secureTextFields["Confirm password"])
        tap(finish, in: app)

        XCTAssertTrue(app.staticTexts["Wallet Imported"].waitForExistence(timeout: 60))
        tap(app.buttons["setup.done"], in: app)
        let card = walletCards(in: app).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 30))
        XCTAssertTrue(card.label.contains("My Wallet"))
        XCTAssertTrue(app.tabBars.buttons["Scan"].exists)
        XCTAssertFalse(app.buttons["welcome.create"].exists)
    }

    /// A SLIP-39 backup with a single share, as a Trezor makes it: BIP39 is the
    /// default tab, the words go under SLIP-39, and its passphrase opens the
    /// hidden wallet. The words are the official SLIP-0039 test vector 1 (public),
    /// whose master key has the fingerprint 828ECAB2 with the passphrase "TREZOR".
    @MainActor
    func testImportsASLIP39BackupWithASingleShare() throws {
        let share = "duckling enlarge academic academic agency result length solution fridge kidney coal piece deal husband erode duke ajar critical decision keyboard"
        let app = launch()
        openSetup(.restore, in: app)
        let input = app.textViews["recovery.input.visible"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        let format = app.segmentedControls["setup.format"]
        XCTAssertTrue(format.waitForExistence(timeout: 5))
        XCTAssertTrue(format.buttons["BIP39"].isSelected, "BIP39 is the default backup type.")
        format.buttons["SLIP-39"].tap()
        XCTAssertTrue(format.buttons["SLIP-39"].isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["recovery.status"].label.contains("20 or 33 words"))
        attach(app, "SLIP-39 tab")

        // In chunks: one long typeText drops characters under load.
        input.tap()
        let words = share.split(separator: " ")
        for start in stride(from: 0, to: words.count, by: 5) {
            let end = min(start + 5, words.count)
            input.typeText(words[start..<end].joined(separator: " ") + (end < words.count ? " " : ""))
        }
        XCTAssertEqual(input.value as? String, share)
        XCTAssertTrue(app.descendants(matching: .any)["recovery.status"].label.contains("SLIP-39"))
        dismissKeyboard(in: app)
        setSwitch(app.switches["setup.usePassphrase"], on: true, in: app)
        // Typing fails if iOS takes the focus for its "Use Strong Password?" sheet.
        let continueButton = app.buttons["setup.import"]
        scrollClear(of: continueButton, app.secureTextFields["Passphrase"], in: app)
        typeWhenFocused("TREZOR", into: app.secureTextFields["Passphrase"], in: app)
        dismissKeyboard(in: app)
        scrollClear(of: continueButton, app.secureTextFields["Confirm passphrase"], in: app)
        typeWhenFocused("TREZOR", into: app.secureTextFields["Confirm passphrase"], in: app)
        dismissKeyboard(in: app)
        XCTAssertFalse(app.secureTextFields["BIP39 passphrase"].exists, "A SLIP-39 passphrase is not called a BIP39 one.")
        attach(app, "SLIP-39 share and passphrase")
        tap(app.buttons["setup.import"], in: app)

        assertStep(2, of: 2, in: app)
        type(fixturePassword, into: app.secureTextFields["Wallet password"])
        type(fixturePassword, into: app.secureTextFields["Confirm password"])
        tap(app.buttons["setup.finish"], in: app)
        XCTAssertTrue(app.staticTexts["Wallet Imported"].waitForExistence(timeout: 60))
        tap(app.buttons["setup.done"], in: app)
        let card = walletCards(in: app).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 30))
        XCTAssertTrue(card.label.contains("828ECAB2"), "The vector's master key: \(card.label)")
        attach(app, "SLIP-39 wallet")

        // The wallet page says which backup it is, without the password.
        card.tap()
        let show = app.buttons["detail.recoveryPhrase"]
        XCTAssertTrue(scrollToExistence(show, in: app))
        let kind = app.descendants(matching: .any)["detail.backupKind"].firstMatch
        XCTAssertTrue(kind.exists, "The backup kind sits under the Security heading")
        XCTAssertTrue(kind.label.hasPrefix("SLIP-39") && kind.label.contains("With a passphrase"), kind.label)
        XCTAssertFalse(kind.label.contains("System RNG"), kind.label)
        XCTAssertFalse(kind.label.contains("Physical Dice"), kind.label)
        attach(app, "SLIP-39 wallet page")
        // Its phrase page: the SLIP-39 note, no recovery cards, and tips without them.
        tap(show, in: app)
        type(fixturePassword, into: app.secureTextFields["Wallet password"])
        tap(app.buttons["vaultManagement.submit"], in: app)
        XCTAssertTrue(app.buttons["recovery.reveal"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.descendants(matching: .any)["backup.slip39Note"].firstMatch.exists, "The SLIP-39 note")
        XCTAssertFalse(app.buttons["backup.cards"].exists, "No recovery cards for a SLIP-39 share")
        attach(app, "SLIP-39 phrase page")
        tap(app.buttons["backup.tips"], in: app)
        XCTAssertTrue(app.navigationBars["Security Tips"].waitForExistence(timeout: 3))
        // List rows below the fold are not in the accessibility tree until scrolled to.
        let hiddenWallet = element(containing: "Trezor hidden wallet", in: app)
        for _ in 0..<4 where !hiddenWallet.waitForExistence(timeout: 1) { app.swipeUp() }
        XCTAssertTrue(hiddenWallet.exists, "The passphrase tip names the Trezor hidden wallet")
        XCTAssertFalse(element(containing: "Recovery cards", in: app).exists, "The cards tip is left out")
        attach(app, "SLIP-39 security tips")
    }

    @MainActor
    func testCreateRequiresRevealBackupCheckAndPassword() throws {
        let app = launch()
        openSetup(.create, in: app)
        assertStep(1, of: 4, in: app)
        app.buttons["12 words"].tap()
        tap(app.buttons["setup.create"], in: app)

        assertStep(2, of: 4, in: app)
        let reveal = app.buttons["recovery.reveal"]
        let firstWord = app.descendants(matching: .any)["recovery.word.0"].firstMatch
        let written = app.buttons["backup.continue"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 10))
        XCTAssertFalse(firstWord.exists, "A new phrase starts concealed.")
        XCTAssertFalse(written.isEnabled, "The words must be revealed before they can be written down.")
        attach(app, "Concealed backup")

        let words = revealWords(in: app)
        XCTAssertFalse(app.alerts.firstMatch.exists, "Tap to Reveal shows the words directly, without a confirmation.")
        XCTAssertTrue(written.isEnabled)
        scrollClear(of: written, app.buttons["recovery.hide"], in: app)
        tap(app.buttons["recovery.hide"], in: app)
        XCTAssertTrue(reveal.waitForExistence(timeout: 3))
        XCTAssertFalse(firstWord.exists)

        backgroundAndReactivate(app)
        assertStep(2, of: 4, in: app)
        XCTAssertFalse(firstWord.exists, "Returning from background must require fresh consent.")
        XCTAssertTrue(revealWords(in: app) == words, "Suspending must conceal the draft, not replace it.")

        tap(written, in: app)
        assertStep(3, of: 4, in: app)
        XCTAssertFalse(firstWord.exists, "The check never shows the phrase.")
        let confirm = app.buttons["verification.continue"]
        XCTAssertFalse(confirm.isEnabled)

        let blanks = blankPositions(in: app)
        let chipOrder = chipLabels(in: app)
        XCTAssertEqual(blanks.count, 4, "A 12-word phrase blanks four positions.")
        XCTAssertEqual(chipOrder.sorted(), blanks.map { words[$0] }.sorted(), "The chips are exactly the missing words.")
        XCTAssertTrue(app.buttons["verification.slot.\(blanks[0])"].value as? String == "Empty, next to fill")

        // Words in the wrong order: a clear error, and the same blanks to fill again.
        fill(blanks, words: words, swapped: true, in: app)
        XCTAssertTrue(confirm.isEnabled)
        tap(confirm, in: app)
        XCTAssertTrue(element(containing: "Some words don", in: app).waitForExistence(timeout: 3))
        XCTAssertEqual(blankPositions(in: app), blanks, "A wrong answer keeps the same check.")
        XCTAssertEqual(chipLabels(in: app), chipOrder)
        assertBlanksEmpty(blanks, in: app)
        XCTAssertFalse(confirm.isEnabled)

        // Tapping a filled blank takes its word out again.
        fill([blanks[0]], words: words, in: app)
        tap(app.buttons["verification.slot.\(blanks[0])"], in: app)
        assertBlanksEmpty(blanks, in: app)

        fill(blanks, words: words, in: app)
        backgroundAndReactivate(app)
        assertStep(3, of: 4, in: app)
        XCTAssertEqual(blankPositions(in: app), blanks, "Backgrounding keeps the blanks and the chip order.")
        XCTAssertEqual(chipLabels(in: app), chipOrder)
        assertBlanksEmpty(blanks, in: app)
        fill(blanks, words: words, in: app)
        tap(confirm, in: app)

        assertStep(4, of: 4, in: app)
        let password = app.secureTextFields["Wallet password"]
        let confirmation = app.secureTextFields["Confirm password"]
        // Next and Done also work when a compact screen's keyboard covers confirmation.
        type("UiTest-Backup8!\n", into: password)
        confirmation.typeText("UiTest-Backup8!\n")
        XCTAssertTrue(app.buttons["setup.finish"].isEnabled)
        let showPassword = app.buttons["Wallet password.reveal"]
        XCTAssertEqual(showPassword.label, "Show secret")
        tap(showPassword, in: app)
        XCTAssertTrue(app.textFields["Wallet password"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.textFields["Wallet password"].value as? String == "UiTest-Backup8!")
        XCTAssertTrue(confirmation.exists)
        XCTAssertEqual(showPassword.label, "Hide secret")
        tap(showPassword, in: app)
        XCTAssertTrue(password.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["setup.finish"].isEnabled)
        tap(app.buttons["Confirm password.reveal"], in: app)
        XCTAssertTrue(app.textFields["Confirm password"].waitForExistence(timeout: 3))
        backgroundAndReactivate(app)
        assertStep(4, of: 4, in: app)
        assertEmptySecureField(password, placeholder: "Wallet password")
        assertEmptySecureField(confirmation, placeholder: "Confirm password")
        XCTAssertFalse(app.buttons["setup.finish"].isEnabled)
        // Next and Done also work when a compact screen's keyboard covers confirmation.
        type("UiTest-Backup8!\n", into: password)
        confirmation.typeText("UiTest-Backup8!\n")
        tap(app.buttons["setup.finish"], in: app)

        XCTAssertTrue(app.staticTexts["Wallet Created"].waitForExistence(timeout: 60))
        tap(app.buttons["setup.connect"], in: app)
        XCTAssertTrue(app.navigationBars["Pair Wallet"].waitForExistence(timeout: 10), "Pair opens on Wallet Level.")
        XCTAssertFalse(app.secureTextFields.firstMatch.exists, "Pairing uses public data only.")
        // The push after closing setup completes: the page is interactive and its QR loads.
        let copy = app.buttons["connect.copy"]
        XCTAssertTrue(waitUntilEnabled(copy), "The pairing QR loads once the Connect page has fully appeared.")
        XCTAssertEqual(app.segmentedControls["connect.level"].buttons.element(boundBy: 0).label, "Wallet Level")
        app.segmentedControls["connect.level"].buttons["Coin Level"].tap()
        XCTAssertTrue(app.navigationBars["Pair Bitcoin"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.segmentedControls["pairing.outputMode"].buttons.element(boundBy: 0).label, "Account XPUB")
        XCTAssertTrue(app.segmentedControls["pairing.outputMode"].buttons["Account XPUB"].isSelected,
                      "Account XPUB is the default Bitcoin export.")
        tap(app.buttons["chain.evm"], in: app)
        XCTAssertTrue(app.navigationBars["Pair EVM"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chain.evm"].isSelected)
        XCTAssertFalse(app.buttons["chain.bitcoin"].isSelected)
    }

    @MainActor
    func testShowPhraseAgainReturnsToTheSameConcealedDraft() throws {
        let app = launch()
        openSetup(.create, in: app)
        app.buttons["12 words"].tap()
        tap(app.buttons["setup.create"], in: app)
        let words = revealWords(in: app)
        tap(app.buttons["backup.continue"], in: app)
        assertStep(3, of: 4, in: app)

        tap(app.buttons["verification.showPhrase"], in: app)
        assertStep(2, of: 4, in: app)
        XCTAssertFalse(app.descendants(matching: .any)["recovery.word.0"].firstMatch.exists)
        XCTAssertTrue(revealWords(in: app) == words, "Reviewing again must keep the same phrase.")
        tap(app.buttons["recovery.hide"], in: app)

        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        let discard = app.buttons["Discard"]
        XCTAssertTrue(discard.waitForExistence(timeout: 3), "A generated phrase is only discarded after confirmation.")
        discard.tap()
        XCTAssertTrue(app.buttons["welcome.create"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testBackupOffersRecoveryCardsTipsAndAConcealedQR() throws {
        let app = launch()
        openSetup(.create, in: app)
        XCTAssertTrue(app.buttons["12 words"].waitForExistence(timeout: 10))
        app.buttons["12 words"].tap()
        tap(app.buttons["setup.create"], in: app)
        assertStep(2, of: 4, in: app)

        // Recovery cards (2 of 3) start concealed and show with one tap.
        tap(app.buttons["backup.cards"], in: app)
        XCTAssertTrue(app.navigationBars["Recovery Cards"].waitForExistence(timeout: 5))
        let cardsReveal = app.buttons["cards.reveal"]
        XCTAssertTrue(cardsReveal.waitForExistence(timeout: 3))
        let firstCard = app.descendants(matching: .any)["cards.card.0"].firstMatch
        XCTAssertFalse(firstCard.exists, "Cards start concealed.")
        XCTAssertTrue(element(containing: "12-word phrase", in: app).exists, "Short phrases warn that one card reveals too much.")
        cardsReveal.tap()
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 1))
        XCTAssertTrue(firstCard.waitForExistence(timeout: 3))
        // Word 1 is left out of card 1 and present on cards 2 and 3.
        XCTAssertEqual(app.descendants(matching: .any)["cards.card.0.word.0"].firstMatch.label, "Word 1, not on this card")
        XCTAssertNotEqual(app.descendants(matching: .any)["cards.card.1.word.0"].firstMatch.label, "Word 1, not on this card")
        backgroundAndReactivate(app)
        XCTAssertFalse(firstCard.exists, "Backgrounding conceals the cards.")
        if app.navigationBars["Recovery Cards"].exists {
            app.navigationBars["Recovery Cards"].buttons["Done"].tap()
        }
        XCTAssertTrue(app.buttons["recovery.reveal"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["backup.continue"].isEnabled, "Showing the words on the cards counts as revealing them.")

        tap(app.buttons["backup.tips"], in: app)
        XCTAssertTrue(app.navigationBars["Security Tips"].waitForExistence(timeout: 3))
        app.navigationBars["Security Tips"].buttons["Done"].tap()

        // The QR code holds the plain phrase: concealed, shown with one tap, never shared.
        app.segmentedControls["backup.format"].buttons["QR Code"].tap()
        XCTAssertFalse(app.descendants(matching: .any)["recovery.word.0"].firstMatch.exists)
        let qrReveal = app.buttons["backup.qr.reveal"]
        XCTAssertTrue(qrReveal.waitForExistence(timeout: 3))
        XCTAssertFalse(app.descendants(matching: .any)["backup.qr"].firstMatch.exists)
        XCTAssertTrue(element(containing: "plain text", in: app).exists)
        qrReveal.tap()
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 1))
        XCTAssertTrue(app.descendants(matching: .any)["backup.qr"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save or Print"].exists, "The plain QR code is never offered for sharing.")
        // Content scrolls under the glass bottom bar, which XCUITest still reports as hittable.
        scrollClear(of: app.buttons["backup.continue"], app.buttons["backup.qr.hide"], in: app)
        app.buttons["backup.qr.hide"].tap()
        XCTAssertTrue(qrReveal.waitForExistence(timeout: 3))

        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        let discard = app.buttons["Discard"]
        XCTAssertTrue(discard.waitForExistence(timeout: 3))
        discard.tap()
    }

    @MainActor
    func testImportAcceptsOtherLanguagesAndAsksWhenAmbiguous() throws {
        let app = launch()
        openSetup(.restore, in: app)
        let input = app.textViews["recovery.input.visible"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        // A Spanish phrase typed without accents ("dragon" for "dragón").
        input.tap(); input.typeText("obra diadema gorila farmacia colgar gorra pausa talar cocina duda dragon optar")
        let status = app.descendants(matching: .any)["recovery.status"]
        XCTAssertTrue(status.label.contains("12 words"))
        XCTAssertTrue(status.label.contains("Español"), "The language is detected while typing.")
        tap(app.buttons["setup.import"], in: app)
        assertStep(2, of: 2, in: app)
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        let discard = app.buttons["Discard"]
        XCTAssertTrue(discard.waitForExistence(timeout: 3))
        discard.tap()

        // Valid Italian, and valid Spanish once accents are added: two wallets, so ask.
        openSetup(.restore, in: app)
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap(); input.typeText("nomina solido comodo nucleo pagina armonia nucleo liquido pagina logica nucleo nucleo")
        tap(app.buttons["setup.import"], in: app)
        let spanish = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Español")).firstMatch
        XCTAssertTrue(spanish.waitForExistence(timeout: 5), "The person chooses the language of their backup.")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Italiano")).firstMatch.exists)
        spanish.tap()
        assertStep(2, of: 2, in: app)
        type(fixturePassword, into: app.secureTextFields["Wallet password"])
        type(fixturePassword, into: app.secureTextFields["Confirm password"])
        tap(app.buttons["setup.finish"], in: app)
        XCTAssertTrue(app.staticTexts["Wallet Imported"].waitForExistence(timeout: 60))
    }

    @MainActor
    func testImportDraftSurvivesBackground() throws {
        let app = launch()
        openSetup(.restore, in: app)
        let name = app.textFields["setup.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        clear(name, count: "My Wallet".count)
        type("Travel Signer", into: name)
        let input = app.textViews["recovery.input.visible"]
        input.tap(); input.typeText(publicRecoveryPhrase)

        backgroundAndReactivate(app)
        assertStep(1, of: 2, in: app)
        XCTAssertEqual(name.value as? String, "Travel Signer")
        XCTAssertEqual(input.value as? String, publicRecoveryPhrase)
        XCTAssertFalse(app.alerts.firstMatch.exists)

        tap(app.buttons["setup.import"], in: app)
        assertStep(2, of: 2, in: app)
        let password = app.secureTextFields["Wallet password"]
        type(fixturePassword, into: password)
        backgroundAndReactivate(app)
        assertEmptySecureField(password, placeholder: "Wallet password")

        goBack(in: app)
        assertStep(1, of: 2, in: app)
        XCTAssertEqual(input.value as? String, publicRecoveryPhrase)
        XCTAssertEqual(name.value as? String, "Travel Signer")
    }

    // MARK: - Signing

    @MainActor
    func testSignedBitcoinQRControlsAndHistory() throws {
        let app = launch(fixtures: 1)
        app.tabBars.buttons["Scan"].tap()
        tap(app.buttons["signing.paste"], in: app)
        // Complete, synthetic PSBT for the first simulator wallet.
        typePayload("cHNidP8BAFICAAAAAekP8Koj3Yg9KuehyjwZqkAWg+Oc9XIc9Mif9dK3rUrGAAAAAAD/////AbiCAQAAAAAAFgAUnJD5NOpR+g9lBBdwQ+CQjaaSmYMAAAAAAAEAUgIAAAABAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEAAAAAAP////8BoIYBAAAAAAAWABTAzrzWw9PKjHXcXsYuvlUzDvkQ4gAAAAABAR+ghgEAAAAAABYAFMDOvNbD08qMddxexi6+VTMO+RDiIgYDMNVP0N1CCm5fjTYk9fNILK41D3nV8HU79b7vnC2RrzwYc8XaClQAAIAAAACAAAAAgAAAAAAAAAAAAAA=", into: app.textViews["signing.payload"], in: app)
        tap(app.buttons["signing.decode"], in: app)
        let sign = app.buttons["signing.authorize"]
        XCTAssertTrue(sign.waitForExistence(timeout: 20))
        if app.buttons["signing.risk"].exists { app.buttons["signing.risk"].tap() }
        sign.tap()
        type(fixturePassword, into: app.secureTextFields["Wallet password"])
        app.buttons["authorize.sign"].tap()
        XCTAssertTrue(app.staticTexts["signature.title"].waitForExistence(timeout: 30))
        let format = app.buttons["signature.qr.format"]
        let speed = app.buttons["signature.qr.speed"]
        XCTAssertFalse(speed.exists)
        tap(format, in: app)
        app.buttons["Low-density QR"].tap()
        XCTAssertTrue(speed.waitForExistence(timeout: 8))
        tap(speed, in: app)
        app.buttons["0.5×"].tap()
        tap(app.buttons["Pause QR animation"], in: app)
        XCTAssertTrue(app.buttons["Play QR animation"].waitForExistence(timeout: 3))
        tap(format, in: app)
        app.buttons["Original"].tap()
        XCTAssertTrue(speed.waitForNonExistence(timeout: 5))
        tap(app.buttons["signature.done"], in: app)
        app.tabBars.buttons["Activity"].tap()
        tap(app.buttons["activity.row"].firstMatch, in: app)
        tap(app.buttons["activity.showQR"], in: app)
        XCTAssertFalse(speed.exists)
        tap(format, in: app)
        app.buttons["Animated QR"].tap()
        XCTAssertTrue(speed.waitForExistence(timeout: 8))
        XCTAssertFalse(app.secureTextFields["Wallet password"].exists)
    }

    @MainActor
    func testPastedRequestIsMatchedReviewedAndSignedWithPassword() throws {
        let app = launch(fixtures: 1)
        app.tabBars.buttons["Scan"].tap()
        XCTAssertTrue(app.buttons["signing.scan"].waitForExistence(timeout: 5))

        tap(app.buttons["signing.paste"], in: app)
        let payload = app.textViews["signing.payload"]
        XCTAssertTrue(payload.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["signing.decode"].isEnabled)
        payload.tap(); payload.typeText("unsupported-qr-test-fixture")
        tap(app.buttons["signing.decode"], in: app)
        XCTAssertTrue(element(containing: "Unsupported", in: app).waitForExistence(timeout: 10))
        app.navigationBars["Paste Request"].buttons["Cancel"].tap()

        tap(app.buttons["signing.paste"], in: app)
        XCTAssertTrue(payload.waitForExistence(timeout: 3))
        typePayload(publicSigningRequest, into: payload, in: app)
        tap(app.buttons["signing.decode"], in: app)

        XCTAssertTrue(app.navigationBars["Review Request"].waitForExistence(timeout: 20))
        let sign = app.buttons["signing.authorize"]
        XCTAssertTrue(sign.waitForExistence(timeout: 20))
        XCTAssertTrue(sign.label.contains("Public fixture 1"), "The request must match the fixture wallet by its keys.")
        let risk = app.buttons["signing.risk"]
        XCTAssertTrue(risk.exists)
        XCTAssertFalse(sign.isEnabled, "Signing waits for the risk acknowledgement.")
        risk.tap()
        XCTAssertEqual(risk.value as? String, "Checked")
        XCTAssertTrue(sign.isEnabled)

        sign.tap()
        let password = app.secureTextFields["Wallet password"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        type(fixturePassword, into: password)
        backgroundAndReactivate(app)
        XCTAssertTrue(app.navigationBars["Authorize Signature"].waitForNonExistence(timeout: 5),
                      "Backgrounding closes authorization and discards the typed password.")
        XCTAssertEqual(risk.value as? String, "Not checked", "Consent is per visit.")
        XCTAssertFalse(sign.isEnabled)

        risk.tap(); sign.tap()
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        assertEmptySecureField(password, placeholder: "Wallet password")
        type("Wrong-Password1!", into: password)
        app.buttons["authorize.sign"].tap()
        XCTAssertTrue(element(containing: "password is incorrect", in: app).waitForExistence(timeout: 30))
        type(fixturePassword, into: password)
        app.buttons["authorize.sign"].tap()

        XCTAssertTrue(app.staticTexts["signature.title"].waitForExistence(timeout: 30))
        attach(app, "Signature for public fixture — no funds")
        // Done is the only primary action; the payload and file export sit in the result card.
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "Export as File")).count, 1)
        let signatureToggle = app.buttons["signature.payloadToggle"]
        scrollClear(of: app.buttons["signature.done"], signatureToggle, in: app)
        signatureToggle.tap()
        let signaturePayload = app.staticTexts["signature.payload"]
        XCTAssertTrue(signaturePayload.waitForExistence(timeout: 5))
        XCTAssertTrue(signaturePayload.label.contains("request-id") && signaturePayload.label.contains("signature"))
        XCTAssertTrue(app.buttons["signature.export"].exists)
        tap(app.buttons["signature.done"], in: app)
        XCTAssertTrue(app.buttons["signing.scan"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Activity"].tap()
        let row = app.buttons["activity.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Public fixture 1"))
        row.tap()
        XCTAssertTrue(app.navigationBars["Signature"].waitForExistence(timeout: 3))
        XCTAssertTrue(element(containing: "Request fingerprint", in: app).exists)
        // The record keeps what went in and what came out. The request is
        // reviewed again on device, so the decoded fields are the real ones.
        let decoded = app.buttons["activity.decoded"]
        XCTAssertTrue(scrollToExistence(decoded, in: app), "The stored request decodes again.")
        decoded.tap()
        XCTAssertTrue(app.navigationBars["Signed Request"].waitForExistence(timeout: 10))
        let warning = app.descendants(matching: .any).matching(identifier: "review.warning.0").firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        XCTAssertTrue(warning.label.contains("Message signatures can authorize"), warning.label)
        XCTAssertFalse(app.buttons["review.notes"].exists)
        XCTAssertTrue(element(containing: "Details", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(scrollToExistence(element(containing: "Derivation path", in: app), in: app))
        goBack(in: app)
        XCTAssertTrue(app.navigationBars["Signature"].waitForExistence(timeout: 5))
        // The signature can be shown again; doing so creates nothing new.
        let showQR = app.buttons["activity.showQR"]
        XCTAssertTrue(scrollToExistence(showQR, in: app))
        showQR.tap()
        XCTAssertTrue(element(containing: "Scanning it again signs nothing new", in: app).waitForExistence(timeout: 5))
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Signature"].waitForExistence(timeout: 5))
        XCTAssertTrue(scrollToExistence(app.buttons["activity.export"], in: app))
        let storedPayload = app.buttons["activity.signatureToggle"]
        XCTAssertTrue(scrollToExistence(storedPayload, in: app))
        storedPayload.tap()
        XCTAssertTrue(element(containing: "ur:eth-signature", in: app).waitForExistence(timeout: 5))
        goBack(in: app)
        tap(app.buttons["activity.clear"], in: app)
        let clear = app.buttons["Clear Activity"]
        XCTAssertTrue(clear.waitForExistence(timeout: 3))
        clear.tap()
        XCTAssertTrue(app.staticTexts["No Signatures Yet"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testRejectClearsTheReviewedRequest() throws {
        let app = launch(fixtures: 1)
        app.tabBars.buttons["Scan"].tap()
        tap(app.buttons["signing.paste"], in: app)
        let payload = app.textViews["signing.payload"]
        XCTAssertTrue(payload.waitForExistence(timeout: 3))
        typePayload(publicSigningRequest, into: payload, in: app)
        tap(app.buttons["signing.decode"], in: app)
        XCTAssertTrue(app.buttons["signing.authorize"].waitForExistence(timeout: 20))
        app.buttons["signing.reject"].tap()
        XCTAssertTrue(app.buttons["signing.scan"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["Review Request"].exists)
    }

    @MainActor
    private func activityAfterSigning(_ request: String) -> XCUIApplication {
        let app = launch(fixtures: 1)
        app.tabBars.buttons["Scan"].tap()
        tap(app.buttons["signing.paste"], in: app)
        typePayload(request, into: app.textViews["signing.payload"], in: app)
        tap(app.buttons["signing.decode"], in: app)
        let sign = app.buttons["signing.authorize"]
        XCTAssertTrue(sign.waitForExistence(timeout: 20))
        sign.tap()
        let password = app.secureTextFields["Wallet password"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        type(fixturePassword, into: password)
        app.buttons["authorize.sign"].tap()
        XCTAssertTrue(app.staticTexts["signature.title"].waitForExistence(timeout: 30))
        tap(app.buttons["signature.done"], in: app)
        app.tabBars.buttons["Activity"].tap()
        let row = app.buttons["activity.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    func testActivityShowsTRC20ContractAndRegistryIdentity() throws {
        let app = activityAfterSigning(tronTokenTransfer)
        let row = app.buttons["activity.row"].firstMatch
        XCTAssertTrue(element(containing: "TR7NHq", in: app).waitForExistence(timeout: 8))
        attach(app, "Token in Activity")
        row.tap()
        XCTAssertTrue(element(containing: "Known token", in: app).waitForExistence(timeout: 8))
        XCTAssertTrue(element(containing: "Token contract", in: app).exists)
        XCTAssertTrue(element(containing: "USDT", in: app).exists)
        XCTAssertTrue(app.buttons["Copy address"].exists)
        attach(app, "Token receipt")
    }

    @MainActor
    func testActivityShowsNFTAddressAndID() throws {
        // Public fixture 1, ERC-721 safeTransferFrom of #42 at 0x1111…1111.
        let app = activityAfterSigning("UR:ETH-SIGN-REQUEST/OLADTPDAGDAEBYCPEOFYGOFGKTLONLPKRKSFUTWYZMAOHDMHAOYALGADLALRFRNYSGAELRKTECMWAELSADLNNBMWBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYBYLAROIEFWLRDMBAAEAEAEAEAEAEAEAEAEAEAEAEMKHDWSZCCNDNFZEOVEKIMHAEFSFPWPEEWPPLTNMWAEAEAEAEAEAEAEAEAEAEAEAECPCPCPCPCPCPCPCPCPCPCPCPCPCPCPCPCPCPCPCPAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEAEDRRTAXAAAAADAHTAADDYOEADLECSDWYKCSFNYKAEYKAEWKAEWKAOCYJKSKTNBKAMGHMKHDWSZCCNDNFZEOVEKIMHAEFSFPWPEEWPPLTNMWHPDNAAKN")
        XCTAssertTrue(element(containing: "0x111111…1111", in: app).waitForExistence(timeout: 8))
        app.buttons["activity.row"].firstMatch.tap()
        XCTAssertTrue(element(containing: "NFT contract", in: app).waitForExistence(timeout: 8))
        XCTAssertTrue(element(labeled: "Token ID", in: app).exists)
        XCTAssertTrue(element(labeled: "42", in: app).exists)
        XCTAssertTrue(app.buttons["Copy address"].exists)
        XCTAssertFalse(element(containing: "Known token", in: app).exists)
        attach(app, "NFT receipt")
    }

    /// A public fixture TRC20 transfer has a visible energy budget and four
    /// background explanations. Opening them does not authorize a request.
    @MainActor
    func testTronReviewGroupsOfflineNotes() throws {
        let app = launch(fixtures: 1)
        app.tabBars.buttons["Scan"].tap()
        tap(app.buttons["signing.paste"], in: app)
        let payload = app.textViews["signing.payload"]
        XCTAssertTrue(payload.waitForExistence(timeout: 3))
        typePayload(tronTokenTransfer, into: payload, in: app)
        tap(app.buttons["signing.decode"], in: app)

        let sign = app.buttons["signing.authorize"]
        XCTAssertTrue(sign.waitForExistence(timeout: 20))
        XCTAssertTrue(sign.isEnabled)
        XCTAssertTrue(element(containing: "Known public contract", in: app).exists)
        XCTAssertTrue(element(containing: "150 TRX", in: app).exists)
        XCTAssertFalse(app.buttons["signing.risk"].exists)
        let notes = app.buttons["review.notes"]
        XCTAssertTrue(notes.label.contains("Additional information") && notes.label.contains("4"), notes.label)
        let explanation = element(containing: "The fee limit caps only", in: app)
        XCTAssertFalse(explanation.exists)
        attach(app, "TRON notes collapsed")
        tap(notes, in: app)
        XCTAssertTrue(explanation.waitForExistence(timeout: 4))
        XCTAssertTrue(element(containing: "Owner permission ID 0", in: app).exists)
        scrollReviewUp(in: app)
        attach(app, "TRON notes expanded")
        tap(notes, in: app)
        XCTAssertTrue(explanation.waitForNonExistence(timeout: 4))
        XCTAssertTrue(sign.isEnabled)
        app.buttons["signing.reject"].tap()
    }

    /// A dApp approval names the spender when the bundled library knows it, and
    /// says so plainly when it does not. Nothing is fetched either way.
    @MainActor
    func testApprovalNamesAKnownSpenderAndFlagsAnUnlistedOne() throws {
        let app = launch(fixtures: 1)
        app.tabBars.buttons["Scan"].tap()
        tap(app.buttons["signing.paste"], in: app)
        let payload = app.textViews["signing.payload"]
        XCTAssertTrue(payload.waitForExistence(timeout: 3))
        typePayload(approveKnownSpenderRequest, into: payload, in: app)
        tap(app.buttons["signing.decode"], in: app)

        XCTAssertTrue(app.navigationBars["Review Request"].waitForExistence(timeout: 20))
        let notice = app.descendants(matching: .any).matching(identifier: "review.contractNotice").firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 20), "The review carries the known-contract notice.")
        XCTAssertTrue(notice.label.contains("Permit2") && notice.label.contains("Uniswap"),
                      "The notice names the deployment: \(notice.label)")
        XCTAssertTrue(notice.label.contains("Known public contract"), notice.label)
        let critical = app.descendants(matching: .any).matching(identifier: "review.critical.0").firstMatch
        XCTAssertTrue(critical.waitForExistence(timeout: 5))
        XCTAssertTrue(critical.label.contains("UNLIMITED"), critical.label)
        XCTAssertFalse(app.buttons["signing.authorize"].isEnabled)
        let notes = app.buttons["review.notes"]
        let risk = app.buttons["signing.risk"]
        XCTAssertTrue(notes.waitForExistence(timeout: 3))
        XCTAssertTrue(risk.exists)
        for _ in 0..<4 where notes.frame.maxY > risk.frame.minY - 10 { scrollReviewUp(in: app) }
        XCTAssertLessThan(notes.frame.maxY, risk.frame.minY)
        XCTAssertGreaterThan(notes.frame.minY, app.navigationBars.firstMatch.frame.maxY)
        attach(app, "Known spender with unlimited approval")
        tap(notes, in: app)
        XCTAssertTrue(element(containing: "Contract identity, current permissions", in: app).waitForExistence(timeout: 4))
        XCTAssertEqual(notes.value as? String, "Shown")
        XCTAssertFalse(app.buttons["signing.authorize"].isEnabled)
        XCTAssertTrue(critical.exists)
        XCTAssertTrue(scrollToExistence(element(containing: "Spender (known contract)", in: app), in: app),
                      "Details repeat the identification as a field.")
        XCTAssertFalse(element(containing: "not in the bundled list", in: app).exists,
                       "A listed spender is never also called unlisted.")
        app.buttons["signing.reject"].tap()

        XCTAssertTrue(app.buttons["signing.scan"].waitForExistence(timeout: 5))
        tap(app.buttons["signing.paste"], in: app)
        XCTAssertTrue(payload.waitForExistence(timeout: 3))
        typePayload(approveUnlistedSpenderRequest, into: payload, in: app)
        tap(app.buttons["signing.decode"], in: app)

        XCTAssertTrue(app.navigationBars["Review Request"].waitForExistence(timeout: 20))
        let unlisted = app.descendants(matching: .any).matching(identifier: "review.contractNotice").firstMatch
        XCTAssertTrue(unlisted.waitForExistence(timeout: 20))
        XCTAssertTrue(unlisted.label.contains("Spender is not a known contract"), unlisted.label)
        XCTAssertFalse(element(containing: "Contract identity, current permissions", in: app).exists)
        XCTAssertFalse(unlisted.label.contains("Permit2"), unlisted.label)
        XCTAssertTrue(scrollToExistence(element(containing: "not in the bundled list of known public contracts", in: app), in: app),
                      "The warning says what to check before signing.")
    }

    /// The scan button on the wallet list opens the camera itself, rather than
    /// only moving to the Scan tab and leaving another tap to make.
    @MainActor
    func testWalletsScanButtonOpensTheCameraDirectly() throws {
        let app = launch(fixtures: 1)
        XCTAssertTrue(app.buttons["wallets.scan"].waitForExistence(timeout: 10))
        app.buttons["wallets.scan"].tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let close = app.buttons["Close"]
        for _ in 0..<20 where !close.exists {
            let permission = springboard.alerts.firstMatch
            if permission.exists {
                for label in ["Allow", "OK"] where permission.buttons[label].exists {
                    permission.buttons[label].tap(); break
                }
            }
            _ = close.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(close.exists, "The camera opens straight from the wallet list.")
        XCTAssertTrue(app.staticTexts["Scan Request"].exists)
        close.tap()
        // Closing it leaves the person on Scan, where the request would be reviewed.
        XCTAssertTrue(app.buttons["signing.scan"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testScanCardOpensCameraWithoutPassword() throws {
        let app = launch(fixtures: 1)
        app.tabBars.buttons["Scan"].tap()
        let card = app.buttons["signing.scan"]
        tap(card, in: app)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let permission = springboard.alerts.firstMatch
        let close = app.buttons["Close"]
        for _ in 0..<20 where !close.exists {
            if permission.exists {
                for label in ["Allow", "OK"] where permission.buttons[label].exists {
                    permission.buttons[label].tap(); break
                }
            }
            _ = close.waitForExistence(timeout: 1)
        }
        XCTAssertTrue(close.exists, "The scanner sheet opens once the camera permission is answered.")
        XCTAssertTrue(app.staticTexts["Scan Request"].exists)
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
        close.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
    }

    // MARK: - Wallets

    @MainActor
    func testConnectAndAddressesUsePublicDataOnly() throws {
        let app = launch(fixtures: 3)
        XCTAssertEqual(walletCards(in: app).count, 3)
        // Wallets are labelled by their master fingerprint (public test phrase: 73C5DA0A).
        XCTAssertTrue(element(containing: "Fingerprint 73C5DA0A", in: app).waitForExistence(timeout: 10))
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "wallet.connect.")).firstMatch.tap()
        // Wallet level: where the page opens, one animated QR for every chain, in a single form (no Simple/Full choice).
        XCTAssertTrue(app.navigationBars["Pair Wallet"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.segmentedControls["connect.walletMode"].exists)
        XCTAssertTrue(element(containing: "bc1q, bc1p, 3, 1", in: app).waitForExistence(timeout: 10),
                      "The page says it carries every Bitcoin address type.")
        XCTAssertTrue(element(containing: "all three Solana addresses", in: app).exists)
        XCTAssertTrue(app.descendants(matching: .any)["connect.walletQR"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(waitUntilEnabled(app.buttons["connect.copy"]))
        XCTAssertTrue(scrollToExistence(element(containing: "bittool-signer-wallet v2", in: app), in: app))
        XCTAssertTrue(scrollToExistence(element(containing: "BitTool Wallet 1.1.0 or later", in: app), in: app),
                      "The page says which wallet version can read a v2 code.")
        XCTAssertTrue(scrollToExistence(element(containing: "BitTool Wallet", in: app), in: app), "BitTool Wallet is listed for wallet-level pairing.")
        app.swipeDown(); app.swipeDown(); app.swipeDown(); app.swipeDown()
        app.segmentedControls["connect.level"].buttons["Coin Level"].tap()
        XCTAssertTrue(app.navigationBars["Pair Bitcoin"].waitForExistence(timeout: 5))
        // Each coin-level QR shows what it carries, collapsed until tapped.
        let payloadToggle = app.buttons["connect.payloadToggle"]
        XCTAssertTrue(scrollToExistence(payloadToggle, in: app))
        tap(payloadToggle, in: app)
        let payloadText = app.staticTexts["connect.payload"]
        XCTAssertTrue(payloadText.waitForExistence(timeout: 5))
        XCTAssertTrue(payloadText.label.contains("master-fingerprint"))
        XCTAssertTrue(element(containing: "1942346250 is fingerprint 73C5DA0A", in: app).exists)
        app.swipeDown(); app.swipeDown(); app.swipeDown()
        for (chain, title) in [("evm", "Pair EVM"), ("tron", "Pair TRON"), ("solana", "Pair Solana"), ("bitcoin", "Pair Bitcoin")] {
            app.buttons["chain." + chain].tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
        }
        // TRON exports any address index, not just 0–99.
        app.buttons["chain.tron"].tap()
        let index = app.textFields["connect.tronIndex.field"]
        XCTAssertTrue(index.waitForExistence(timeout: 5))
        index.tap()
        index.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        index.typeText("123456")
        if app.toolbars.buttons["Done"].exists { app.toolbars.buttons["Done"].tap() }
        XCTAssertTrue(element(containing: "m/44'/195'/0'/0/123456", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntilEnabled(app.buttons["connect.copy"]), "The address for index 123456 is exported.")
        // TRON wallets can only watch an address; none is listed as a QR signer, and Ownbit is gone.
        XCTAssertTrue(scrollToExistence(element(containing: "Watch only", in: app), in: app))
        XCTAssertFalse(element(containing: "Watch and sign by QR", in: app).exists)
        XCTAssertTrue(scrollToExistence(element(containing: "TokenPocket", in: app), in: app))
        XCTAssertFalse(element(containing: "Ownbit", in: app).exists)
        app.buttons["chain.bitcoin"].tap()
        XCTAssertTrue(app.navigationBars["Pair Bitcoin"].waitForExistence(timeout: 5))
        XCTAssertTrue(scrollToExistence(element(containing: "Watch and sign by QR", in: app), in: app))
        XCTAssertTrue(scrollToExistence(element(containing: "Sparrow", in: app), in: app))
        XCTAssertTrue(scrollToExistence(element(containing: "BlueWallet", in: app), in: app))
        XCTAssertFalse(app.segmentedControls["pairing.outputMode"].buttons["Public Key"].exists, "The non-standard leaf-key export is gone.")
        // Switching levels keeps each side as it was.
        app.swipeDown(); app.swipeDown()
        app.segmentedControls["connect.level"].buttons["Wallet Level"].tap()
        XCTAssertTrue(app.navigationBars["Pair Wallet"].waitForExistence(timeout: 5))
        app.segmentedControls["connect.level"].buttons["Coin Level"].tap()
        XCTAssertTrue(app.navigationBars["Pair Bitcoin"].waitForExistence(timeout: 5), "Coin level is kept as it was.")
        XCTAssertFalse(app.secureTextFields.firstMatch.exists, "Pairing never asks for a password.")
        backgroundAndReactivate(app)
        XCTAssertTrue(app.navigationBars["Pair Bitcoin"].waitForExistence(timeout: 5))
        goBack(in: app)

        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "wallet.addresses.")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Addresses"].waitForExistence(timeout: 5))
        let first = app.buttons["address.row.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        XCTAssertTrue(first.label.replacingOccurrences(of: " ", with: "").contains("bc1q"))
        app.buttons["chain.evm"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "0x")).firstMatch.waitForExistence(timeout: 20))
        // TRON lists plain addresses under a plain-language header, with no derivation path.
        app.buttons["chain.tron"].tap()
        XCTAssertTrue(element(containing: "TRX and TRC-20", in: app).waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["address.row.0"].waitForExistence(timeout: 20))
        XCTAssertFalse(element(containing: "195'", in: app).exists)
        app.buttons["chain.solana"].tap()
        for profile in ["Standard", "Trust", "Legacy"] {
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", profile)).firstMatch.waitForExistence(timeout: 20),
                          "Solana lists every supported derivation path.")
        }
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Standard")).firstMatch.tap()
        XCTAssertTrue(element(containing: "Derivation path", in: app).waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
    }

    @MainActor
    func testPasswordChangeProtectsRecoveryPhrase() throws {
        let app = launch(fixtures: 1)
        walletCards(in: app).firstMatch.tap()
        tap(app.buttons["detail.changePassword"], in: app)
        let current = app.secureTextFields["Current wallet password"]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        type("Wrong-Password1!", into: current)
        type("Updated-Test-Password2!", into: app.secureTextFields["New password"])
        type("Updated-Test-Password2!", into: app.secureTextFields["Confirm new password"])
        tap(app.buttons["vaultManagement.submit"], in: app)
        XCTAssertTrue(element(containing: "password is incorrect", in: app).waitForExistence(timeout: 30),
                      "A wrong current password must be reported, not silently ignored.")
        clear(current, count: "Wrong-Password1!".count)
        type(fixturePassword, into: current)
        tap(app.buttons["vaultManagement.submit"], in: app)
        XCTAssertTrue(app.navigationBars["Change Password"].waitForNonExistence(timeout: 60))
        XCTAssertTrue(app.buttons["detail.recoveryPhrase"].exists, "Changing the password keeps the wallet page open.")

        tap(app.buttons["detail.recoveryPhrase"], in: app)
        let password = app.secureTextFields["Wallet password"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        type(fixturePassword, into: password)
        tap(app.buttons["vaultManagement.submit"], in: app)
        XCTAssertTrue(element(containing: "password is incorrect", in: app).waitForExistence(timeout: 30),
                      "The previous password no longer opens the wallet.")
        type("Updated-Test-Password2!", into: password)
        tap(app.buttons["vaultManagement.submit"], in: app)
        XCTAssertTrue(app.buttons["recovery.reveal"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.descendants(matching: .any)["recovery.word.0"].firstMatch.exists)

        backgroundAndReactivate(app)
        XCTAssertTrue(password.waitForExistence(timeout: 5), "Backgrounding discards the decrypted phrase.")
        XCTAssertFalse(app.buttons["recovery.reveal"].exists)
        app.navigationBars["Recovery Phrase"].buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["detail.recoveryPhrase"].waitForExistence(timeout: 5))
    }

    /// Forgetting the password is recoverable with the recovery phrase: importing
    /// the same phrase again offers to reset that wallet's password rather than
    /// refusing a duplicate, and the wallet keeps its identity.
    @MainActor
    func testImportingAnExistingPhraseResetsItsPasswordInPlace() throws {
        let app = launch(fixtures: 1)
        let cards = walletCards(in: app)
        let name = cards.firstMatch.label

        app.buttons["wallets.add"].tap()
        tap(app.buttons["Import Recovery Phrase"], in: app)
        if app.buttons["onboarding.next"].waitForExistence(timeout: 3) {
            for _ in 0..<3 { tap(app.buttons["onboarding.next"], in: app) }
        }
        let input = app.textViews["recovery.input.visible"]
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        // The fixture wallet's own phrase, with no BIP39 passphrase.
        input.tap(); input.typeText("abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about")
        tap(app.buttons["setup.import"], in: app)

        let finish = app.buttons["setup.finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 20))
        XCTAssertTrue(app.navigationBars["Reset Password"].waitForExistence(timeout: 30),
                      "An identical phrase offers to reset that wallet's password.")
        XCTAssertFalse(element(containing: "If you forget this password", in: app).exists,
                       "The hint describes what this screen is already doing.")

        let newPassword = "Recovered-Test-Password3!"
        type(newPassword, into: app.secureTextFields["Wallet password"])
        type(newPassword, into: app.secureTextFields["Confirm password"])
        tap(finish, in: app)
        XCTAssertTrue(app.staticTexts["Password Reset"].waitForExistence(timeout: 60))
        tap(app.buttons["setup.done"], in: app)

        // One wallet, the same one: a reset is not an import.
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 20))
        XCTAssertEqual(cards.count, 1, "The wallet is reset in place, never duplicated.")
        XCTAssertEqual(cards.firstMatch.label, name, "It keeps its name and identity.")

        // Only the new password opens it now.
        cards.firstMatch.tap()
        tap(app.buttons["detail.recoveryPhrase"], in: app)
        let password = app.secureTextFields["Wallet password"]
        XCTAssertTrue(password.waitForExistence(timeout: 5))
        type(fixturePassword, into: password)
        tap(app.buttons["vaultManagement.submit"], in: app)
        XCTAssertTrue(element(containing: "password is incorrect", in: app).waitForExistence(timeout: 30),
                      "The forgotten password no longer opens the wallet.")
        type(newPassword, into: password)
        tap(app.buttons["vaultManagement.submit"], in: app)
        XCTAssertTrue(app.buttons["recovery.reveal"].waitForExistence(timeout: 30),
                      "The new password opens the same recovery phrase.")
    }

    @MainActor
    func testRenameThenDeleteLastWalletReturnsToWelcome() throws {
        let app = launch(fixtures: 1)
        walletCards(in: app).firstMatch.tap()
        // The wallet page also opens Connect on its wallet-level QR.
        tap(app.buttons["detail.connect.wallet"], in: app)
        XCTAssertTrue(app.navigationBars["Pair Wallet"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["connect.walletQR"].firstMatch.waitForExistence(timeout: 20))
        goBack(in: app)
        XCTAssertTrue(app.navigationBars["Public fixture 1"].waitForExistence(timeout: 10), "Back returns to the wallet page.")
        // Picking a chain is a coin-level choice, so that page opens on Coin
        // Level for that chain, not on the wallet-level QR.
        for (chain, title) in [("bitcoin", "Pair Bitcoin"), ("tron", "Pair TRON")] {
            tap(app.buttons["detail.connect." + chain], in: app)
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), "A chain row opens on Coin Level.")
            XCTAssertTrue(app.segmentedControls["connect.level"].buttons["Coin Level"].isSelected)
            goBack(in: app)
            XCTAssertTrue(app.navigationBars["Public fixture 1"].waitForExistence(timeout: 10))
        }
        tap(app.buttons["detail.rename"], in: app)
        let alert = app.alerts["Rename Wallet"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        let field = alert.textFields.firstMatch
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Public fixture 1".count) + "Travel Signer")
        alert.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Travel Signer"].waitForExistence(timeout: 5))

        tap(app.buttons["detail.delete"], in: app)
        let submit = app.buttons["vaultManagement.submit"]
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        XCTAssertFalse(submit.isEnabled, "Deleting requires confirming the deletion itself.")
        setSwitch(app.switches["delete.backupConfirmed"], on: true, in: app)
        // The password is asked for in its own prompt, after biometrics where the
        // device has them, and nothing is deleted until it is right.
        tap(submit, in: app)
        let prompt = app.secureTextFields["delete.password"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 20), "Deleting asks for the wallet password.")
        XCTAssertTrue(app.buttons["delete.password.reveal"].exists)
        type("Wrong-Password1!", into: prompt)
        tap(app.buttons["delete.confirm"], in: app)
        XCTAssertTrue(element(containing: "password is incorrect", in: app).waitForExistence(timeout: 30),
                      "A wrong password must be reported and must not delete anything.")
        XCTAssertTrue(app.navigationBars["Delete Wallet"].exists, "The wallet is still there.")
        tap(submit, in: app)
        XCTAssertTrue(prompt.waitForExistence(timeout: 20))
        type(fixturePassword, into: prompt)
        tap(app.buttons["delete.confirm"], in: app)
        XCTAssertTrue(app.buttons["welcome.create"].waitForExistence(timeout: 30))
    }

    // MARK: - App Lock and Settings

    @MainActor
    func testAppLockColdLaunchPasswordFallbackAndShortBackground() throws {
        var app = launch(fixtures: 1, dark: true)
        let run = app.launchEnvironment["BITTOOL_SIGNER_UI_TEST_RUN"]!
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["--bittool-signer-ui-tests", "--app-lock-enabled", "--dark-appearance", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment = ["BITTOOL_SIGNER_UI_TEST_RUN": run]
        app.launch()

        XCTAssertTrue(app.staticTexts["BitTool Signer Is Locked"].waitForExistence(timeout: 15))
        XCTAssertTrue(element(containing: "Face ID was cancelled", in: app).waitForExistence(timeout: 5))
        let hiddenTab = app.tabBars.buttons["Scan"]
        XCTAssertFalse(hiddenTab.exists && hiddenTab.isHittable, "Nothing behind the lock is reachable.")
        attach(app, "App Lock — dark")
        app.buttons["appLock.usePassword"].tap()
        let password = app.secureTextFields["Wallet password"]
        XCTAssertTrue(password.waitForExistence(timeout: 3))
        type("Wrong-Password1!", into: password)
        app.buttons["appLock.unlock"].tap()
        XCTAssertTrue(element(containing: "password is incorrect", in: app).waitForExistence(timeout: 30))
        type(fixturePassword, into: password)
        app.buttons["appLock.unlock"].tap()
        XCTAssertTrue(app.staticTexts["BitTool Signer Is Locked"].waitForNonExistence(timeout: 30))

        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "wallet.addresses.")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Addresses"].waitForExistence(timeout: 5))
        backgroundAndReactivate(app)
        XCTAssertTrue(app.navigationBars["Addresses"].waitForExistence(timeout: 5), "A short visit elsewhere keeps the page.")
        XCTAssertFalse(app.staticTexts["BitTool Signer Is Locked"].exists, "The grace period applies to short background visits.")
    }

    @MainActor
    func testSettingsReferencePagesAndGuide() throws {
        let app = launch(fixtures: 1)
        app.tabBars.buttons["Settings"].tap()
        let lock = app.switches["settings.appLock"]
        XCTAssertTrue(lock.waitForExistence(timeout: 5))
        XCTAssertEqual(lock.value as? String, "0")
        lock.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertTrue(element(containing: "Face ID was cancelled", in: app).waitForExistence(timeout: 5))
        XCTAssertEqual(lock.value as? String, "0", "App Lock only turns on after successful biometrics.")

        let directory = "Networks, Tokens & Contracts"
        tap(app.buttons[directory], in: app)
        XCTAssertTrue(app.navigationBars[directory].waitForExistence(timeout: 5))
        tap(app.buttons["network.solana"], in: app)
        XCTAssertTrue(app.navigationBars["Solana"].waitForExistence(timeout: 5))
        let tokens = app.cells.firstMatch
        XCTAssertTrue(tokens.waitForExistence(timeout: 5), "The bundled registry lists Solana tokens.")
        goBack(in: app)
        tap(app.buttons["network.ethereum"], in: app)
        XCTAssertTrue(app.navigationBars["Ethereum"].waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap(); search.typeText("tether")
        XCTAssertTrue(element(containing: "USDT", in: app).waitForExistence(timeout: 3))
        XCTAssertFalse(element(containing: "USD Coin", in: app).exists, "Search filters the list.")
        // The same page browses the known-contract library for this network.
        if search.buttons["Clear text"].exists { search.buttons["Clear text"].tap() }
        let contracts = app.segmentedControls.buttons.element(boundBy: 1)
        XCTAssertTrue(contracts.waitForExistence(timeout: 5), "Ethereum has both tokens and contracts.")
        contracts.tap()
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 5), "The bundled library lists Ethereum contracts.")
        search.tap(); search.typeText("permit2")
        XCTAssertTrue(element(containing: "Permit2", in: app).waitForExistence(timeout: 3))
        XCTAssertFalse(element(containing: "Seaport", in: app).exists, "Search filters the contract list.")
        goBack(in: app)
        if !app.navigationBars[directory].waitForExistence(timeout: 2) { goBack(in: app) }
        XCTAssertTrue(app.navigationBars[directory].waitForExistence(timeout: 5))
        // Deterministic deployments are reachable as their own row.
        tap(app.buttons["contracts.everyChain"], in: app)
        XCTAssertTrue(app.navigationBars["All EVM networks"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.segmentedControls.firstMatch.exists, "A contracts-only page carries no picker.")
        goBack(in: app)
        XCTAssertTrue(app.navigationBars[directory].waitForExistence(timeout: 5))
        goBack(in: app)

        tap(app.buttons["Compatibility"], in: app)
        XCTAssertTrue(app.navigationBars["Compatibility"].waitForExistence(timeout: 3))
        backgroundAndReactivate(app)
        XCTAssertTrue(app.navigationBars["Compatibility"].waitForExistence(timeout: 3))

        // The page opens on Formats, which names the wire version the wallet-level
        // QR actually carries. Pinned here because it is written as a literal: it
        // went on saying v1 for a while after the payload became v2.
        XCTAssertTrue(scrollToExistence(element(containing: "bittool-signer-wallet v2", in: app), in: app),
                      "The Formats tab names the current wallet-level wire version.")

        // The Wallets tab lists every wallet with a site to copy, behind a
        // notice that none of them is verified or endorsed.
        app.segmentedControls["compatibility.tab"].buttons["Wallets"].tap()
        XCTAssertTrue(element(containing: "says it supports", in: app).waitForExistence(timeout: 5),
                      "The directory says the claims are unverified.")
        XCTAssertTrue(element(containing: "Anyone can submit a wallet", in: app).exists)
        XCTAssertTrue(element(containing: "BitTool is not responsible", in: app).exists)
        let sparrow = app.descendants(matching: .any)["directory.wallet.Sparrow"].firstMatch
        XCTAssertTrue(scrollToExistence(sparrow, in: app), "Every listed wallet appears in the directory.")
        XCTAssertTrue(element(containing: "sparrowwallet.com", in: app).exists, "The site is shown as copyable text.")
        XCTAssertFalse(app.links.firstMatch.exists, "No tappable links: the app has no network.")

        // Submitting a wallet is explained, not mailed: no mail client opens.
        let submit = app.buttons["directory.submit"]
        XCTAssertTrue(scrollToExistence(submit, in: app))
        tap(submit, in: app)
        XCTAssertTrue(app.navigationBars["Submit a Wallet"].waitForExistence(timeout: 5))
        XCTAssertTrue(element(containing: "support@bittool.com", in: app).exists)
        XCTAssertTrue(element(containing: "Add supported wallet", in: app).exists)
        for required in ["Wallet name", "Official website", "App icon", "Source code", "QR formats supported"] {
            XCTAssertTrue(scrollToExistence(element(containing: required, in: app), in: app), required)
        }
        goBack(in: app)
        goBack(in: app)

        // Contact Us: the publisher and an address to copy, no mail client.
        tap(app.buttons["Contact Us"], in: app)
        XCTAssertTrue(app.navigationBars["Contact Us"].waitForExistence(timeout: 5))
        XCTAssertTrue(element(containing: "BITTOOL PTE. LTD.", in: app).exists)
        XCTAssertTrue(element(containing: "support@bittool.com", in: app).exists)
        XCTAssertFalse(app.links.firstMatch.exists, "The address is text, not a mailto link.")
        goBack(in: app)

        // Open Source: the address is text, and the build is described on device.
        tap(app.buttons["settings.openSource"], in: app)
        XCTAssertTrue(app.navigationBars["Open Source"].waitForExistence(timeout: 5))
        XCTAssertTrue(element(containing: "https://github.com/bitbill/bittool-signer-ios", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(scrollToExistence(element(containing: "Signing engine", in: app), in: app))
        // The digest is read from the bundled engine, so it is 64 hex characters, never a placeholder.
        let digest = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9a-f]{64}")).firstMatch
        XCTAssertTrue(digest.waitForExistence(timeout: 10), "The engine digest is computed on device.")
        XCTAssertTrue(scrollToExistence(app.buttons["openSource.notices"], in: app))
        tap(app.buttons["openSource.notices"], in: app)
        XCTAssertTrue(app.navigationBars["Third-Party Notices"].waitForExistence(timeout: 5))
        goBack(in: app)
        goBack(in: app)

        // Legal documents are part of the app: no browser, no network.
        tap(app.buttons["Terms of Use"], in: app)
        XCTAssertTrue(app.navigationBars["Terms of Use"].waitForExistence(timeout: 5))
        XCTAssertTrue(element(containing: "Version 1.3", in: app).waitForExistence(timeout: 5))
        // Section 4 marks its warning bold: it is drawn bold, not as asterisks.
        for _ in 0..<2 { app.swipeUp() }
        XCTAssertTrue(element(containing: "nobody can put it right", in: app).waitForExistence(timeout: 3))
        XCTAssertFalse(element(containing: "**", in: app).exists, "Bold is drawn, not shown as asterisks")
        attach(app, "Terms of Use")
        goBack(in: app)
        tap(app.buttons["Privacy Policy"], in: app)
        XCTAssertTrue(app.navigationBars["Privacy Policy"].waitForExistence(timeout: 5))
        XCTAssertTrue(element(containing: "collects nothing", in: app).waitForExistence(timeout: 5))
        goBack(in: app)
        XCTAssertFalse(element(containing: "open in your browser", in: app).exists)

        XCTAssertFalse(app.buttons["Offline Setup Guide"].exists, "The guide is part of onboarding, not of Settings.")
    }

    // MARK: - Helpers

    private enum Setup { case create, restore }

    @MainActor
    private func launch(fixtures: Int = 0, dark: Bool = false, connected: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--bittool-signer-ui-tests", "--reset-ui-fixtures", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if dark { app.launchArguments.append("--dark-appearance") }
        if connected { app.launchArguments.append("--connected-fixture") }
        app.launchEnvironment = ["BITTOOL_SIGNER_UI_TEST_RUN": UUID().uuidString, "BITTOOL_SIGNER_UI_FIXTURE_COUNT": String(fixtures)]
        app.launch()
        if fixtures > 0 {
            let cards = walletCards(in: app)
            let deadline = Date().addingTimeInterval(150)
            while cards.count < fixtures && Date() < deadline { usleep(250_000) }
            XCTAssertEqual(cards.count, fixtures, "Fixture wallets must finish loading.")
            // Fixtures are created behind the Welcome screen; let the switch to the
            // wallet list finish so the first tap is not lost in the transition.
            sleep(1)
        } else {
            XCTAssertTrue(app.buttons["welcome.create"].waitForExistence(timeout: 20))
        }
        return app
    }

    @MainActor
    private func walletCards(in app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "wallet.card."))
    }

    @MainActor
    private func openSetup(_ mode: Setup, in app: XCUIApplication) {
        let start = app.buttons[mode == .create ? "welcome.create" : "welcome.import"]
        // A just-dismissed setup sheet may still be animating away.
        let deadline = Date().addingTimeInterval(5)
        while !(start.exists && start.isHittable) && Date() < deadline { usleep(200_000) }
        start.tap()
        // Under load the sheet can take a moment; tap again only if nothing opened.
        let opened = app.buttons["onboarding.next"].waitForExistence(timeout: 5) || !(start.exists && start.isHittable)
        if !opened { start.tap() }
        if app.buttons["onboarding.next"].waitForExistence(timeout: 3) {
            for _ in 0..<3 { tap(app.buttons["onboarding.next"], in: app) }
        }
    }

    @MainActor
    private func element(labeled label: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    @MainActor
    private func element(containing text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    @MainActor
    private func assertStep(_ step: Int, of total: Int, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let header = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Step \(step) of \(total)")).firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 15), "Expected setup step \(step) of \(total).", file: file, line: line)
    }

    /// Lists create rows lazily, so an off-screen row only exists after scrolling to it.
    @MainActor
    private func scrollToExistence(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        if element.waitForExistence(timeout: 3) { return true }
        for _ in 0..<6 { app.swipeUp(); if element.waitForExistence(timeout: 1) { return true } }
        for _ in 0..<10 { app.swipeDown(); if element.waitForExistence(timeout: 1) { return true } }
        return false
    }

    /// Scrolls until `element` sits fully above `bar` (a control in a bottom action bar).
    @MainActor
    private func scrollClear(of bar: XCUIElement, _ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(scrollToExistence(element, in: app))
        for _ in 0..<4 where bar.exists && element.frame.maxY > bar.frame.minY - 60 {
            app.swipeUp()
        }
    }

    /// Move one section without flinging the target past the navigation bar.
    /// The disabled Sign button can overlap a row XCTest reports as hittable.
    @MainActor
    private func scrollReviewUp(in app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.63))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    @MainActor
    private func tap(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(scrollToExistence(element, in: app), "Missing element: \(element)", file: file, line: line)
        if !element.isHittable { dismissKeyboard(in: app) }
        for _ in 0..<4 where !element.isHittable { app.swipeUp() }
        for _ in 0..<6 where !element.isHittable { app.swipeDown() }
        XCTAssertTrue(element.isHittable, "Element is not hittable: \(element)", file: file, line: line)
        element.tap()
    }

    /// A sheet's action button can be covered by the keyboard. Tapping the
    /// navigation bar puts the keyboard away without changing anything.
    @MainActor
    private func dismissKeyboard(in app: XCUIApplication) {
        guard app.keyboards.element(boundBy: 0).exists else { return }
        // The keyboard's own Done button where it has one. The middle of the
        // navigation bar is not neutral everywhere: on the import screen it holds
        // the BIP39 / SLIP-39 picker, and a tap there switches the backup type.
        let keyboardTop = app.keyboards.element(boundBy: 0).frame.minY
        let done = app.buttons.matching(NSPredicate(format: "label == %@", "Done")).allElementsBoundByIndex
            .first { $0.isHittable && abs($0.frame.midY - keyboardTop) < 80 }
        if let done {
            done.tap()
        } else {
            let bar = app.navigationBars.firstMatch
            guard bar.exists else { return }
            let picker = app.segmentedControls["setup.format"]
            let x = picker.exists ? picker.frame.minX - 10 - bar.frame.minX : bar.frame.width / 2
            bar.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: bar.frame.height / 2)).tap()
        }
        for _ in 0..<10 where app.keyboards.element(boundBy: 0).exists { usleep(200_000) }
    }

    /// Types a long QR payload into the paste sheet and checks it arrived whole.
    /// `typeText` drops characters when the simulator is loaded (several clones
    /// running the suite at once), which turns into a checksum failure and a
    /// decode that never produces a review. Verifying and retyping keeps the
    /// test about the app instead of about the keyboard.
    @MainActor
    private func typePayload(_ text: String, into field: XCUIElement, in app: XCUIApplication,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(field.waitForExistence(timeout: 5), file: file, line: line)
        for attempt in 0..<3 {
            field.tap()
            if attempt > 0 {
                field.press(forDuration: 1.0)
                if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
                field.typeText(XCUIKeyboardKey.delete.rawValue)
            }
            field.typeText(text)
            if (field.value as? String) == text { return }
        }
        XCTFail("The payload could not be typed whole: \((field.value as? String)?.count ?? 0) of \(text.count) characters.",
                file: file, line: line)
    }

    @MainActor
    private func type(_ text: String, into field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(field.waitForExistence(timeout: 5), file: file, line: line)
        field.tap()
        field.typeText(text)
    }

    @MainActor
    private func clear(_ field: XCUIElement, count: Int) {
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count))
    }

    @MainActor
    private func setSwitch(_ toggle: XCUIElement, on: Bool, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let target = on ? "1" : "0"
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), file: file, line: line)
        guard toggle.value as? String != target else { return }
        tap(toggle, in: app, file: file, line: line)
        // A SwiftUI toggle only flips on its switch, which sits at the trailing edge.
        if toggle.value as? String != target { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap() }
        XCTAssertEqual(toggle.value as? String, target, file: file, line: line)
    }

    @MainActor
    private func goBack(in app: XCUIApplication) {
        let bar = app.navigationBars.firstMatch
        // On a folded Duo the system moves Back out of the navigation bar.
        let back = app.buttons.matching(identifier: "BackButton").firstMatch
        if back.exists { back.tap() } else { bar.buttons.element(boundBy: 0).tap() }
    }

    /// Types once the field has the keyboard. A field just scrolled into place
    /// can still be moving when it is tapped, and the tap then misses it.
    @MainActor
    private func typeWhenFocused(_ text: String, into field: XCUIElement, in app: XCUIApplication,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(field.waitForExistence(timeout: 5), file: file, line: line)
        sleep(1)
        for _ in 0..<3 {
            field.tap()
            if app.keyboards.firstMatch.waitForExistence(timeout: 2) { break }
            sleep(1)
        }
        field.typeText(text)
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    @MainActor
    private func backgroundAndReactivate(_ app: XCUIApplication, minimumDuration: TimeInterval = 0) {
        // Some folded simulators leave the scene in front after a simulated Home press.
        // Switch to another app in that case and require a real background transition.
        XCUIDevice.shared.press(.home)
        if !app.wait(for: .runningBackground, timeout: 5), app.state == .runningForeground {
            XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
        }
        XCTAssertTrue(app.state == .runningBackgroundSuspended || app.wait(for: .runningBackground, timeout: 5)
                      || app.state == .runningBackgroundSuspended,
                      "The app must actually enter background before testing restoration.")
        if minimumDuration > 0 {
            XCTAssertFalse(app.wait(for: .notRunning, timeout: minimumDuration))
        }
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
    }

    @MainActor
    private func assertEmptySecureField(_ field: XCUIElement, placeholder: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(field.waitForExistence(timeout: 5), file: file, line: line)
        let value = field.value as? String
        XCTAssertTrue(value == nil || value == "" || value == placeholder, "A password typed before backgrounding must be cleared.", file: file, line: line)
    }

    @MainActor
    private func waitUntilEnabled(_ element: XCUIElement, timeout: TimeInterval = 20) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Reveals the concealed phrase with one tap and reads it into memory only.
    @MainActor
    private func revealWords(in app: XCUIApplication, count: Int = 12) -> [String] {
        tap(app.buttons["recovery.reveal"], in: app)
        XCTAssertTrue(app.descendants(matching: .any)["recovery.word.0"].firstMatch.waitForExistence(timeout: 3))
        return (0..<count).map { index in
            let cell = app.descendants(matching: .any)["recovery.word.\(index)"].firstMatch
            XCTAssertTrue(cell.exists)
            // The combined label holds the position and one word. Never place
            // the label or word into diagnostics.
            let components = cell.label.split { !$0.isASCII || !$0.isLetter }
            XCTAssertTrue(components.count == 1, "Each recovery cell must contain one English word.")
            return components.first.map(String.init) ?? ""
        }
    }

    /// Blank positions of the fill-in check, ascending.
    @MainActor
    private func blankPositions(in app: XCUIApplication) -> [Int] {
        let prefix = "verification.slot."
        let slots = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
        XCTAssertTrue(slots.firstMatch.waitForExistence(timeout: 5))
        return slots.allElementsBoundByIndex.compactMap { Int($0.identifier.dropFirst(prefix.count)) }.sorted()
    }

    @MainActor
    private func chipLabels(in app: XCUIApplication) -> [String] {
        (0..<8).compactMap { index in
            let chip = app.buttons["verification.chip.\(index)"]
            return chip.exists ? chip.label : nil
        }
    }

    /// Taps the missing words in order (or with the first two differing words swapped).
    @MainActor
    private func fill(_ positions: [Int], words: [String], swapped: Bool = false, in app: XCUIApplication) {
        var order = positions.map { words[$0] }
        if swapped, let other = order.indices.dropFirst().first(where: { order[$0] != order[0] }) {
            order.swapAt(0, other)
        }
        for word in order {
            let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@ AND value == %@",
                                                        "verification.chip.", word, "Available")).firstMatch
            tap(chip, in: app)
        }
    }

    @MainActor
    private func assertBlanksEmpty(_ positions: [Int], in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for position in positions {
            let value = app.buttons["verification.slot.\(position)"].value as? String
            XCTAssertTrue(value?.hasPrefix("Empty") == true, "Blanks start empty.", file: file, line: line)
        }
    }
}
