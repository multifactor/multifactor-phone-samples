// The sample's own rules, on its real code: the value's fingerprint (the shared
// test vector), the return taken from the sheet's result, a return with no
// receipt read as nothing shared, the receipt and the value sent in a body,
// and an App Link taken only while its own request is open.

package com.multifactor.samples.phone

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant
import java.time.ZoneId
import java.util.Base64

class ConnectTest {
    private val portal = "prt_K8wR2nX5vL1c"
    private val receipt = "NjTT6VZ32NM0XEV2OtIKBJOecDyZkUp4Z3xwfzMqLRw"
    private val returned = "https://samples.example/multifactor/return?portal=$portal&receipt=$receipt"
    private val server = SampleServer("https://samples.example")

    @Test fun theFingerprintIsTheSha384OfTheValuesBytes() {
        // packages/shared/lib/crypto/platform/cases.json, "confirm".
        assertEquals(
            "mBcMI2HkbEKNKgwqnpmyvodRleOs29FNGamPwExXBcqAX8iAMh3r5JaA6Ef-94yc",
            AppValue.fingerprint("zJ3BoGZXmoylWp4PctlhNb68V9d3N9EjdNd4VUrD5Vs"),
        )
    }

    @Test fun eachValueIs32FreshBytes() {
        val one = AppValue.make()
        val two = AppValue.make()
        assertEquals(32, Base64.getUrlDecoder().decode(one.value).size)
        assertNotEquals(one.value, two.value)
        assertEquals(64, one.fingerprint.length)
    }

    @Test fun theReturnGivesThePortalAndTheReceipt() {
        assertEquals(SheetReturn.Shared(portal, receipt), SheetReturn.read(returned, portal))
    }

    @Test fun aReturnWithNoReceiptIsNothingShared() {
        assertEquals(SheetReturn.NothingShared, SheetReturn.read("https://samples.example/multifactor/return?portal=$portal", portal))
        assertEquals(SheetReturn.NothingShared, SheetReturn.read("https://samples.example/multifactor/return?portal=$portal&receipt=", portal))
    }

    @Test fun cancelIsNothingShared() {
        assertEquals(SheetReturn.NothingShared, SheetReturn.read(null, portal))
    }

    @Test fun aReturnForAnotherPortalIsNothingShared() {
        assertEquals(SheetReturn.NothingShared, SheetReturn.read(returned, "prt_other0000000"))
    }

    @Test fun theReceiptAndTheValueGoInABody() {
        val call = server.confirmCall(portal, receipt, "zJ3BoGZXmoylWp4PctlhNb68V9d3N9EjdNd4VUrD5Vs")
        assertEquals("https://samples.example/confirm", call.url)
        assertEquals("POST", call.method)
        val body = JSONObject(call.body)
        assertEquals(setOf("portal", "receipt", "app_value"), body.keys().asSequence().toSet())
        assertEquals(portal, body.getString("portal"))
        assertEquals(receipt, body.getString("receipt"))
        assertEquals("zJ3BoGZXmoylWp4PctlhNb68V9d3N9EjdNd4VUrD5Vs", body.getString("app_value"))
    }

    @Test fun thePortalIsMadeWithTheFingerprintOnly() {
        val call = server.portalCall("mBcMI2HkbEKNKgwqnpmyvodRleOs29FNGamPwExXBcqAX8iAMh3r5JaA6Ef-94yc")
        assertEquals("https://samples.example/portal", call.url)
        val body = JSONObject(call.body)
        assertEquals(setOf("app_value_fingerprint"), body.keys().asSequence().toSet())
    }

    @Test fun theReturnLinkIsTheServersHostAndPath() {
        assertEquals("samples.example", server.returnHost)
        assertEquals("/multifactor/return", server.returnPath)
    }

    @Test fun anAppLinkIsTakenForItsOwnRequestOnce() {
        val pending = PendingRequest(portal, openedAt = 1_000)
        assertEquals(SheetReturn.Shared(portal, receipt), pending.acceptAppLink(returned, now = 60_000))
        assertNull(pending.acceptAppLink(returned, now = 61_000))
    }

    @Test fun anAppLinkForAnotherPortalIsDropped() {
        val pending = PendingRequest("prt_other0000000", openedAt = 1_000)
        assertNull(pending.acceptAppLink(returned, now = 60_000))
    }

    @Test fun anAppLinkAfterTenMinutesIsDropped() {
        val pending = PendingRequest(portal, openedAt = 1_000)
        assertNull(pending.acceptAppLink(returned, now = 1_000 + PendingRequest.TEN_MINUTES + 1))
    }

    @Test fun anAppLinkWithNoReceiptLeavesTheRequestOpen() {
        val pending = PendingRequest(portal, openedAt = 1_000)
        assertNull(pending.acceptAppLink("https://samples.example/multifactor/return?portal=$portal", now = 2_000))
        assertEquals(SheetReturn.Shared(portal, receipt), pending.acceptAppLink(returned, now = 3_000))
    }

    @Test fun theConfirmAnswerIsRead() {
        val answer = JSONObject("""{"account":"acc_1","service":"Amazon","access":"full","expires_at":"2026-12-12T22:30:00.000Z"}""")
        assertEquals(
            Connected("Amazon", "full", Instant.parse("2026-12-12T22:30:00Z")),
            SampleServer.readConnected(answer),
        )
        assertNull(SampleServer.readConnected(JSONObject("""{"service":"Amazon","access":"full","expires_at":null}""")).expiresAt)
    }

    @Test fun theAccessLineSaysTheLevelAndTheEnd() {
        val zone = ZoneId.of("America/Los_Angeles")
        val now = Instant.parse("2026-12-11T18:00:00Z") // Fri 10:00 AM
        val tomorrow = Instant.parse("2026-12-12T22:30:00Z") // Sat 2:30 PM
        assertEquals("Full access, until tomorrow at 2:30 PM", accessLine("full", tomorrow, now, zone))
        assertEquals("Read-only access, until today at 11:00 AM", accessLine("read_only", now.plusSeconds(3600), now, zone))
        assertEquals("Full access, until Tue, Dec 15 at 2:30 PM", accessLine("full", tomorrow.plusSeconds(3 * 86_400), now, zone))
        assertEquals("Read and write access", accessLine("read_write", null, now, zone))
    }
}
