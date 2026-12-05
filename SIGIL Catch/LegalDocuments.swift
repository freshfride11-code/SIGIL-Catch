import Foundation

/// The terms and the privacy policy a player accepts on the first launch.
///
/// The words live in the app rather than on a server: the gate that asks for
/// them opens before a connection is certain, and it has to show exactly the
/// text the player agrees to. Editing them here changes both the gate and the
/// copy that Settings opens later.
enum LegalDocument: String, CaseIterable, Identifiable {
    case terms
    case privacy

    var id: String { rawValue }

    /// The short label on the tab that selects the document.
    var tabTitle: String {
        switch self {
        case .terms: "TERMS"
        case .privacy: "PRIVACY"
        }
    }

    /// The heading the reader shows above the text.
    var title: String {
        switch self {
        case .terms: "Terms & Conditions"
        case .privacy: "Privacy Policy"
        }
    }

    var text: String {
        switch self {
        case .terms: Self.termsAndConditions
        case .privacy: Self.privacyPolicy
        }
    }

    // MARK: Text

    private static let termsAndConditions = """
    Terms & Conditions

    These terms and conditions apply to the Ballaster app for mobile devices, together with any related services operated by Allen Tackie (collectively, the "Application"). Allen Tackie is hereby referred to as the "Service Provider".

    By downloading or using the Application, you agree to these Terms and Conditions. You should read them carefully before using the Application.

    The Application is rated 13+: some of its soundtrack is written for listeners of 13 and over, and it is not intended for children under 13, or such higher age as required by applicable law. If you are below that age, a parent or legal guardian must review and accept these Terms on your behalf.

    License to use the Application
    Subject to your compliance with these Terms, the Service Provider grants you a limited, non-exclusive, non-transferable, revocable license to install and use the Application on a mobile device for personal or internal business purposes. You may not reproduce, distribute, modify, create derivative works from, reverse engineer, decompile, or disassemble the Application, except as and only to the extent that such activity is expressly permitted by applicable law.

    Intellectual Property
    The Service Provider retains all intellectual property rights in the Application, including its code, design, music, trademarks, service marks, trade names, logos, and branding (the "IP"). The soundtrack was made with Suno on a paid plan whose terms allow its commercial use, and the Service Provider holds that licence for this Application; it may not be extracted, resold or redistributed on its own. Nothing in these Terms grants you any license or right to use the Service Provider's trademarks, logos, or branding for any purpose. You agree not to remove, alter, or obscure any copyright, trademark, or other proprietary notices displayed in or on the Application.

    Termination
    The Service Provider may suspend your access to the Application or services if you materially breach these Terms. The Service Provider will provide you with written notice of the breach and, where the breach is capable of cure, you will have 14 days from receipt of notice to remedy the breach. If you fail to cure the breach within that period, the Service Provider may terminate your access.

    The Service Provider may suspend or terminate your access immediately without notice if you violate applicable law, infringe intellectual property rights, or engage in activity that could cause harm to other users or the Service Provider.

    Upon termination, your right to use the Application will end and you must delete all copies from your devices.

    Your use of the Application
    The Application has no account, no sign-in, no in-app purchase, no posting and no content shared between players: nothing you type or upload is received by the Service Provider. The only thing the Application shares is your own score, through the iOS share sheet, and it leaves your device only where you choose to send it. Do not redistribute the game's music on its own as a sound pack.

    Third Party Services
    AdMob (Google) · Suno · Apple Game Center · Supabase

    The Application needs an internet connection to download some of its soundtrack and to recommend the next track, so your mobile network provider's agreement terms still apply: you may incur charges from your provider for data usage, including roaming data charges if you use the Application outside of your home territory without disabling data roaming. If you are not the bill payer for the device, they assume that you have obtained permission from the bill payer. Your device stays your responsibility: a device that runs out of battery cannot reach the Application's services, and the Service Provider cannot be held responsible for that.

    Nothing in these Terms shall limit any rights you have under applicable consumer protection laws that cannot be lawfully excluded.

    Governing Law and Jurisdiction
    These Terms and Conditions are governed by the laws of the jurisdiction in which the Service Provider is established, excluding conflict of law rules, except to the extent mandatory consumer protection laws provide otherwise.

    Any dispute arising out of or relating to these Terms will be brought before the courts that have jurisdiction under applicable law. Nothing in this clause limits any rights you may have to bring a claim in a court that is competent under mandatory law.

    Limitation of Liability
    To the fullest extent permitted by law, the Service Provider shall not be liable for any indirect, incidental, special, consequential, or punitive damages, including but not limited to lost profits, data loss, or business interruption, even if advised of the possibility of such damages.

    However, the Service Provider retains full liability for:

    Death or personal injury caused by negligence
    Fraud or fraudulent misrepresentation
    Any other liability that cannot be excluded or limited under applicable law

    To the fullest extent permitted by law, the total liability of the Service Provider for any claim shall not exceed the amount paid by you to the Service Provider for the Application in the 12 months preceding the claim, or the minimum amount that must be paid under applicable law, whichever is greater. The Application is provided free of charge, so this means the Service Provider's liability is limited to the minimum amount permitted by applicable law.

    The Service Provider accepts no liability for any loss, direct or indirect, that you experience as a result of relying entirely on third-party information provided through this Application, or for inaccuracies in content provided by third parties.

    Indemnification
    To the fullest extent permitted by law, you agree to indemnify and hold harmless the Service Provider, its affiliates, officers, directors, employees and agents from and against any claims, liabilities, damages, losses and expenses, including reasonable legal fees, arising out of or directly related to your breach of these Terms or your intentional misuse of the Application.

    This indemnification does not apply to claims arising from the Service Provider's own negligence, breach of these Terms, or violation of applicable law. In jurisdictions where consumer indemnification is restricted by law, this clause shall be limited to the maximum extent permitted.

    The Application incorporates music made with Artificial Intelligence. By using the Application, you understand that the soundtrack was generated with Suno and is licensed to the Service Provider for use in this Application. The Application runs no AI model of its own and carries no AI feature that processes your data.

    The Service Provider may wish to update the Application at some point. The Application is currently available as per the requirements for the operating system (and for any additional systems they decide to extend the availability of the Application to) may change, and you will need to download the updates if you want to continue using the Application. The Service Provider does not guarantee that it will always update the Application so that it is relevant to you and/or compatible with the particular operating system version installed on your device. You should accept updates when offered; if you choose not to, the Service Provider may cease to support earlier versions and the Application may not function properly. The Service Provider may also wish to cease providing the Application and may terminate its use at any time without providing termination notice to you. Unless they inform you otherwise, upon any termination, (a) the rights and licenses granted to you in these terms will end; (b) you must cease using the Application, and (if necessary) delete it from your device.

    Severability
    If any provision of these Terms and Conditions is held to be invalid, illegal, or unenforceable by a court of competent jurisdiction, such provision shall be modified to the minimum extent necessary to make it valid and enforceable, and the remaining provisions of these Terms shall remain in full force and effect.

    Entire Agreement
    These Terms and Conditions, together with the Privacy Policy, constitute the entire agreement between you and the Service Provider concerning your use of the Application, superseding any prior agreements or understandings.

    Changes to These Terms and Conditions
    The Service Provider may periodically update their Terms and Conditions. Therefore, you are advised to review this page regularly for any changes. The Service Provider will notify you of any changes by posting the new Terms and Conditions on this page.

    Previous versions of these Terms and Conditions will be maintained and made available upon request by contacting the Service Provider at inquiry@ballaster.app.

    These terms and conditions are effective as of 2026-12-04.

    Contact Us
    If you have any questions or suggestions about the Terms and Conditions, please do not hesitate to contact the Service Provider at inquiry@ballaster.app.
    """

