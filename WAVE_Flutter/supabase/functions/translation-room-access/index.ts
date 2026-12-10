// Optional gateway-mode cloud chat membership. No OpenAI keys or tokens are returned.
// Deploy separately after applying the supplied migrations and securing secrets.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.80.0";

const respond = (body: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": "no-store, max-age=0",
      "x-content-type-options": "nosniff",
      "referrer-policy": "no-referrer",
    },
  });
const MAX_BODY_BYTES = 32 * 1024;
const hex = (data: ArrayBuffer) => Array.from(new Uint8Array(data))
  .map((x) => x.toString(16).padStart(2, "0")).join("");
const sha256 = async (data: string) =>
  hex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(data)));
const validProof = (proof: string): boolean => {
  if (!/^[A-Za-z0-9_-]+$/.test(proof)) return false;
  try {
    const encoded = proof.replaceAll("-", "+").replaceAll("_", "/");
    const bytes = atob(encoded + "=".repeat((4 - encoded.length % 4) % 4));
    return bytes.length === 16 || bytes.length === 32;
  } catch {
    return false;
  }
};

Deno.serve(async (request) => {
  if (request.method !== "POST") return respond({ error: "method_not_allowed" }, 405);
  const contentType = request.headers.get("content-type")?.toLowerCase() ?? "";
  if (!contentType.startsWith("application/json"))
    return respond({ error: "json_required" }, 415);
  const declaredLength = Number(request.headers.get("content-length") ?? "0");
  if (!Number.isFinite(declaredLength) || declaredLength < 0 || declaredLength > MAX_BODY_BYTES)
    return respond({ error: "request_too_large" }, 413);
  const bearer = request.headers.get("authorization") ?? "";
  if (!bearer.startsWith("Bearer ")) return respond({ error: "unauthorized" }, 401);
  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!url || !anon || !service) return respond({ error: "not_configured" }, 503);
  const api = createClient(url, anon, {
    global: { headers: { Authorization: bearer } },
    auth: { persistSession: false },
  });
  const { data: identity, error: identityError } = await api.auth.getUser(bearer.slice(7));
  const user = identity?.user;
  if (identityError || !user || user.is_anonymous) {
    return respond({ error: "unauthorized" }, 401);
  }
  let body: Record<string, unknown>;
  try {
    const raw = await request.text();
    if (new TextEncoder().encode(raw).byteLength > MAX_BODY_BYTES)
      return respond({ error: "request_too_large" }, 413);
    const parsed: unknown = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed))
      return respond({ error: "invalid_request" }, 400);
    body = parsed as Record<string, unknown>;
  } catch { return respond({ error: "invalid_request" }, 400); }
  const room = String(body.room_id ?? "");
  const role = String(body.role ?? "");
  const proof = String(body.room_proof ?? "");
  const mode = String(body.room_mode ?? "conversation");
  const sourceLanguage = String(body.source_language ?? "ta");
  const targetLanguage = String(body.target_language ?? "en");
  const requestedCapacity = Number(body.max_participants ?? 2);
  const transport = String(body.transport ?? "wifi");
  const accessPolicy = String(body.access_policy ?? "invite_only");
  const action = String(body.action ?? "join");
  if (!/^WAVE[0-9]{4}$/.test(room) || !["host", "receiver"].includes(role) ||
      !validProof(proof) || !["conversation", "broadcast"].includes(mode) ||
      !["ta", "en", "si"].includes(sourceLanguage) ||
      !["ta", "en", "si"].includes(targetLanguage) ||
      !["bluetooth", "wifi", "hotspot"].includes(transport) ||
      !["invite_only", "approved_members"].includes(accessPolicy) ||
      !["join", "pending", "approve", "close", "renew", "leave", "host_offline", "heartbeat"].includes(action) ||
      !Number.isInteger(requestedCapacity) || requestedCapacity < 2 || requestedCapacity > 21)
    return respond({ error: "invalid_request" }, 400);
  const capacity = mode === "conversation" ? 2 : requestedCapacity;
  const admin = createClient(url, service, { auth: { persistSession: false } });
  const proofHash = await sha256(proof);
  const { data: existing, error: readError } = await admin
    .from("translation_rooms")
    .select("room_id,owner_user_id,proof_hash,status,expires_at,host_offline_until,max_participants,room_mode,source_language,access_policy")
    .eq("room_id", room).maybeSingle();
  if (readError) return respond({ error: "backend_unavailable" }, 503);
  if (existing) {
    const idempotentClose = action === "close" && existing.status === "closed";
    const hostOfflineUntil = existing.host_offline_until ? Date.parse(existing.host_offline_until) : 0;
    if (existing.proof_hash !== proofHash ||
        (existing.status !== "active" && !idempotentClose) ||
        (!idempotentClose && Date.parse(existing.expires_at) <= Date.now()) ||
        (role === "host" && existing.owner_user_id !== user.id) ||
        (role === "receiver" && existing.owner_user_id === user.id)) {
      return respond({ error: "room_forbidden" }, 403);
    }
    if (action === "join" && hostOfflineUntil > Date.now() && role === "receiver")
      return respond({ error: "host_temporarily_offline", rejoin_window_seconds: 30 }, 409);
    if (action === "join" && hostOfflineUntil > 0 && hostOfflineUntil <= Date.now()) {
      await admin.from("translation_rooms").update({
        status: "closed", ended_at: new Date().toISOString(), host_offline_until: null,
      }).eq("room_id", room).eq("owner_user_id", user.id).eq("status", "active");
      return respond({ error: "host_rejoin_window_expired" }, 409);
    }
  } else {
    if (role !== "host") return respond({ error: "room_not_ready" }, 409);
    const { error: createError } = await admin.from("translation_rooms").insert({
      room_id: room,
      owner_user_id: user.id,
      proof_hash: proofHash,
      max_participants: capacity,
      room_mode: mode,
      source_language: sourceLanguage,
      access_policy:accessPolicy,
      relay_transport: transport,
    });
    if (createError) return respond({ error: "room_create_failed" }, 409);
  }
  if (action === "leave" || action === "host_offline" || action === "heartbeat") {
    if (action === "leave" && role !== "receiver")
      return respond({ error: "receiver_only" }, 403);
    if (action === "host_offline" && role !== "host")
      return respond({ error: "host_only" }, 403);
    const { data: member, error: memberReadError } = await admin
      .from("room_memberships")
      .select("user_id,member_role")
      .eq("room_id", room)
      .eq("user_id", user.id)
      .maybeSingle();
    if (memberReadError) return respond({ error: "membership_unavailable" }, 503);
    if (!member || member.member_role !== role)
      return respond({ error: "membership_not_found" }, 403);
    const nextState = action === "leave" ? "disconnected" :
      action === "host_offline" ? "reconnecting" :
      String(body.connection_state ?? "reconnecting");
    if (!["disconnected", "online_direct", "reconnecting"].includes(nextState))
      return respond({ error: "invalid_connection_state" }, 400);
    if (action === "host_offline") {
      const until = new Date(Date.now() + 30_000).toISOString();
      const { error: offlineError } = await admin.from("translation_rooms")
        .update({ host_offline_until: until })
        .eq("room_id", room).eq("owner_user_id", user.id).eq("status", "active");
      if (offlineError) return respond({ error: "host_offline_window_failed" }, 503);
    }
    const { error: updateError } = await admin.from("room_memberships")
      .update({ connection_state: nextState, last_seen_at: new Date().toISOString() })
      .eq("room_id", room).eq("user_id", user.id).eq("member_role", role);
    if (updateError) {
      if (action === "host_offline") {
        await admin.from("translation_rooms").update({ host_offline_until: null })
          .eq("room_id", room).eq("owner_user_id", user.id).eq("status", "active");
      }
      return respond({ error: "membership_update_failed" }, 503);
    }
    return respond(action === "leave" ? { left: true } :
      action === "host_offline" ? { host_offline: true, rejoin_window_seconds: 30 } :
      { heartbeat: true, state: nextState });
  }
  if (action !== "join") {
    if (role !== "host" || !existing || existing.owner_user_id !== user.id)
      return respond({ error: "host_only" }, 403);
    if (action === "close") {
      const { error: stopError } = await admin.from("translation_rooms")
        .update({ status:"closed", ended_at:new Date().toISOString(), host_offline_until:null })
        .eq("room_id", room).eq("owner_user_id", user.id);
      if (stopError) return respond({error:"room_close_failed"},503);
      // The gateway has a short polling fallback, but this private callback
      // delivers room_ended to connected Receivers immediately when configured.
      const gatewayBase = Deno.env.get("WAVE_TRANSLATION_GATEWAY_ADMIN_URL") ?? "";
      const gatewaySecret = Deno.env.get("WAVE_TRANSLATION_GATEWAY_ADMIN_SECRET") ?? "";
      let gatewayNotified = false;
      try {
        const base = new URL(gatewayBase);
        if (base.protocol === "https:" && !base.username && !base.password && gatewaySecret.length >= 32) {
          const endpoint = new URL(`/internal/rooms/${room}/end`, base);
          const signal = AbortSignal.timeout(2500);
          const response = await fetch(endpoint, {
            method: "POST", signal,
            headers: { "x-wave-admin-secret": gatewaySecret },
          });
          gatewayNotified = response.ok;
        }
      } catch { /* DB closed state is authoritative; gateway poll is fallback. */ }
      return respond({closed:true, gateway_notified:gatewayNotified});
    }
    if (action === "renew") {
      // Host is still authenticated and proof-validated. Extend a live room's
      // expiry in short intervals; closed rooms cannot be resurrected.
      const expiry = new Date(Date.now() + 45 * 60 * 1000).toISOString();
      const { error } = await admin.from("translation_rooms")
        .update({ expires_at: expiry }).eq("room_id", room)
        .eq("owner_user_id", user.id).eq("status", "active");
      return error ? respond({error:"room_renew_failed"},503) : respond({renewed:true});
    }
    if (action === "pending") {
      const { data: pending, error } = await admin.from("room_memberships")
        .select("user_id").eq("room_id",room).eq("member_role","receiver").eq("approved",false).limit(20);
      return error ? respond({error:"backend_unavailable"},503) :
        respond({pending:(pending??[]).map((member)=>member.user_id)});
    }
    const targetUser=String(body.member_user_id??"");
    const allowed=body.approved===true;
    if(!/^[0-9a-f-]{36}$/i.test(targetUser))return respond({error:"invalid_member"},400);
    // Reject frees the pending slot. The Host must separately remove
    // already-approved members if intentional revocation is required.
    const { data: updated, error } = allowed
      ? await admin.from("room_memberships").update({approved:true})
          .eq("room_id",room).eq("user_id",targetUser)
          .eq("member_role","receiver").select("user_id")
      : await admin.from("room_memberships").delete()
          .eq("room_id",room).eq("user_id",targetUser)
          .eq("member_role","receiver").select("user_id");
    if(error || !updated || updated.length!==1)return respond({error:"approval_failed"},409);
    return respond({approved:allowed});
  }
  // Atomic capacity/role/approval via Postgres room-row lock; replaces
  // the non-transactional SELECT count -> INSERT race in the old Edge code.
  const { data: membership, error: joinError } = await admin.rpc(
    "wave_join_translation_member", {
      p_room: room, p_user: user.id, p_role: role,
      p_target: role === "host" ? (existing?.source_language ?? sourceLanguage) : targetLanguage,
    });
  if(joinError || !membership || typeof membership !== "object")
    return respond({error:"membership_service_unavailable"},503);
  const result = membership as Record<string, unknown>;
  if(result.error) {
    const code=String(result.error);
    return respond({error:code}, code === "room_full" ? 409 : 403);
  }
  if(!result.approved)return respond({error:"approval_pending"},202);
  if (role === "host" && existing?.host_offline_until) {
    const { error: resumeError } = await admin.from("translation_rooms")
      .update({ host_offline_until: null })
      .eq("room_id", room).eq("owner_user_id", user.id).eq("status", "active");
    if (resumeError) return respond({ error: "host_rejoin_finalize_failed" }, 503);
  }
  const roomCapacity = Number(result.max_participants ?? existing?.max_participants ?? capacity);

  return respond({ room_id: room, authorized: true,
    room_mode: existing?.room_mode ?? mode,
    source_language: existing?.source_language ?? sourceLanguage,
    max_participants: roomCapacity });
});
