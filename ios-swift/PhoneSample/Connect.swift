// What the sample does to connect an account, apart from its screen: the
// one-time value, the two calls to its server, and reading the sheet's
// return. ContentView.swift opens the sheet with them.

import CryptoKit
import Foundation
import Security

/// The app's one-time value: 32 random bytes, kept in memory for one request.
/// Its server is given only the fingerprint; the value itself goes with the
/// receipt, so only this copy of the app can finish the request it started.
struct AppValue {
    /// base64url, 43 characters.
    let value: String

    static func make() -> AppValue {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        precondition(status == errSecSuccess, "No secure random bytes")
        return AppValue(value: base64url(Data(bytes)))
    }

    /// base64url of the SHA-384 of its bytes: what the portal is made with.
    var fingerprint: String { AppValue.fingerprint(of: value) }

    static func fingerprint(of value: String) -> String {
        base64url(Data(SHA384.hash(data: fromBase64url(value) ?? Data())))
    }
}

func base64url(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

func fromBase64url(_ text: String) -> Data? {
    var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
    return Data(base64Encoded: base64)
}

/// What the sheet returned.
enum SheetReturn: Equatable {
    /// The person pressed Share: the portal and the one-time receipt.
    case shared(portal: String, receipt: String)
    /// Cancel, or a return with no receipt: nothing was shared.
    case nothingShared

    /// Reads `portal` and `receipt` from the sheet's own result, and nothing
    /// else: no other way into the app carries a return. A return for
    /// another portal than the one this app opened is nothing shared too.
    static func read(_ returned: URL?, openedPortal: String) -> SheetReturn {
        guard let returned,
              let items = URLComponents(url: returned, resolvingAgainstBaseURL: false)?.queryItems
        else { return .nothingShared }
        let portal = items.first { $0.name == "portal" }?.value
        let receipt = items.first { $0.name == "receipt" }?.value
        guard portal == openedPortal, let receipt, !receipt.isEmpty else { return .nothingShared }
        return .shared(portal: openedPortal, receipt: receipt)
    }
}

/// The portal the server made: its id, and the window's address to open.
struct StartedPortal: Decodable, Equatable {
    let portal: String
    let url: URL
}

/// What the server's confirm answered.
struct Connected: Decodable, Equatable {
    let service: String
    let access: String
    let expiresAt: Date?

    enum CodingKeys: String, CodingKey {
        case service, access
        case expiresAt = "expires_at"
    }
}

/// The samples' server (../server): it makes the portal and confirms the
/// share with the app's API key, which never reaches the phone.
struct SampleServer {
    let base: URL

    /// https://<host>, from the app's Info.plist.
    static func fromBundle(_ bundle: Bundle = .main) -> SampleServer {
        let host = bundle.object(forInfoDictionaryKey: "SampleServerHost") as? String ?? "localhost"
        return SampleServer(base: URL(string: "https://\(host)")!)
    }

    /// The return link the app's settings list, and the sheet ends at.
    var returnHost: String { base.host ?? "" }
    let returnPath = "/multifactor/return"

    /// POST /portal, with the value's fingerprint in the body.
    func portalRequest(fingerprint: String) -> URLRequest {
        post("portal", ["app_value_fingerprint": fingerprint])
    }

    /// POST /confirm, with the receipt and the value itself in the body,
    /// never in an address.
    func confirmRequest(portal: String, receipt: String, appValue: String) -> URLRequest {
        post("confirm", ["portal": portal, "receipt": receipt, "app_value": appValue])
    }

    func startPortal(fingerprint: String) async throws -> StartedPortal {
        try await send(portalRequest(fingerprint: fingerprint))
    }

    func confirm(portal: String, receipt: String, appValue: String) async throws -> Connected {
        try await send(confirmRequest(portal: portal, receipt: receipt, appValue: appValue))
    }

    private func post(_ path: String, _ body: [String: String]) -> URLRequest {
        var request = URLRequest(url: base.appending(path: path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return request
    }

    private func send<Answer: Decodable>(_ request: URLRequest) async throws -> Answer {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try SampleServer.decoder.decode(Answer.self, from: data)
    }

    /// Reads the API's times, with or without fractions of a second.
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { from in
            let text = try from.singleValueContainer().decode(String.self)
            let plain = ISO8601DateFormatter()
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            guard let date = fractional.date(from: text) ?? plain.date(from: text) else {
                throw DecodingError.dataCorrupted(.init(codingPath: from.codingPath, debugDescription: "Not a time: \(text)"))
            }
            return date
        }
        return decoder
    }()
}

/// The result's second line, in the sample developer's own words:
/// "Full access, until tomorrow at 2:30 PM".
func accessLine(access: String, expiresAt: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
    let level = switch access {
    case "read_only": "Read-only access"
    case "read_write": "Read and write access"
    case "full": "Full access"
    default: "Custom access"
    }
    guard let expiresAt else { return level }
    let clock = DateFormatter()
    clock.locale = Locale(identifier: "en_US")
    clock.calendar = calendar
    clock.timeZone = calendar.timeZone
    clock.dateFormat = "h:mm a"
    let at = clock.string(from: expiresAt)
    if calendar.isDate(expiresAt, inSameDayAs: now) { return "\(level), until today at \(at)" }
    if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
       calendar.isDate(expiresAt, inSameDayAs: tomorrow) {
        return "\(level), until tomorrow at \(at)"
    }
    let day = DateFormatter()
    day.locale = Locale(identifier: "en_US")
    day.calendar = calendar
    day.timeZone = calendar.timeZone
    day.dateFormat = "EEE, MMM d"
    return "\(level), until \(day.string(from: expiresAt)) at \(at)"
}
