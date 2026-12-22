// The sample's one screen: a button that connects an account through
// Multifactor's window, then what the server's confirm answered. The words
// on it are this sample developer's own.

package com.multifactor.samples.phone

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.browser.auth.AuthTabIntent
import androidx.browser.customtabs.CustomTabsClient
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

sealed interface ScreenState {
    data object Ready : ScreenState
    data object Working : ScreenState
    data class Done(val connected: Connected) : ScreenState
    data object NothingShared : ScreenState
}

class MainActivity : ComponentActivity() {
    // Registered before the activity starts, as the Auth Tab requires.
    private val authTab = AuthTabIntent.registerActivityResultLauncher(this, ::onAuthTabResult)
    private val server = SampleServer("https://${BuildConfig.SAMPLE_SERVER_HOST}")

    private var state by mutableStateOf<ScreenState>(ScreenState.Ready)
    private var appValue: AppValue? = null
    private var pending: PendingRequest? = null
    private var plainTabOpen = false
    private var pausedSincePlainTab = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A return link that started the app is dropped: no request of this
        // copy of the app is open.
        setContent { SampleScreen(state, onConnect = ::connect) }
    }

    private fun connect() {
        state = ScreenState.Working
        val value = AppValue.make()
        lifecycleScope.launch {
            val portal = runCatching {
                withContext(Dispatchers.IO) { server.startPortal(value.fingerprint) }
            }.getOrElse {
                state = ScreenState.NothingShared
                return@launch
            }
            appValue = value
            pending = PendingRequest(portal.portal, System.currentTimeMillis())
            open(portal.url)
        }
    }

    // multifactor-docs:start open-sheet
    // Open the window in Chrome's Auth Tab, shared and never ephemeral, and
    // never in a web view of the app's own. A browser with no Auth Tab opens
    // it in a plain tab inside the app (a Custom Tab).
    private fun open(url: String) {
        val browser = CustomTabsClient.getPackageName(this, null)
        if (browser != null && CustomTabsClient.isAuthTabSupported(this, browser)) {
            val tab = AuthTabIntent.Builder().build()
            tab.intent.setPackage(browser)
            tab.launch(authTab, Uri.parse(url), server.returnHost, server.returnPath)
        } else {
            plainTabOpen = true
            pausedSincePlainTab = false
            CustomTabsIntent.Builder().build().launchUrl(this, Uri.parse(url))
        }
    }
    // multifactor-docs:end

    // multifactor-docs:start take-return
    // Take the portal and the receipt only from the Auth Tab's own result.
    private fun onAuthTabResult(result: AuthTabIntent.AuthResult) {
        val request = pending ?: return
        pending = null
        val returned = if (result.resultCode == AuthTabIntent.RESULT_OK) result.resultUri?.toString() else null
        confirmShare(SheetReturn.read(returned, request.portal))
    }

    // The plain tab's return comes as an App Link: taken only while this
    // app's own request is open (the same portal, once, within 10 minutes).
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val url = intent.data?.toString() ?: return
        val taken = pending?.acceptAppLink(url, System.currentTimeMillis()) ?: return
        pending = null
        plainTabOpen = false
        confirmShare(taken)
    }
    // multifactor-docs:end

    override fun onPause() {
        super.onPause()
        if (plainTabOpen) pausedSincePlainTab = true
    }

    override fun onResume() {
        super.onResume()
        if (plainTabOpen && pausedSincePlainTab) {
            // The plain tab closed with no return: nothing was shared.
            plainTabOpen = false
            pending = null
            state = ScreenState.NothingShared
        }
    }

    /** Confirms on the server with the receipt and the app's value. */
    private fun confirmShare(taken: SheetReturn) {
        val value = appValue
        appValue = null
        if (taken !is SheetReturn.Shared || value == null) {
            state = ScreenState.NothingShared
            return
        }
        lifecycleScope.launch {
            state = runCatching {
                withContext(Dispatchers.IO) { server.confirm(taken.portal, taken.receipt, value.value) }
            }.fold(onSuccess = { ScreenState.Done(it) }, onFailure = { ScreenState.NothingShared })
        }
    }
}

@Composable
fun SampleScreen(state: ScreenState, onConnect: () -> Unit) {
    val colors = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()
    MaterialTheme(colorScheme = colors) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .background(colors.background)
                .safeDrawingPadding()
                .padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            Spacer(Modifier.weight(1f))
            when (state) {
                is ScreenState.Done -> {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(colors.surfaceVariant, RoundedCornerShape(16.dp))
                            .padding(20.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Text(
                            "${state.connected.service} is connected",
                            color = colors.onSurface,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = 18.sp,
                        )
                        Text(
                            accessLine(state.connected.access, state.connected.expiresAt),
                            color = colors.onSurfaceVariant,
                        )
                    }
                    Text("You can also stop sharing in Multifactor.", color = colors.onSurfaceVariant)
                }
                ScreenState.NothingShared ->
                    Text("Nothing was shared", color = colors.onBackground, fontWeight = FontWeight.SemiBold, fontSize = 18.sp)
                else -> Unit
            }
            Spacer(Modifier.weight(1f))
            Button(
                onClick = onConnect,
                enabled = state != ScreenState.Working,
                modifier = Modifier.fillMaxWidth(),
            ) { Text("Connect with Multifactor") }
        }
    }
}
