// The sample's own rules, on its real code: the value's fingerprint (the shared
// test vector), the return taken from the sheet's result only, a return with
// no receipt read as nothing shared, and the receipt and the value sent in a
// body. Also renders the screen, before and after a share, as evidence.

import SwiftUI
import XCTest
@testable import PhoneSample

final class ConnectTests: XCTestCase {
    private let server = SampleServer(base: URL(string: "https://samples.example")!)

    func testTheFingerprintIsTheSha384OfTheValuesBytes() {
        // packages/shared/lib/crypto/platform/cases.json, "confirm".
        XCTAssertEqual(
            AppValue.fingerprint(of: "zJ3BoGZXmoylWp4PctlhNb68V9d3N9EjdNd4VUrD5Vs"),
            "mBcMI2HkbEKNKgwqnpmyvodRleOs29FNGamPwExXBcqAX8iAMh3r5JaA6Ef-94yc"
        )
    }

    func testEachValueIs32FreshBytes() {
        let one = AppValue.make(), two = AppValue.make()
        XCTAssertEqual(fromBase64url(one.value)?.count, 32)
        XCTAssertNotEqual(one.value, two.value)
        XCTAssertEqual(one.fingerprint.count, 64)
    }

    func testTheReturnGivesThePortalAndTheReceipt() {
        let returned = URL(string: "https://samples.example/multifactor/return?portal=prt_K8wR2nX5vL1c&receipt=NjTT6VZ32NM0XEV2OtIKBJOecDyZkUp4Z3xwfzMqLRw")
        XCTAssertEqual(
            SheetReturn.read(returned, openedPortal: "prt_K8wR2nX5vL1c"),
            .shared(portal: "prt_K8wR2nX5vL1c", receipt: "NjTT6VZ32NM0XEV2OtIKBJOecDyZkUp4Z3xwfzMqLRw")
        )
    }

    func testAReturnWithNoReceiptIsNothingShared() {
        let returned = URL(string: "https://samples.example/multifactor/return?portal=prt_K8wR2nX5vL1c")
        XCTAssertEqual(SheetReturn.read(returned, openedPortal: "prt_K8wR2nX5vL1c"), .nothingShared)
        let empty = URL(string: "https://samples.example/multifactor/return?portal=prt_K8wR2nX5vL1c&receipt=")
        XCTAssertEqual(SheetReturn.read(empty, openedPortal: "prt_K8wR2nX5vL1c"), .nothingShared)
    }

    func testCancelIsNothingShared() {
        XCTAssertEqual(SheetReturn.read(nil, openedPortal: "prt_K8wR2nX5vL1c"), .nothingShared)
    }

    func testAReturnForAnotherPortalIsNothingShared() {
        let returned = URL(string: "https://samples.example/multifactor/return?portal=prt_other0000000&receipt=NjTT6VZ32NM0XEV2OtIKBJOecDyZkUp4Z3xwfzMqLRw")
        XCTAssertEqual(SheetReturn.read(returned, openedPortal: "prt_K8wR2nX5vL1c"), .nothingShared)
    }

    func testTheReceiptAndTheValueGoInABody() throws {
        let request = server.confirmRequest(
            portal: "prt_K8wR2nX5vL1c",
            receipt: "NjTT6VZ32NM0XEV2OtIKBJOecDyZkUp4Z3xwfzMqLRw",
            appValue: "zJ3BoGZXmoylWp4PctlhNb68V9d3N9EjdNd4VUrD5Vs"
        )
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://samples.example/confirm")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: String])
        XCTAssertEqual(body, [
            "portal": "prt_K8wR2nX5vL1c",
            "receipt": "NjTT6VZ32NM0XEV2OtIKBJOecDyZkUp4Z3xwfzMqLRw",
            "app_value": "zJ3BoGZXmoylWp4PctlhNb68V9d3N9EjdNd4VUrD5Vs",
        ])
    }

    func testThePortalIsMadeWithTheFingerprintOnly() throws {
        let request = server.portalRequest(fingerprint: "mBcMI2HkbEKNKgwqnpmyvodRleOs29FNGamPwExXBcqAX8iAMh3r5JaA6Ef-94yc")
        XCTAssertEqual(request.url?.absoluteString, "https://samples.example/portal")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: String])
        XCTAssertEqual(body, ["app_value_fingerprint": "mBcMI2HkbEKNKgwqnpmyvodRleOs29FNGamPwExXBcqAX8iAMh3r5JaA6Ef-94yc"])
    }

    func testTheConfirmAnswerIsRead() throws {
        let answer = #"{"account":"acc_1","service":"Amazon","access":"full","expires_at":"2026-12-12T22:30:00.000Z"}"#
        let connected = try SampleServer.decoder.decode(Connected.self, from: Data(answer.utf8))
        XCTAssertEqual(connected.service, "Amazon")
        XCTAssertEqual(connected.expiresAt, ISO8601DateFormatter().date(from: "2026-12-12T22:30:00Z"))
    }

    func testTheAccessLineSaysTheLevelAndTheEnd() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let now = ISO8601DateFormatter().date(from: "2026-12-11T18:00:00Z")! // Fri 10:00 AM
        let tomorrow = ISO8601DateFormatter().date(from: "2026-12-12T22:30:00Z")! // Sat 2:30 PM
        XCTAssertEqual(
            accessLine(access: "full", expiresAt: tomorrow, now: now, calendar: calendar),
            "Full access, until tomorrow at 2:30 PM"
        )
        XCTAssertEqual(
            accessLine(access: "read_only", expiresAt: now.addingTimeInterval(3600), now: now, calendar: calendar),
            "Read-only access, until today at 11:00 AM"
        )
        XCTAssertEqual(
            accessLine(access: "full", expiresAt: tomorrow.addingTimeInterval(86_400 * 3), now: now, calendar: calendar),
            "Full access, until Tue, Dec 15 at 2:30 PM"
        )
        XCTAssertEqual(accessLine(access: "read_write", expiresAt: nil), "Read and write access")
    }

    /// The screen as a phone shows it, 390 by 844 points, light and dark:
    /// kept as the run's evidence (the pull request's screenshots).
    @MainActor
    func testTheScreenBeforeAndAfterAShare() throws {
        let connected = Connected(service: "Amazon", access: "full", expiresAt: Date().addingTimeInterval(86_400))
        for (name, state) in [("ready", ScreenState.ready), ("connected", .connected(connected)), ("nothing-shared", .nothingShared)] {
            for scheme in [ColorScheme.light, .dark] {
                let view = ContentView(state: state, server: server)
                    .frame(width: 390, height: 844)
                    .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                let image = try XCTUnwrap(renderer.uiImage)
                let shot = XCTAttachment(image: image)
                shot.name = "after--\(name)--phone--\(scheme == .dark ? "dark" : "light")"
                shot.lifetime = .keepAlways
                add(shot)
            }
        }
    }
}
