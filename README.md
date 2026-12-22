# Multifactor phone samples

Four small apps that connect a person's online account to your app through
Multifactor's window, opened in the phone's own browser sheet, and the small
server they all call. Each app has one screen: a button, **Connect with
Multifactor**, and then what your server confirmed.

| Folder            | App                                                                      | The sheet                                                                   |
| ----------------- | ------------------------------------------------------------------------ | --------------------------------------------------------------------------- |
| `ios-swift/`      | SwiftUI, iOS 17.4 and later                                              | `ASWebAuthenticationSession` (SwiftUI's `webAuthenticationSession`), shared |
| `android-kotlin/` | One activity, Jetpack Compose                                            | Chrome's Auth Tab (Chrome 137 and later); a Custom Tab on other browsers    |
| `react-native/`   | Expo                                                                     | `expo-web-browser`'s `openAuthSessionAsync`                                 |
| `flutter/`        | Flutter                                                                  | `flutter_web_auth_2`                                                        |
| `server/`         | TypeScript on the `multifactor` package, for Node and Cloudflare Workers |                                                                             |

There is no native package of ours: each app uses its platform's own sheet, or
that platform's usual library for it.

## How a phone app connects an account

1. The app makes a one-time value: 32 random bytes, kept in memory for this
   one request.
2. It sends the value's fingerprint (SHA-384, base64url), never the value, to
   your server's `POST /portal`.
3. Your server makes a portal for a phone app with the SDK, naming your return
   link and the fingerprint, and answers with the window's address.
4. The app opens that address in the phone's own sheet: the shared kind, never
   a private one and never a web view of its own. On an iPhone, the phone first
   asks, in an alert of its own, whether the app may use `multifactor.com` to
   sign in.
5. The person signs in, chooses the account, and presses Share. The window
   sends them back to your return link with `portal` and a one-time `receipt`.
6. The app takes `portal` and `receipt` only from the sheet's own result, and
   sends the receipt and its value to your server's `POST /confirm`, in the
   body. A return with no receipt means nothing was shared.
7. Your server confirms with the SDK. Only then does the share take effect; a
   share not confirmed within 10 minutes is undone.

The apps take a return only from the sheet they opened. On Android, a browser
with no Auth Tab returns by an App Link, which any page could open, so the
apps take it only for their own request's portal, once, within 10 minutes.

## The server

```sh
cd server
npm install
MULTIFACTOR_API_KEY=… RETURN_URL=https://your-site.example/multifactor/return npm start
```

It reads your app's API key from `MULTIFACTOR_API_KEY`, never from its code.
Its settings:

| Variable                                 | What it is                                                  |
| ---------------------------------------- | ----------------------------------------------------------- |
| `MULTIFACTOR_API_KEY`                    | Your app's API key (a secret)                               |
| `RETURN_URL`                             | Your return link, exactly as your app's settings list it    |
| `APPLE_APP_ID`                           | Your iPhone app: your team id, a dot, your bundle id        |
| `ANDROID_PACKAGE`, `ANDROID_CERT_SHA256` | Your Android app's id and its signing certificate's SHA-256 |
| `MULTIFACTOR_API_URL`                    | Leave it out for Multifactor's own API                      |

It serves the two files your return link's site must serve, so that the phone
hands the link only to your app: `/.well-known/apple-app-site-association`
(your app under `webcredentials`) and `/.well-known/assetlinks.json`. The
`well-known/` folder of each app has a template of its file. At the return
link it serves a one-line page, for a phone without the app.

As a Cloudflare Worker: `npm run build`, then make a `wrangler.jsonc` beside
`package.json` with your own values:

```jsonc
{
  "name": "your-phone-samples-server",
  "main": "dist/worker.js",
  "build": { "command": "node build.mjs worker" },
  "compatibility_date": "2026-12-01",
  "vars": {
    "RETURN_URL": "https://phone-samples.example.com/multifactor/return",
    "APPLE_APP_ID": "<your team id>.<your bundle id>",
    "ANDROID_PACKAGE": "<your application id>",
    "ANDROID_CERT_SHA256": "<your signing certificate's SHA-256>",
  },
}
```

then `npx wrangler deploy` and `npx wrangler secret put MULTIFACTOR_API_KEY`.
The Worker must be public: the phones call it, and Apple and Google fetch its
two files with no sign-in.

## The apps

Every app names its server as `phone-samples.example.com`, a placeholder: put
your server's host in its place. In each: `SAMPLE_SERVER_HOST` in
`ios-swift/project.yml`, `sampleServerHost` in `android-kotlin/gradle.properties`,
`SERVER_HOST` in `react-native/App.tsx` and `serverHost` in
`flutter/lib/main.dart`, and the return link's host in each app's own
association settings (named below).

- **Swift**: `brew install xcodegen`, then `cd ios-swift && xcodegen generate`
  and open `PhoneSample.xcodeproj`. Set your team and bundle id in
  `project.yml`; its Associated Domains entitlement lists the server's host
  under `webcredentials`. Tests: XCTest (`PhoneSampleTests`).
- **Kotlin**: `cd android-kotlin && ./gradlew assembleDebug`. Its debug key is
  `debug.keystore`, beside it, so the server can list its fingerprint (a debug
  key is no secret: sign your own release with yours). Tests:
  `./gradlew testDebugUnitTest`.
- **React Native**: `cd react-native && npm install && npx expo run:ios` (or
  `run:android`). `app.json` holds the associated domain and the App Link.
  Tests: `npm test`.
- **Flutter**: `cd flutter && flutter create --platforms=ios,android .` (once,
  to make the platform folders around the Android manifest kept here), then
  `flutter run`. Add the Associated Domains capability
  (`webcredentials:<your server's host>`) to the iOS Runner in Xcode. Tests:
  `flutter test`.

Every app's tests check the same rules: the value's fingerprint against
Multifactor's published test vector, the return read from the sheet's result
only, a return with no receipt read as nothing shared, and the receipt and the
value sent in a body.
