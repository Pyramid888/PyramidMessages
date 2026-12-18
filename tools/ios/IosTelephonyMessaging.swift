import Flutter
import UIKit
import MessageUI
import Contacts
import UserNotifications
import UniformTypeIdentifiers
#if canImport(TelephonyMessagingKit)
import TelephonyMessagingKit
#endif

final class IosTelephonyMessaging: NSObject, MFMessageComposeViewControllerDelegate {
    static let shared = IosTelephonyMessaging()

    private var channel: FlutterMethodChannel?
    private var started = false
    private let lock = NSLock()
    private var composeResult: FlutterResult?

    // MARK: - Branchement Flutter

    func register(messenger: FlutterBinaryMessenger) {
        let ch = FlutterMethodChannel(name: "fr.lastapps.bulle/ios", binaryMessenger: messenger)
        channel = ch
        ch.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        startListening()
    }

    private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        switch call.method {
        case "isCarrierDefault":
            startListening()               // l'utilisateur a pu choisir l'appli par défaut depuis le dernier lancement
            result(isConfigured())
        case "drainInbox":
            result(drain())
        case "openDefaultAppsSettings":
            DispatchQueue.main.async {
                if #available(iOS 18.3, *) {
                    if let url = URL(string: UIApplication.openDefaultApplicationsSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } else if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
                result(nil)
            }
        case "allContacts":
            let store = CNContactStore()
            store.requestAccess(for: .contacts) { ok, _ in
                guard ok else { DispatchQueue.main.async { result([]) }; return }
                var out: [[String: Any]] = []
                let keys: [CNKeyDescriptor] = [CNContactGivenNameKey as CNKeyDescriptor, CNContactFamilyNameKey as CNKeyDescriptor,
                                               CNContactPhoneNumbersKey as CNKeyDescriptor]
                do {
                    try store.enumerateContacts(
                        with: CNContactFetchRequest(keysToFetch: keys),
                        usingBlock: { c, _ in
                            let name = "\(c.givenName) \(c.familyName)".trimmingCharacters(in: .whitespacesAndNewlines)
                            let nums = c.phoneNumbers.map { $0.value.stringValue }
                            if !name.isEmpty && !nums.isEmpty { out.append(["name": name, "numbers": nums]) }
                        }
                    )
                } catch {
                    out = []
                }
                DispatchQueue.main.async { result(out) }
            }
        case "compose":
            // Repli sans droit Apple : feuille Messages du système (l'utilisateur touche Envoyer).
            guard let a = call.arguments as? [String: Any], let address = a["address"] as? String else { result("failed"); return }
            composeResult = result
            DispatchQueue.main.async {
                guard MFMessageComposeViewController.canSendText() else { result("unavailable"); self.composeResult = nil; return }
                let vc = MFMessageComposeViewController()
                vc.messageComposeDelegate = self
                vc.recipients = [address]
                vc.body = (a["body"] as? String) ?? ""
                if let path = a["path"] as? String, let mime = a["mime"] as? String,
                   MFMessageComposeViewController.canSendAttachments(),
                   let data = FileManager.default.contents(atPath: path) {
                    let uti: String
                    if #available(iOS 14.0, *) {
                        uti = UTType(mimeType: mime)?.identifier ?? "public.data"
                    } else {
                        uti = "public.data"
                    }
                    vc.addAttachmentData(data, typeIdentifier: uti, filename: (path as NSString).lastPathComponent)
                }
                var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
                while let p = top?.presentedViewController { top = p }
                top?.present(vc, animated: true)
            }
        case "send":
            guard let a = call.arguments as? [String: Any],
                  let address = a["address"] as? String, let body = a["body"] as? String,
                  let id = a["id"] as? String else { result(false); return }
            let preferRcs = (a["preferRcs"] as? Bool) ?? false
            Task {
                let sent = await self.sendText(address: address, body: body, id: id, preferRcs: preferRcs)
                DispatchQueue.main.async { result(sent) }
            }
        case "sendMedia":
            guard let a = call.arguments as? [String: Any],
                  let address = a["address"] as? String, let path = a["path"] as? String,
                  let mime = a["mime"] as? String, let id = a["id"] as? String else { result(false); return }
            let body = (a["body"] as? String) ?? ""
            Task {
                let sent = await self.sendMMS(address: address, body: body, path: path, mime: mime, id: id)
                DispatchQueue.main.async { result(sent) }
            }
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith r: MessageComposeResult) {
        controller.dismiss(animated: true)
        let out: String
        switch r {
        case .sent: out = "sent"
        case .cancelled: out = "cancelled"
        default: out = "failed"
        }
        composeResult?(out)
        composeResult = nil
    }

    func handleMessagingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "im" else { return }
        let raw = String(url.absoluteString.dropFirst(3))
        let address = (raw.components(separatedBy: CharacterSet(charactersIn: "?#")).first ?? "")
            .removingPercentEncoding?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !address.isEmpty else { return }
        DispatchQueue.main.async {
            self.channel?.invokeMethod("openMessagingURL", arguments: address)
        }
    }

    private func isConfigured() -> Bool {
        #if canImport(TelephonyMessagingKit)
        if #available(iOS 26.0, *) { return TelephonyMessagingSession.shared.isConfiguredForCarrierMessaging }
        #endif
        return false
    }

    // TelephonyMessagingKit uses UInt32 message identifiers. The Flutter side
    // sends "bulle-<local id>", so retain that numeric suffix.
    private func rawMessageID(_ identifier: String) -> UInt32 {
        let trailingDigits = identifier.reversed().prefix(while: { $0.isNumber }).reversed()
        if let value = UInt32(String(trailingDigits)), value != 0 { return value }

        var hash: UInt32 = 2_166_136_261
        for byte in identifier.utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return hash == 0 ? 1 : hash
    }

    // MARK: - Envoi

    private func sendText(address: String, body: String, id: String, preferRcs: Bool) async -> Bool {
        #if canImport(TelephonyMessagingKit)
        if #available(iOS 26.0, *) {
            let session = TelephonyMessagingSession.shared
            guard session.isConfiguredForCarrierMessaging, let sid = firstServiceID() else { return false }

            // RCS texte si demandé ; si le destinataire ne l'accepte pas, on retombe sur le SMS.
            if preferRcs, session.rcsService.isViable(for: sid), let handle = RCSHandle.phoneNumber(address) {
                do {
                    try await session.rcsService.sendMessage(RCSMessage.Text(body: body), to: handle, using: sid,
                                                             messageID: RCSMessageID(rawValue: id))
                    return true
                } catch { /* repli SMS */ }
            }

            guard session.smsService.isViable(for: sid) else { return false }
            let message = SMSMessage(cellularServiceID: sid, handle: SMSHandle(phoneNumber: address),
                                     messageID: SMSMessageID(rawValue: rawMessageID(id)), content: SMSContent(body: body))
            do { try await session.smsService.sendMessage(message); return true } catch { return false }
        }
        #endif
        return false
    }

    private func sendMMS(address: String, body: String, path: String, mime: String, id: String) async -> Bool {
        #if canImport(TelephonyMessagingKit)
        if #available(iOS 26.0, *) {
            let session = TelephonyMessagingSession.shared
            guard session.isConfiguredForCarrierMessaging, let sid = firstServiceID(),
                  let data = FileManager.default.contents(atPath: path),
                  session.mmsService.isViable(for: sid) else { return false }

            var parts: [MMSPartContent] = []
            if !body.isEmpty {
                parts.append(MMSPartContent(data: Data(body.utf8), contentType: UTType.plainText,
                                            contentID: UUID().uuidString, disposition: .inline, fileName: ""))
            }
            parts.append(MMSPartContent(data: data, contentType: UTType(mimeType: mime) ?? UTType.data,
                                        contentID: UUID().uuidString, disposition: .attachment,
                                        fileName: (path as NSString).lastPathComponent))
            let content = MMSContent(parts: parts, recipients: [MMSHandle(phoneNumber: address)], subject: "")
            let message = MMSMessage(cellularServiceID: sid, messageID: MMSMessageID(rawValue: rawMessageID(id)), content: content)
            do { try await session.mmsService.sendMessage(message); return true } catch { return false }
        }
        #endif
        return false
    }

    #if canImport(TelephonyMessagingKit)
    @available(iOS 26.0, *)
    private func firstServiceID() -> CellularServiceID? {
        guard let list = try? TelephonyMessagingSession.shared.cellularServices, let first = list.first else { return nil }
        return first.id
    }
    #endif

    // MARK: - Réception (SMS, MMS, RCS texte)

    private func startListening() {
        #if canImport(TelephonyMessagingKit)
        guard !started else { return }
        if #available(iOS 26.0, *) {
            let session = TelephonyMessagingSession.shared
            guard session.isConfiguredForCarrierMessaging else { return }
            started = true

            Task {
                guard let stream = try? session.smsService.incomingMessageNotifications else { return }
                for await n in stream {
                    let m = n.message
                    self.store(address: m.handle.phoneNumber, body: m.content.body, kind: "sms")
                }
            }
            if #available(iOS 26.1, *) {
                Task {
                    guard let stream = try? session.rcsService.incomingMessageNotifications else { return }
                    for await n in stream {
                        if case .text(let t) = n.message.content {
                            self.store(address: self.number(n.message.handle), body: t.body, kind: "rcs")
                        }
                        // File transfers and group events are handled separately.
                    }
                }
            }
            Task {
                guard let stream = try? session.mmsService.incomingMessageNotifications else { return }
                for await n in stream {
                    let c = n.message.content
                    var text = ""
                    var mediaPath: String?
                    var mime: String?
                    for p in c.parts {
                        let type = p.contentType?.preferredMIMEType ?? ""
                        if type.hasPrefix("text/") {
                            text += String(decoding: p.data, as: UTF8.self)
                        } else if mediaPath == nil, type.hasPrefix("image/") || type.hasPrefix("audio/") {
                            let ext = p.contentType?.preferredFilenameExtension ?? "bin"
                            let f = self.mediaDir.appendingPathComponent("\(UUID().uuidString).\(ext)")
                            if (try? p.data.write(to: f)) != nil { mediaPath = f.path; mime = type }
                        }
                    }
                    self.store(address: c.from?.phoneNumber ?? "", body: text, kind: "mms", path: mediaPath, mime: mime)
                }
            }
        }
        #endif
    }

    // MARK: - Utilitaires

    /// Les types d'adresse (SMSHandle, RCSHandle, MMSHandle) n'ont pas d'accesseur de numéro vérifié dans la doc :
    /// on extrait le numéro de leur description, ce qui compile quelle que soit leur forme exacte.
    private func number(_ any: Any?) -> String {
        guard let any = any else { return "" }
        let d = "\(any)"
        if let r = d.range(of: "\\+?[0-9][0-9 ()-]{5,}", options: .regularExpression) {
            return String(d[r]).replacingOccurrences(of: " ", with: "")
        }
        return d
    }

    /// Lit une propriété String par son nom (SMSContent.body : lecture non détaillée dans la doc, init(body:) l'est).
    private func field(_ any: Any, _ label: String) -> String {
        for c in Mirror(reflecting: any).children where c.label == label {
            if let s = c.value as? String { return s }
        }
        return "\(any)"
    }

    private var docs: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    private var inboxURL: URL { docs.appendingPathComponent("carrier_inbox.json") }
    private var mediaDir: URL {
        let u = docs.appendingPathComponent("bulle_media")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private func store(address: String, body: String, kind: String, path: String? = nil, mime: String? = nil) {
        lock.lock(); defer { lock.unlock() }
        var list = (try? JSONSerialization.jsonObject(with: Data(contentsOf: inboxURL)) as? [[String: Any]]) ?? []
        var e: [String: Any] = ["address": address, "body": body, "kind": kind,
                                "ts": Int(Date().timeIntervalSince1970 * 1000)]
        if let path = path { e["path"] = path }
        if let mime = mime { e["mime"] = mime }
        list.append(e)
        if let d = try? JSONSerialization.data(withJSONObject: list) { try? d.write(to: inboxURL, options: .atomic) }

        let c = UNMutableNotificationContent()
        c.title = address
        c.body = body.isEmpty ? (mime?.hasPrefix("audio/") == true ? "Message vocal" : "Photo") : body
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
        DispatchQueue.main.async { self.channel?.invokeMethod("inboxChanged", arguments: nil) }
    }

    private func drain() -> [[String: Any]] {
        lock.lock(); defer { lock.unlock() }
        let list = (try? JSONSerialization.jsonObject(with: Data(contentsOf: inboxURL)) as? [[String: Any]]) ?? []
        try? FileManager.default.removeItem(at: inboxURL)
        return list
    }
}