    private static let privacyPolicy = """
    Privacy Policy

    This privacy policy applies to the Ballaster app for mobile devices, together with any related services operated by Allen Tackie (collectively, the "Application"). Allen Tackie is hereby referred to as the "Service Provider".

    This policy is published at https://ceshcom.com/ballaster/privacy. That address is temporary, while the game's permanent site is being set up, and it may change: the policy itself and the link in the App Store move together when it does.

    Information Collection and Use
    The Application sends a random installation identifier, a coarse region code (never your precise location), which music track is playing and the app version to the Service Provider's music recommendation service, so that the next run can follow the music you play. No name, no account, no email address, no score and nothing about your device model is sent. The settings you change, your best score and the looks you have unlocked are kept on your device.

    Cookies and tracking technologies
    The Application itself sets no cookies. Its ads service, AdMob, may use its own identifiers to show you an ad; where the law requires it, the Service Provider asks your permission first, and the App Tracking Transparency prompt is where you answer it. Turning ads off, where the law gives you that choice, stops that use.

    Your Rights
    You may request access to, correction of, or deletion of your personal data held by the Service Provider. To exercise these rights, or to withdraw consent where processing is based on consent, contact the Service Provider at inquiry@ballaster.app.

    Your California privacy rights (CCPA/CPRA)
    If you are a California resident, you have the right to know what personal information is collected, the right to delete personal information, the right to opt out of the sale or sharing of personal information, and the right to non-discrimination for exercising these rights. The Service Provider does not sell personal information. To exercise your CCPA/CPRA rights, contact the Service Provider at inquiry@ballaster.app.

    Artificial Intelligence
    The Application's soundtrack was made with Suno, an AI music service, under a paid plan whose terms allow its commercial use. The Application itself runs no AI model and sends no data about you to an AI service.

    Third Party Access
    Only the installation identifier, the coarse region code, the track that played and the app version are sent, and only to the music recommendation service. The ads service may use the device's advertising identifier only where you allowed tracking. Nothing is shared with a data broker, and no information is sold.

    International Data Transfers
    The Service Provider or its third-party service providers may transfer personal data to countries outside your country of residence, including outside the European Economic Area (EEA). Where applicable law requires safeguards for international transfers, the Service Provider will use appropriate mechanisms.

    Standard Contractual Clauses (SCCs) approved by the European Commission
    Adequacy decisions or other legally recognized transfer mechanisms
    Your consent, where required and legally permitted

    Data protection laws in other countries may differ from those in your jurisdiction. Where required by law, the Service Provider will apply appropriate safeguards and obtain any consent required for the transfer.

    Please note that the Application utilizes third-party services that have their own Privacy Policy about handling data. Below are the links to the Privacy Policy of the third-party service providers used by the Application:

    AdMob (Google) — https://policies.google.com/privacy
    Suno — https://suno.com/terms
    Apple Game Center — https://www.apple.com/legal/privacy/
    Supabase — https://supabase.com/privacy

    The Service Provider may disclose User Provided and Automatically Collected Information:

    as required by law, such as to comply with a subpoena, or similar legal process;
    when they believe in good faith that disclosure is necessary to protect their rights, protect your safety or the safety of others, investigate fraud, or respond to a government request.

    Opt-Out Rights
    You can stop the Application from sending anything by turning Personalized music off in Settings, which stops the recommendation requests, or by uninstalling the Application, which stops it collecting data from your device. Neither deletes information the Service Provider or its service providers already hold; ask for that, or to withdraw consent, or to exercise any of your rights, at inquiry@ballaster.app. Reset music data in Settings forgets what this device has learned.

    Data Retention Policy
    The Service Provider retains personal data based on its necessity for the stated purposes:

    The settings, the best score and the unlocked looks: kept on your device until you change them, reset them or delete the Application
    The installation identifier and the recommendation counters: kept until you reset the music data in Settings, and the short-lived server event rows are deleted after 30 days
    Aggregated and Anonymized Data: retained indefinitely as it no longer identifies you
    Data required for legal compliance: retained as long as required by applicable law

    You may request deletion of your personal data, subject to any legal obligation to retain it. If you want the Service Provider to delete personal data sent through the Application, please contact them at inquiry@ballaster.app.

    Children
    The Application is rated 13+: some of its soundtrack is written for listeners of 13 and over, and it is not intended for children under 13 years of age, or such higher age as required by applicable law. The Service Provider does not knowingly solicit data from children or market the Application to them.

    Where parental or guardian consent is required under applicable law, the Application is not intended for use without that consent. The Service Provider does not knowingly collect personally identifiable information from children under 13 years of age in violation of applicable law. In the event the Service Provider discovers that a child has provided personal information, the Service Provider will immediately delete this from their servers. If you are a parent or guardian and you are aware that your child has provided the Service Provider with personal information, please contact the Service Provider (inquiry@ballaster.app) so that they will be able to take the necessary actions.

    Security
    The Service Provider is concerned about safeguarding the confidentiality of your information. The Service Provider provides physical, electronic, and procedural safeguards to protect information the Service Provider processes and maintains.

    Data Breach Notification
    If a data breach occurs that affects your personal data, the Service Provider will notify you in accordance with applicable legal requirements, including, where required, providing information about the nature of the breach and the steps being taken to address it.

    Changes
    The Service Provider may update this Privacy Policy from time to time. The Service Provider will notify you of material changes by posting the updated Privacy Policy with an effective date. Where required by law, the Service Provider will seek your consent to material changes before they take effect.

    Previous versions of this Privacy Policy will be maintained and made available upon request by contacting the Service Provider at inquiry@ballaster.app.

    This privacy policy is effective as of 2026-12-04.

    Your Consent
    Where processing is based on consent, you provide that consent by affirmatively opting in to the relevant feature or action. You may withdraw consent at any time without affecting processing carried out before withdrawal. Processing based on other lawful bases is carried out as described above.

    Contact Us
    If you have any questions regarding privacy while using the Application, or have questions about the practices, please contact the Service Provider via email at inquiry@ballaster.app.
    """
}
