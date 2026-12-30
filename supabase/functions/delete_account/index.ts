import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { corsHeaders, deleteAuthenticatedAccount, jsonResponse } from "./account-deletion.ts";

// Account deletion endpoint required by App Store Guideline 5.1.1(v).
// Validates the caller's JWT, removes the user's uploaded files, removes the
// rows that hold the résumé and job text, then deletes the auth user.
// Guest checks without an account are not handled here; they expire after 7 days.

// The legacy SUPABASE_SERVICE_ROLE_KEY leaked and is being retired (2026-11-22).
// Supabase injects the new secret keys as a JSON object keyed by name.
function readSecretKey(): string | null {
  try {
    const keys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}");
    const key = keys?.default;
    return typeof key === "string" && key.length > 0 ? key : null;
  } catch {
    return null;
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse(405, { error: "Method not allowed" });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const secretKey = readSecretKey();
  if (!supabaseUrl || !secretKey) {
    return jsonResponse(500, { error: "Server configuration missing" });
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "");
  if (!token) {
    return jsonResponse(401, { error: "Missing access token" });
  }

  const admin = createClient(supabaseUrl, secretKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const { data: userData, error: userError } = await admin.auth.getUser(token);
  if (userError || !userData?.user) {
    return jsonResponse(401, { error: "Invalid or expired access token" });
  }
  const userId = userData.user.id;

  return deleteAuthenticatedAccount(userId, {
    bucket: (name) => admin.storage.from(name),
    wipe: (table, column, id) => admin.from(table).delete().eq(column, id),
    deleteUser: (id) => admin.auth.admin.deleteUser(id),
  });
});
