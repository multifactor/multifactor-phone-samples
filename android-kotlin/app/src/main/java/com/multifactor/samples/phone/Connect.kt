// What the sample does to connect an account, apart from its screen: the
// one-time value, the two calls to its server, and reading the sheet's
// return. MainActivity.kt opens the sheet with them. Plain Kotlin and
// java.*, so the JVM tests run it as it is.

package com.multifactor.samples.phone

import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.net.URLDecoder
import java.security.MessageDigest
import java.security.SecureRandom
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Base64
import java.util.Locale

/**
 * The app's one-time value: 32 random bytes, kept in memory for one request.
 * Its server is given only the fingerprint; the value itself goes with the
 * receipt, so only this copy of the app can finish the request it started.
 */
class AppValue(val value: String) {
    /** base64url of the SHA-384 of its bytes: what the portal is made with. */
    val fingerprint: String get() = fingerprint(value)

    companion object {
        fun make(): AppValue {
            val bytes = ByteArray(32).also { SecureRandom().nextBytes(it) }
            return AppValue(base64url(bytes))
        }

        fun fingerprint(value: String): String =
            base64url(MessageDigest.getInstance("SHA-384").digest(Base64.getUrlDecoder().decode(value)))
    }
}

fun base64url(bytes: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)

/** What the sheet returned. */
sealed interface SheetReturn {
    /** The person pressed Share: the portal and the one-time receipt. */
    data class Shared(val portal: String, val receipt: String) : SheetReturn

    /** Cancel, or a return with no receipt: nothing was shared. */
    data object NothingShared : SheetReturn

    companion object {
        /**
         * Reads `portal` and `receipt` from the sheet's own result. A return
         * for another portal than the one this app opened is nothing shared.
         */
        fun read(returned: String?, openedPortal: String): SheetReturn {
            val query = returned?.let { runCatching { URI(it).rawQuery }.getOrNull() } ?: return NothingShared
            val parameters = query.split("&").mapNotNull { pair ->
                val parts = pair.split("=", limit = 2)
                if (parts.size == 2) decode(parts[0]) to decode(parts[1]) else null
            }.toMap()
            val receipt = parameters["receipt"]
            if (parameters["portal"] != openedPortal || receipt.isNullOrEmpty()) return NothingShared
            return Shared(openedPortal, receipt)
        }

        private fun decode(text: String) = URLDecoder.decode(text, "UTF-8")
    }
}

/**
 * The request this app has open: the only one a return may finish. On a
 * browser with no Auth Tab, the return comes back as an App Link, which any
 * page could open; the app takes it only for its own request's portal, once,
 * within 10 minutes of opening it, and drops it otherwise.
 */
class PendingRequest(val portal: String, private val openedAt: Long) {
    private var finished = false

    fun acceptAppLink(url: String, now: Long): SheetReturn? {
        if (finished || now < openedAt || now - openedAt > TEN_MINUTES) return null
        val taken = SheetReturn.read(url, portal)
        if (taken !is SheetReturn.Shared) return null
        finished = true
        return taken
    }

    companion object {
        const val TEN_MINUTES = 10 * 60 * 1000L
    }
}

/** The portal the server made: its id, and the window's address to open. */
data class StartedPortal(val portal: String, val url: String)

/** What the server's confirm answered. */
data class Connected(val service: String, val access: String, val expiresAt: Instant?)

/** A request to the server, as it goes. */
data class Call(val url: String, val method: String, val body: String)

/**
 * The samples' server (../server): it makes the portal and confirms the
 * share with the app's API key, which never reaches the phone.
 */
class SampleServer(private val base: String) {
    /** The return link the app's settings list, and the sheet ends at. */
    val returnHost: String get() = URI(base).host
    val returnPath = "/multifactor/return"

    /** POST /portal, with the value's fingerprint in the body. */
    fun portalCall(fingerprint: String) =
        Call("$base/portal", "POST", JSONObject(mapOf("app_value_fingerprint" to fingerprint)).toString())

    /** POST /confirm, with the receipt and the value itself in the body, never in an address. */
    fun confirmCall(portal: String, receipt: String, appValue: String) = Call(
        "$base/confirm",
        "POST",
        JSONObject(mapOf("portal" to portal, "receipt" to receipt, "app_value" to appValue)).toString(),
    )

    fun startPortal(fingerprint: String): StartedPortal {
        val answer = send(portalCall(fingerprint))
        return StartedPortal(answer.getString("portal"), answer.getString("url"))
    }

    fun confirm(portal: String, receipt: String, appValue: String): Connected =
        readConnected(send(confirmCall(portal, receipt, appValue)))

    /** Blocking: call it off the main thread. */
    private fun send(call: Call): JSONObject {
        val connection = URL(call.url).openConnection() as HttpURLConnection
        try {
            connection.requestMethod = call.method
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/json")
            connection.outputStream.use { it.write(call.body.toByteArray()) }
            if (connection.responseCode != 200) error("The server answered ${connection.responseCode}")
            return JSONObject(connection.inputStream.bufferedReader().readText())
        } finally {
            connection.disconnect()
        }
    }

    companion object {
        fun readConnected(answer: JSONObject) = Connected(
            service = answer.getString("service"),
            access = answer.getString("access"),
            expiresAt = if (answer.isNull("expires_at")) null else Instant.parse(answer.getString("expires_at")),
        )
    }
}

/** The result's second line, in the sample developer's own words: "Full access, until tomorrow at 2:30 PM". */
fun accessLine(access: String, expiresAt: Instant?, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): String {
    val level = when (access) {
        "read_only" -> "Read-only access"
        "read_write" -> "Read and write access"
        "full" -> "Full access"
        else -> "Custom access"
    }
    if (expiresAt == null) return level
    val end = expiresAt.atZone(zone)
    val today = now.atZone(zone).toLocalDate()
    val at = end.format(DateTimeFormatter.ofPattern("h:mm a", Locale.US))
    return when (end.toLocalDate()) {
        today -> "$level, until today at $at"
        today.plusDays(1) -> "$level, until tomorrow at $at"
        else -> "$level, until ${end.format(DateTimeFormatter.ofPattern("EEE, MMM d", Locale.US))} at $at"
    }
}
