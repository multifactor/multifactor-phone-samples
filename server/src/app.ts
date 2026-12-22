// The phone samples' server: the four sample apps call it to open
// Multifactor's window and to confirm what the person shared. One fetch
// handler, which runs on Node (src/node.ts) and as a Cloudflare Worker
// (src/worker.ts). Its API key comes from MULTIFACTOR_API_KEY, never from
// this code.
//
//   POST /portal    { app_value_fingerprint }          → { portal, url }
//   POST /confirm   { portal, receipt, app_value }     → { service, access, expires_at }
//   GET  /.well-known/apple-app-site-association          the iPhone app
//   GET  /.well-known/assetlinks.json                     the Android app
//   GET  <the return link's path>                         a page for a phone without the app

import { Multifactor, MultifactorError, type Access } from "multifactor";

export interface Config {
  /** The app's API key. Only the two calls need it: the files and the
   *  return page are served without one. */
  apiKey?: string;
  /** The API's address; Multifactor's own when left out. */
  apiUrl?: string;
  /** The return link, exactly as the app's settings list it. */
  returnUrl: string;
  /** The iPhone app's App ID: its team, then its bundle id. */
  appleAppId?: string;
  /** The Android app's package and its signing certificate's SHA-256. */
  androidPackage?: string;
  androidCertSha256?: string;
}

/** What the server asks for: Full access, for 24 hours. */
const ACCESS: Access = "full";
const SHARE_HOURS = 24;

/** A SHA-384 fingerprint, and the app's value and the receipt (32 bytes
 *  each), base64url without padding. */
const FINGERPRINT = /^[A-Za-z0-9_-]{64}$/;
const APP_VALUE = /^[A-Za-z0-9_-]{43}$/;
const PORTAL_ID = /^prt_[A-Za-z0-9]{1,64}$/;
const RECEIPT = /^[A-Za-z0-9_-]{43}$/;

const json = (body: unknown, status = 200): Response =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      "content-type": "application/json",
      "cache-control": "no-store",
    },
  });

const refuse = (status: number, code: string, message: string): Response =>
  json({ error: { code, message } }, status);

/** The JSON body of a POST, or null. */
async function body(request: Request): Promise<Record<string, unknown> | null> {
  if (!request.headers.get("content-type")?.startsWith("application/json"))
    return null;
  try {
    const parsed: unknown = await request.json();
    return parsed && typeof parsed === "object" && !Array.isArray(parsed)
      ? (parsed as Record<string, unknown>)
      : null;
  } catch {
    return null;
  }
}

/** The server was started with no API key: its two calls say so plainly. */
export class MissingKeyError extends Error {
  constructor() {
    super(
      "This server has no MULTIFACTOR_API_KEY. Set it to the app's API key."
    );
  }
}

export function client(config: Config): Multifactor {
  if (!config.apiKey) throw new MissingKeyError();
  return new Multifactor({ apiKey: config.apiKey, baseUrl: config.apiUrl });
}

/** Makes a portal for a phone app, naming the return link and the app's
 *  fingerprint. The SDK sends both halves of the share's key, so nothing of
 *  it goes through the phone. */
async function portal(request: Request, config: Config): Promise<Response> {
  const input = await body(request);
  const fingerprint = input?.app_value_fingerprint;
  if (typeof fingerprint !== "string" || !FINGERPRINT.test(fingerprint))
    return refuse(
      400,
      "invalid_request",
      "Send app_value_fingerprint: the SHA-384 of the app's value, base64url."
    );
  const made = await client(config).portals.create({
    form: "phone",
    return_url: config.returnUrl,
    app_value_fingerprint: fingerprint,
    access: ACCESS,
    expires_at: new Date(Date.now() + SHARE_HOURS * 3600_000).toISOString(),
  });
  return json({ portal: made.id, url: made.url });
}

/** Confirms the share with the receipt and the app's value. Only then does
 *  it take effect. */
