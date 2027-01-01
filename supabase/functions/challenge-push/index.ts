// Compete notifications. The phone calls this after it dares friends or puts
// a round in, naming only the challenge. claim_challenge_pushes decides who
// hears and what it says, and each notification goes out once.
//
// Secrets, from the Apple Developer account (see supabase/README.md):
//   APNS_KEY_ID       the push key's ID
//   APNS_TEAM_ID      the team ID
//   APNS_PRIVATE_KEY  the whole text of the key's .p8 file
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided by Supabase.

import { createClient } from "npm:@supabase/supabase-js@2";
import { providerToken, type Push, send } from "./apns.ts";

const TOPIC = "com.danfinkel.golfdash";
const UUID = /^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$/i;

// Kept between requests: Apple wants one token used for 20 to 60 minutes.
let signed: { token: string; at: number } | null = null;

function reply(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return reply(405, { error: "method" });
  const env = (name: string) => Deno.env.get(name) ?? "";
  const [url, serviceKey] = [env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY")];
  const [keyID, teamID, pem] = [env("APNS_KEY_ID").trim(), env("APNS_TEAM_ID").trim(), env("APNS_PRIVATE_KEY")];
  if (!url || !serviceKey || !keyID || !teamID || !pem) return reply(503, { error: "not_configured" });

  const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
  const session = request.headers.get("Authorization")?.replace(/^Bearer\s+/i, "") ?? "";
  const { data: { user } } = await admin.auth.getUser(session);
  if (!user) return reply(401, { error: "signed_out" });

  const body = await request.json().catch(() => null) as { challenge?: unknown } | null;
  const challenge = body?.challenge;
  if (typeof challenge !== "string" || !UUID.test(challenge)) return reply(400, { error: "bad_request" });

  // Signed before claiming: a bad key shouldn't use up the notifications.
  let authorization: string;
  try {
    if (!signed || Date.now() - signed.at > 40 * 60_000) {
      signed = { token: await providerToken(pem, keyID, teamID), at: Date.now() };
    }
    authorization = signed.token;
  } catch (error) {
    console.error(`APNS_PRIVATE_KEY can't be read: ${error}`);
    return reply(503, { error: "not_configured" });
  }

  const { data, error } = await admin.rpc("claim_challenge_pushes", { sender: user.id, challenge });
  if (error) {
    console.error("claim failed", error);
    return reply(500, { error: "server" });
  }
  const pushes = (data ?? []) as Push[];
  const outcomes = await Promise.all(pushes.map((push) => send(push, challenge, TOPIC, authorization)));
  const gone = pushes.filter((_, index) => outcomes[index] === "gone").map((push) => push.token);
  if (gone.length > 0) await admin.from("push_tokens").delete().in("token", gone);
  const count = (outcome: string) => outcomes.filter((o) => o === outcome).length;
  console.log(`challenge-push: ${count("sent")} sent, ${gone.length} gone, ${count("failed")} failed`);
  return reply(200, { sent: count("sent") });
});
