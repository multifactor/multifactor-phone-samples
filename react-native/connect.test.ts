// The sample's own rules, on its real code: the value's fingerprint (the shared
// test vector), the return taken from the sheet's result, a return with no
// receipt read as nothing shared, the receipt and the value sent in a body,
// and a return taken only for its own request, once, within 10 minutes.

import { webcrypto } from "node:crypto";
import {
  accessLine,
  confirmCall,
  fingerprint,
  fromBase64url,
  PendingRequest,
  portalCall,
  readConnected,
  readReturn,
  TEN_MINUTES,
} from "./connect";

const sha384 = (data: Uint8Array<ArrayBuffer>) =>
  webcrypto.subtle.digest("SHA-384", data);
const portal = "prt_K8wR2nX5vL1c";
const receipt = "NjTT6VZ32NM0XEV2OtIKBJOecDyZkUp4Z3xwfzMqLRw";
const returned = `https://samples.example/multifactor/return?portal=${portal}&receipt=${receipt}`;

test("the fingerprint is the SHA-384 of the value's bytes", async () => {
  // packages/shared/lib/crypto/platform/cases.json, "confirm".
  expect(
    await fingerprint("zJ3BoGZXmoylWp4PctlhNb68V9d3N9EjdNd4VUrD5Vs", sha384)
  ).toBe("mBcMI2HkbEKNKgwqnpmyvodRleOs29FNGamPwExXBcqAX8iAMh3r5JaA6Ef-94yc");
  expect(
    fromBase64url("zJ3BoGZXmoylWp4PctlhNb68V9d3N9EjdNd4VUrD5Vs")
  ).toHaveLength(32);
});

test("the return gives the portal and the receipt", () => {
  expect(readReturn(returned, portal)).toEqual({
    kind: "shared",
    portal,
    receipt,
  });
});

test("a return with no receipt, or Cancel, is nothing shared", () => {
  expect(
    readReturn(
      `https://samples.example/multifactor/return?portal=${portal}`,
      portal
    )
  ).toEqual({ kind: "nothing-shared" });
  expect(
    readReturn(
      `https://samples.example/multifactor/return?portal=${portal}&receipt=`,
      portal
    )
  ).toEqual({ kind: "nothing-shared" });
  expect(readReturn(null, portal)).toEqual({ kind: "nothing-shared" });
});

test("a return for another portal is nothing shared", () => {
  expect(readReturn(returned, "prt_other0000000")).toEqual({
    kind: "nothing-shared",
  });
});

test("a return is taken for its own request, once, within 10 minutes", () => {
  const pending = new PendingRequest(portal, 1_000);
  expect(pending.accept(returned, 60_000)).toEqual({
    kind: "shared",
    portal,
    receipt,
  });
  expect(pending.accept(returned, 61_000)).toBeNull();
  expect(
    new PendingRequest("prt_other0000000", 1_000).accept(returned, 2_000)
  ).toBeNull();
  expect(
    new PendingRequest(portal, 1_000).accept(returned, 1_000 + TEN_MINUTES + 1)
  ).toBeNull();
});

test("the receipt and the value go in a body", () => {
  const call = confirmCall(
    "https://samples.example",
    portal,
    receipt,
    "zJ3BoGZXmoylWp4PctlhNb68V9d3N9EjdNd4VUrD5Vs"
  );
  expect(call.url).toBe("https://samples.example/confirm");
  expect(call.method).toBe("POST");
  expect(call.headers["content-type"]).toBe("application/json");
  expect(JSON.parse(call.body)).toEqual({
    portal,
    receipt,
    app_value: "zJ3BoGZXmoylWp4PctlhNb68V9d3N9EjdNd4VUrD5Vs",
  });
});

test("the portal is made with the fingerprint only", () => {
  const call = portalCall(
    "https://samples.example",
    "mBcMI2HkbEKNKgwqnpmyvodRleOs29FNGamPwExXBcqAX8iAMh3r5JaA6Ef-94yc"
  );
  expect(call.url).toBe("https://samples.example/portal");
  expect(JSON.parse(call.body)).toEqual({
    app_value_fingerprint:
      "mBcMI2HkbEKNKgwqnpmyvodRleOs29FNGamPwExXBcqAX8iAMh3r5JaA6Ef-94yc",
  });
});

test("the confirm answer is read", () => {
  expect(
    readConnected({
      service: "Amazon",
      access: "full",
      expires_at: "2026-12-12T22:30:00.000Z",
    })
  ).toEqual({
    service: "Amazon",
    access: "full",
    expiresAt: new Date("2026-12-12T22:30:00Z"),
  });
  expect(
    readConnected({ service: "Amazon", access: "full", expires_at: null })
      .expiresAt
  ).toBeNull();
});

test("the access line says the level and the end", () => {
  const zone = "America/Los_Angeles";
  const now = new Date("2026-12-11T18:00:00Z"); // Fri 10:00 AM
  const tomorrow = new Date("2026-12-12T22:30:00Z"); // Sat 2:30 PM
  expect(accessLine("full", tomorrow, now, zone)).toBe(
    "Full access, until tomorrow at 2:30 PM"
  );
  expect(
    accessLine("read_only", new Date(now.getTime() + 3_600_000), now, zone)
  ).toBe("Read-only access, until today at 11:00 AM");
  expect(
    accessLine("full", new Date(tomorrow.getTime() + 3 * 86_400_000), now, zone)
  ).toBe("Full access, until Tue, Dec 15 at 2:30 PM");
  expect(accessLine("read_write", null, now, zone)).toBe(
    "Read and write access"
  );
});