async function confirm(request: Request, config: Config): Promise<Response> {
  const input = await body(request);
  const portalId = input?.portal;
  const receipt = input?.receipt;
  const appValue = input?.app_value;
  if (
    typeof portalId !== "string" ||
    !PORTAL_ID.test(portalId) ||
    typeof receipt !== "string" ||
    !RECEIPT.test(receipt) ||
    typeof appValue !== "string" ||
    !APP_VALUE.test(appValue)
  )
    return refuse(
      400,
      "invalid_request",
      "Send portal, receipt and app_value."
    );
  const multifactor = client(config);
  const confirmed = await multifactor.portals.confirm(portalId, {
    receipt,
    app_value: appValue,
  });
  if (confirmed.status !== "completed" || !confirmed.account)
    return refuse(409, "not_shared", "Nothing was shared.");
  const account = await multifactor.accounts.get(confirmed.account);
  const service = await multifactor.services.get(account.service.id);
  return json({
    account: account.id,
    service: service.name,
    access: account.access,
    expires_at: account.expires_at,
  });
}

/** The iPhone file: the app may use this site's links to sign in
 *  (`webcredentials`), which is what lets the sheet hand the return link to
 *  it alone. */
function appleAppSiteAssociation(config: Config): Response {
  if (!config.appleAppId) return new Response("Not found", { status: 404 });
  return json({ webcredentials: { apps: [config.appleAppId] } });
}

/** The Android file: the app's package and its signing certificate, so the
 *  Auth Tab and App Links hand the return link to it alone. */
function assetLinks(config: Config): Response {
  if (!config.androidPackage || !config.androidCertSha256)
    return new Response("Not found", { status: 404 });
  return json([
    {
      relation: ["delegate_permission/common.handle_all_urls"],
      target: {
        namespace: "android_app",
        package_name: config.androidPackage,
        sha256_cert_fingerprints: [config.androidCertSha256],
      },
    },
  ]);
}

/** The return link opened on a phone without the app. */
const RETURN_PAGE = `<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Return to the app</title>
<p style="font: 17px/1.5 system-ui, sans-serif; margin: 32px">Open the app on the phone where you started, and connect from there.</p>
</html>
`;

export async function handle(
  request: Request,
  config: Config
): Promise<Response> {
  const url = new URL(request.url);
  const returnPath = new URL(config.returnUrl).pathname;
  try {
    if (request.method === "POST" && url.pathname === "/portal")
      return await portal(request, config);
    if (request.method === "POST" && url.pathname === "/confirm")
      return await confirm(request, config);
    if (
      request.method === "GET" &&
      url.pathname === "/.well-known/apple-app-site-association"
    )
      return appleAppSiteAssociation(config);
    if (
      request.method === "GET" &&
      url.pathname === "/.well-known/assetlinks.json"
    )
      return assetLinks(config);
    if (request.method === "GET" && url.pathname === returnPath)
      return new Response(RETURN_PAGE, {
        headers: {
          "content-type": "text/html; charset=utf-8",
          "cache-control": "no-store",
          "referrer-policy": "no-referrer",
        },
      });
    return new Response("Not found", { status: 404 });
  } catch (error) {
    if (error instanceof MissingKeyError)
      return refuse(500, "missing_api_key", error.message);
    // The API's refusal, passed on: a wrong value or receipt, an ended
    // portal. Anything of ours stays a 500.
    if (error instanceof MultifactorError)
      return refuse(
        error.status < 500 ? error.status : 502,
        error.code,
        error.message
      );
    throw error;
  }
}

/** The configuration from the environment: process.env on Node, the
 *  Worker's env on Cloudflare. */
export function configFrom(env: Record<string, unknown>): Config {
  const text = (name: string): string | undefined => {
    const value = env[name];
    return typeof value === "string" && value.trim() ? value.trim() : undefined;
  };
  const apiKey = text("MULTIFACTOR_API_KEY");
  const returnUrl = text("RETURN_URL");
  if (!returnUrl)
    throw new Error(
      "Set RETURN_URL to the return link the app's settings list."
    );
  return {
    apiKey,
    apiUrl: text("MULTIFACTOR_API_URL"),
    returnUrl,
    appleAppId: text("APPLE_APP_ID"),
    androidPackage: text("ANDROID_PACKAGE"),
    androidCertSha256: text("ANDROID_CERT_SHA256"),
  };
}
