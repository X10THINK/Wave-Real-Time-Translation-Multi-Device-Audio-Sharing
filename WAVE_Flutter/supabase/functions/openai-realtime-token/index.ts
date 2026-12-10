import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.80.0";

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status,
  headers: { "content-type": "application/json", "cache-control": "no-store" },
});
const hex = (bytes: ArrayBuffer) => Array.from(new Uint8Array(bytes))
  .map((value) => value.toString(16).padStart(2, "0")).join("");
const sha256 = async (value: string) => hex(await crypto.subtle.digest(
  "SHA-256", new TextEncoder().encode(value),
));
const decodeRoomProof = (value: string): Uint8Array | null => {
  if (!/^[A-Za-z0-9_-]+$/.test(value)) return null;
  const base64 = value.replaceAll("-", "+").replaceAll("_", "/") +
    "=".repeat((4 - value.length % 4) % 4);
  try {
    const decoded = atob(base64);
    return Uint8Array.from(decoded, (character) => character.charCodeAt(0));
  } catch {
    return null;
  }
};

Deno.serve(async (request) => {
  if (request.method !== "POST") return json({ code: "method_not_allowed" }, 405);
  const authorization = request.headers.get("authorization") ?? "";
  if (!authorization.startsWith("Bearer ")) return json({ code: "unauthorized" }, 401);
  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false },
  });
  const { data: userData, error: userError } =
    await userClient.auth.getUser(authorization.slice(7));
  if (userError || !userData.user) return json({ code: "unauthorized" }, 401);

  let body: Record<string, unknown>;
  try { body = await request.json(); } catch { return json({ code: "invalid_request" }, 400); }
  const roomId = String(body.room_id ?? "");
  const role = String(body.role ?? "");
  const proof = String(body.room_proof ?? "");
  const source = String(body.source_language ?? "");
  const target = String(body.target_language ?? "");
  const proofBytes = decodeRoomProof(proof);
  if (!/^WAVE[0-9]{4}$/.test(roomId) || !["host", "receiver"].includes(role) ||
      !proofBytes || ![16, 32].includes(proofBytes.length) ||
      !["ta", "en"].includes(source) ||
      !["ta", "en"].includes(target) || source === target) {
    return json({ code: "invalid_request" }, 400);
  }

  const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });
  const proofHash = await sha256(proof);
  const { data: existing, error: roomReadError } = await admin
    .from("translation_rooms").select("room_id,owner_user_id,proof_hash,status,expires_at")
    .eq("room_id", roomId).maybeSingle();
  if (roomReadError) return json({ code: "backend_unavailable" }, 503);
  if (!existing) {
    if (role !== "host") return json({ code: "room_forbidden" }, 403);
    const { error } = await admin.from("translation_rooms").insert({
      room_id: roomId, owner_user_id: userData.user.id, proof_hash: proofHash,
    });
    if (error) return json({ code: "room_conflict" }, 409);
  } else {
    const expired = Date.parse(existing.expires_at) <= Date.now();
    const roleMismatch = role === "host"
      ? existing.owner_user_id !== userData.user.id
      : existing.owner_user_id === userData.user.id;
    if (expired || existing.status !== "active" || roleMismatch || existing.proof_hash !== proofHash) {
      return json({ code: "room_forbidden" }, 403);
    }
  }

  const { error: membershipError } = await admin.from("room_memberships").upsert({
    room_id: roomId, user_id: userData.user.id, member_role: role,
  }, { onConflict: "room_id,user_id" });
  if (membershipError) return json({ code: "room_capacity_reached" }, 409);

  const oneHourAgo = new Date(Date.now() - 60 * 60 * 1000).toISOString();
  const { count, error: countError } = await admin.from("translation_sessions")
    .select("id", { count: "exact", head: true })
    .eq("user_id", userData.user.id).gte("issued_at", oneHourAgo);
  if (countError) return json({ code: "backend_unavailable" }, 503);
  // Allow normal stop/start and a small number of controlled reconnects while
  // still bounding abuse. The client now suppresses transient ICE retry storms.
  if ((count ?? 0) >= 12) return json({ code: "quota_exceeded" }, 429);

  const openaiKey = Deno.env.get("OPENAI_API_KEY") ?? "";
  const safetySalt = Deno.env.get("WAVE_SAFETY_SALT") ?? "";
  if (!openaiKey || safetySalt.length < 32) {
    return json({ code: "openai_not_configured" }, 503);
  }
  const safetyId = await sha256(`${safetySalt}:${userData.user.id}`);
  const upstream = await fetch(
    "https://api.openai.com/v1/realtime/translations/client_secrets",
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${openaiKey}`,
        "Content-Type": "application/json",
        "OpenAI-Safety-Identifier": safetyId,
      },
      body: JSON.stringify({
        session: {
          model: "gpt-realtime-translate",
          audio: {
            input: { transcription: { model: "gpt-realtime-whisper" } },
            output: { language: target },
          },
        },
      }),
    },
  );
  const upstreamBody = await upstream.json().catch(() => ({}));
  if (!upstream.ok || typeof upstreamBody?.value !== "string") {
    const code = upstream.status === 400
      ? "provider_request_rejected"
      : upstream.status === 401 || upstream.status === 403
      ? "provider_auth_failed"
      : upstream.status === 404
      ? "provider_model_unavailable"
      : upstream.status === 429
      ? "provider_quota_exceeded"
      : "provider_unavailable";
    return json({ code }, upstream.status === 429 ? 429 : 502);
  }

  const expiresAt = typeof upstreamBody.expires_at === "number"
    ? new Date(upstreamBody.expires_at * 1000).toISOString()
    : new Date(Date.now() + 15 * 60 * 1000).toISOString();
  await admin.from("translation_sessions").insert({
    room_id: roomId, user_id: userData.user.id,
    source_language: source, target_language: target, expires_at: expiresAt,
  });
  return json({
    client_secret: upstreamBody.value,
    expires_at: upstreamBody.expires_at,
    model: "gpt-realtime-translate",
  });
});
