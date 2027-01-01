// Apple Push Notification service: signing and sending.

const encoder = new TextEncoder();

function base64url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/** The .p8 file's text, whether pasted with its line breaks, with \n, or on one line. */
export function keyBytes(pem: string): Uint8Array<ArrayBuffer> {
  const body = pem.replace(/\\n/g, "").replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  return Uint8Array.from(atob(body), (c) => c.charCodeAt(0));
}

/** The token Apple checks on every request: who we are, signed with the push key. */
export async function providerToken(pem: string, keyID: string, teamID: string, now = Date.now()): Promise<string> {
  const key = await crypto.subtle.importKey("pkcs8", keyBytes(pem), { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const part = (value: unknown) => base64url(encoder.encode(JSON.stringify(value)));
  const unsigned = `${part({ alg: "ES256", kid: keyID })}.${part({ iss: teamID, iat: Math.floor(now / 1000) })}`;
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, encoder.encode(unsigned));
  return `${unsigned}.${base64url(new Uint8Array(signature))}`;
}

export interface Push {
  token: string;
  sandbox: boolean;
  title: string;
  body: string;
}

export type Outcome = "sent" | "gone" | "failed";

/** Sends one notification. "gone" means the app was deleted from that phone. */
export async function send(push: Push, challenge: string, topic: string, authorization: string, fetcher = fetch): Promise<Outcome> {
  const host = push.sandbox ? "api.sandbox.push.apple.com" : "api.push.apple.com";
  try {
    const response = await fetcher(`https://${host}/3/device/${push.token}`, {
      method: "POST",
      headers: {
        "authorization": `bearer ${authorization}`,
        "apns-topic": topic,
        "apns-push-type": "alert",
        "apns-priority": "10",
        // Worth showing for two days if the phone is off.
        "apns-expiration": String(Math.floor(Date.now() / 1000) + 172_800),
      },
      body: JSON.stringify({ aps: { alert: { title: push.title, body: push.body }, sound: "default" }, challenge }),
      signal: AbortSignal.timeout(8_000),
    });
    const text = await response.text();
    if (response.ok) return "sent";
    const reason = (() => {
      try {
        return (JSON.parse(text) as { reason?: string }).reason ?? "";
      } catch {
        return "";
      }
    })();
    if (response.status === 410 || reason === "BadDeviceToken" || reason === "DeviceTokenNotForTopic") return "gone";
    console.error(`APNs ${response.status} ${reason}`);
    return "failed";
  } catch (error) {
    console.error(`APNs unreachable: ${error}`);
    return "failed";
  }
}
