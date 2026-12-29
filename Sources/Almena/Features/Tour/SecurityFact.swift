import Foundation
import Security

/// What the welcome says about safety is checked in this Mac at that moment. If something cannot be proven, it says so.
struct SecurityFact: Identifiable, Equatable {
    enum State { case proven, broken, promise }
    let id: String
    let title: String
    let detail: String
    let state: State

    static func gather(app: URL = Bundle.main.bundleURL) async -> [SecurityFact] {
        let signature = await Task.detached(priority: .userInitiated) { Signature(of: app) }.value
        return list(signature)
    }

    static func list(_ signature: Signature) -> [SecurityFact] {
        [
            SecurityFact(id: "signature", title: signature.intact ? L("This app is intact") : L("The signature could not be verified"),
                         detail: signature.intact ? L("Its files match its signature. Checked right now.") : L("Download it again from the official page."),
                         state: signature.intact ? .proven : .broken),
            SecurityFact(id: "runtime", title: signature.hardened ? L("macOS protects it while it runs") : L("Without the extra protection of macOS"),
                         detail: signature.hardened ? L("The hardened runtime helps block code injection. Checked right now.") : L("This copy was built for development."),
                         state: signature.hardened ? .proven : .broken),
            SecurityFact(id: "private", title: L("No account and no analytics"), detail: L("Almena only connects once a day, to look for a new version. Agents connect as they always do."), state: .promise),
            SecurityFact(id: "config", title: L("Your setup is not touched"), detail: L("Almena never edits the configuration of your agents."), state: .promise)
        ]
    }

    struct Signature: Equatable, Sendable {
        var intact = false
        var hardened = false

        init(intact: Bool, hardened: Bool) { self.intact = intact; self.hardened = hardened }

        /// Reads every file of the app, so it does not belong in the main thread.
        init(of app: URL) {
            var code: SecStaticCode?
            guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return }
            intact = SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate), nil) == errSecSuccess
            var information: CFDictionary?
            guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
                  let flags = (information as? [String: Any])?[kSecCodeInfoFlags as String] as? UInt32 else { return }
            hardened = SecCodeSignatureFlags(rawValue: flags).contains(.runtime)
        }
    }
}
