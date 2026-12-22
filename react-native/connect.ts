// What the sample does to connect an account, apart from its screen: the
// one-time value, the two calls to its server, and reading the sheet's
// return. App.tsx opens the sheet with them. No React Native imports, so the
// tests run it as it is.

/** The return link the app's settings list, on the server's host. */
export const RETURN_PATH = "/multifactor/return";
/** How long a request stays open for its return: the window's own time to confirm. */
export const TEN_MINUTES = 10 * 60 * 1000;

export function base64url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary)
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

export function fromBase64url(text: string): Uint8Array<ArrayBuffer> {
  const base64 = text.replace(/-/g, "+").replace(/_/g, "/");
  const binary = atob(base64 + "=".repeat((4 - (base64.length % 4)) % 4));
  return Uint8Array.from(binary, char => char.charCodeAt(0));
}

/** The platform's SHA-384: expo-crypto's on a phone. */
export type Sha384 = (data: Uint8Array<ArrayBuffer>) => Promise<ArrayBuffer>;

/**
 * The fingerprint of the app's one-time value (32 random bytes, base64url):
 * base64url of the SHA-384 of its bytes. The server is given only this; the
 * value itself goes with the receipt, so only this copy of the app can
 * finish the request it started.
 */
export async function fingerprint(
  value: string,
  sha384: Sha384
): Promise<string> {
  return base64url(new Uint8Array(await sha384(fromBase64url(value))));
}

/** What the sheet returned. */
export type SheetReturn =
  | { kind: "shared"; portal: string; receipt: string }
  | { kind: "nothing-shared" };

const NOTHING: SheetReturn = { kind: "nothing-shared" };

/** The query of a URL as names and values. */
function query(url: string): Map<string, string> {
  const params = new Map<string, string>();
  const search = url.split("#")[0]!.split("?")[1] ?? "";
  for (const pair of search.split("&")) {
    const at = pair.indexOf("=");
    if (at > 0)
      params.set(
        decodeURIComponent(pair.slice(0, at)),
        decodeURIComponent(pair.slice(at + 1))
      );
  }
  return params;
}

/**
 * Reads `portal` and `receipt` from the sheet's own result. A return for
 * another portal than the one this app opened, or with no receipt, is
 * nothing shared.
 */
export function readReturn(
  returned: string | null | undefined,
  openedPortal: string
): SheetReturn {
  if (!returned) return NOTHING;
  const params = query(returned);
  const receipt = params.get("receipt");
  if (params.get("portal") !== openedPortal || !receipt) return NOTHING;
  return { kind: "shared", portal: openedPortal, receipt };
}

/**
 * The request this app has open: the only one a return may finish. On
 * Android the sheet is a plain browser tab and its return comes back as an
 * App Link, which any page could open; so a return is taken only for this
 * request's portal, once, within 10 minutes of opening it, and dropped
 * otherwise.
 */
export class PendingRequest {
  #finished = false;
  constructor(
    readonly portal: string,
    private readonly openedAt: number
  ) {}

  accept(returned: string | null | undefined, now: number): SheetReturn | null {
    if (
      this.#finished ||
      now < this.openedAt ||
      now - this.openedAt > TEN_MINUTES
    )
      return null;
    const taken = readReturn(returned, this.portal);
    if (taken.kind !== "shared") return null;
    this.#finished = true;
    return taken;
  }
}

/** A call to the server, as it goes. */
export interface Call {
  url: string;
  method: "POST";
  headers: Record<string, string>;
  body: string;
}

const post = (url: string, body: Record<string, string>): Call => ({
  url,
  method: "POST",
  headers: { "content-type": "application/json" },
  body: JSON.stringify(body),
});

/** POST /portal, with the value's fingerprint in the body. */
export const portalCall = (server: string, appValueFingerprint: string): Call =>
  post(`${server}/portal`, { app_value_fingerprint: appValueFingerprint });

/** POST /confirm, with the receipt and the value itself in the body, never in an address. */
export const confirmCall = (
  server: string,
  portal: string,
  receipt: string,
  appValue: string
): Call => post(`${server}/confirm`, { portal, receipt, app_value: appValue });

/** What the server's confirm answered. */
export interface Connected {
  service: string;
  access: string;
  expiresAt: Date | null;
}

export function readConnected(answer: {
  service: string;
  access: string;
  expires_at: string | null;
}): Connected {
  return {
    service: answer.service,
    access: answer.access,
    expiresAt: answer.expires_at ? new Date(answer.expires_at) : null,
  };
}

/** The calendar day of `date` where the person is, as "2026-12-12". */
function dayIn(date: Date, timeZone?: string): string {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(date);
}

/** The result's second line, in the sample developer's own words: "Full access, until tomorrow at 2:30 PM". */
export function accessLine(
  access: string,
  expiresAt: Date | null,
  now = new Date(),
  timeZone?: string
): string {
  const level =
    access === "read_only"
      ? "Read-only access"
      : access === "read_write"
        ? "Read and write access"
        : access === "full"
          ? "Full access"
          : "Custom access";
  if (!expiresAt) return level;
  const at = new Intl.DateTimeFormat("en-US", {
    timeZone,
    hour: "numeric",
    minute: "2-digit",
  })
    .format(expiresAt)
    .replace(/\s/g, " ");
  const end = dayIn(expiresAt, timeZone);
  if (end === dayIn(now, timeZone)) return `${level}, until today at ${at}`;
  if (end === dayIn(new Date(now.getTime() + 86_400_000), timeZone))
    return `${level}, until tomorrow at ${at}`;
  const day = new Intl.DateTimeFormat("en-US", {
    timeZone,
    weekday: "short",
    month: "short",
    day: "numeric",
  }).format(expiresAt);
  return `${level}, until ${day} at ${at}`;
}
