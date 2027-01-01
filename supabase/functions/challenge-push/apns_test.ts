// Run with: deno test supabase/functions/challenge-push/
import { keyBytes, providerToken, send } from "./apns.ts";

function check(condition: boolean, what: string) {
  if (!condition) throw new Error(`FAILED: ${what}`);
}

const decode = (text: string) => Uint8Array.from(atob(text.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));

Deno.test("the provider token is signed with the key", async () => {
  const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const der = new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
  const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(String.fromCharCode(...der)).replace(/(.{64})/g, "$1\n")}\n-----END PRIVATE KEY-----\n`;
  check(keyBytes(pem.replace(/\n/g, "\\n")).length === der.length, "a key pasted with \\n is read too");
  const [header, claims, signature] = (await providerToken(pem, "KEY1234567", "TEAM123456", 1_800_000_000_000)).split(".");
  const text = new TextDecoder();
  check(text.decode(decode(header)) === '{"alg":"ES256","kid":"KEY1234567"}', "header");
  check(text.decode(decode(claims)) === '{"iss":"TEAM123456","iat":1800000000}', "claims");
  const valid = await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, pair.publicKey, decode(signature),
    new TextEncoder().encode(`${header}.${claims}`));
  check(valid, "signature");
});

Deno.test("sending says what became of it", async () => {
  const push = { token: "ab", sandbox: true, title: "T", body: "B" };
  let asked = "";
  const answer = (status: number, body: string) => ((url: string, init: RequestInit) => {
    asked = `${url} ${init.body}`;
    return Promise.resolve(new Response(body, { status }));
  }) as unknown as typeof fetch;
  check(await send(push, "c1", "topic", "jwt", answer(200, "")) === "sent", "200");
  check(asked.startsWith("https://api.sandbox.push.apple.com/3/device/ab ") && asked.includes('"challenge":"c1"'), "request");
  check(await send(push, "c1", "topic", "jwt", answer(410, '{"reason":"Unregistered"}')) === "gone", "410");
  check(await send(push, "c1", "topic", "jwt", answer(400, '{"reason":"BadDeviceToken"}')) === "gone", "bad token");
  check(await send(push, "c1", "topic", "jwt", answer(403, '{"reason":"InvalidProviderToken"}')) === "failed", "403");
});
