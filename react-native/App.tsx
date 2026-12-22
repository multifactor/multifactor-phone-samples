// The sample's one screen: a button that connects an account through
// Multifactor's window, then what the server's confirm answered. The words
// on it are this sample developer's own.

import * as Crypto from "expo-crypto";
import { StatusBar } from "expo-status-bar";
import * as WebBrowser from "expo-web-browser";
import { useState } from "react";
import {
  Pressable,
  StyleSheet,
  Text,
  useColorScheme,
  View,
} from "react-native";
import {
  accessLine,
  base64url,
  confirmCall,
  fingerprint,
  PendingRequest,
  portalCall,
  readConnected,
  RETURN_PATH,
  type Call,
  type Connected,
  type SheetReturn,
} from "./connect";

/** The samples' server (../server). Yours here. */
const SERVER_HOST = "phone-samples.example.com";
const SERVER = `https://${SERVER_HOST}`;
const RETURN_LINK = `${SERVER}${RETURN_PATH}`;

type ScreenState =
  | { kind: "ready" }
  | { kind: "working" }
  | { kind: "connected"; connected: Connected }
  | { kind: "nothing-shared" };

async function send<Answer>(call: Call): Promise<Answer> {
  const response = await fetch(call.url, {
    method: call.method,
    headers: call.headers,
    body: call.body,
  });
  if (response.status !== 200)
    throw new Error(`The server answered ${response.status}`);
  return (await response.json()) as Answer;
}

/** Opens the window and confirms what the person shared. */
async function connect(): Promise<ScreenState> {
  // The app's one-time value: 32 random bytes, kept in memory for this request.
  const appValue = base64url(Crypto.getRandomBytes(32));
  const appValueFingerprint = await fingerprint(appValue, data =>
    Crypto.digest(Crypto.CryptoDigestAlgorithm.SHA384, data)
  );
  const portal = await send<{ portal: string; url: string }>(
    portalCall(SERVER, appValueFingerprint)
  );
  const pending = new PendingRequest(portal.portal, Date.now());

  // multifactor-docs:start open-sheet
  // Open the window in the phone's own browser sheet: the shared kind, never
  // a private one and never a web view of the app's own.
  const result = await WebBrowser.openAuthSessionAsync(
    portal.url,
    RETURN_LINK,
    {
      preferEphemeralSession: false,
      preferUniversalLinks: true,
    }
  );
  // multifactor-docs:end

  // multifactor-docs:start take-return
  // Take the portal and the receipt only from the sheet's own result, for
  // this request, once, then confirm on your server with the receipt and
  // the app's value.
  const taken: SheetReturn = (result.type === "success"
    ? pending.accept(result.url, Date.now())
    : null) ?? { kind: "nothing-shared" };
  if (taken.kind !== "shared") return { kind: "nothing-shared" };
  const answer = await send<{
    service: string;
    access: string;
    expires_at: string | null;
  }>(confirmCall(SERVER, taken.portal, taken.receipt, appValue));
  // multifactor-docs:end
  return { kind: "connected", connected: readConnected(answer) };
}

export default function App() {
  const [state, setState] = useState<ScreenState>({ kind: "ready" });
  const dark = useColorScheme() === "dark";
  const colors = dark
    ? {
        background: "#000000",
        card: "#1c1c1e",
        text: "#ffffff",
        secondary: "#a1a1a6",
        button: "#0a84ff",
      }
    : {
        background: "#ffffff",
        card: "#f2f2f7",
        text: "#000000",
        secondary: "#6e6e73",
        button: "#007aff",
      };

  const onConnect = async () => {
    setState({ kind: "working" });
    setState(
      await connect().catch((): ScreenState => ({ kind: "nothing-shared" }))
    );
  };

  return (
    <View style={[styles.screen, { backgroundColor: colors.background }]}>
      <StatusBar style={dark ? "light" : "dark"} />
      <View style={styles.middle}>
        {state.kind === "connected" && (
          <>
            <View style={[styles.card, { backgroundColor: colors.card }]}>
              <Text style={[styles.title, { color: colors.text }]}>
                {state.connected.service} is connected
              </Text>
              <Text style={{ color: colors.secondary, fontSize: 16 }}>
                {accessLine(state.connected.access, state.connected.expiresAt)}
              </Text>
            </View>
            <Text style={[styles.note, { color: colors.secondary }]}>
              You can also stop sharing in Multifactor.
            </Text>
          </>
        )}
        {state.kind === "nothing-shared" && (
          <Text style={[styles.title, { color: colors.text }]}>
            Nothing was shared
          </Text>
        )}
      </View>
      <Pressable
        accessibilityRole="button"
        disabled={state.kind === "working"}
        onPress={onConnect}
        style={[
          styles.button,
          {
            backgroundColor: colors.button,
            opacity: state.kind === "working" ? 0.5 : 1,
          },
        ]}
      >
        <Text style={styles.buttonText}>Connect with Multifactor</Text>
      </Pressable>
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, padding: 24, paddingTop: 64, paddingBottom: 48 },
  middle: { flex: 1, justifyContent: "center", gap: 20 },
  card: { borderRadius: 16, padding: 20, gap: 4 },
  title: { fontSize: 18, fontWeight: "600" },
  note: { fontSize: 15, textAlign: "center" },
  button: { borderRadius: 12, paddingVertical: 16, alignItems: "center" },
  buttonText: { color: "#ffffff", fontSize: 17, fontWeight: "600" },
});
