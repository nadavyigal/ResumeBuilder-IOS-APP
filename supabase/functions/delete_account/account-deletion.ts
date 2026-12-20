// What account deletion removes, and what is kept on a schedule instead.
//
// Guest check (no account): résumé text and job text on anonymous_ats_scores
// live for 7 days, then the daily purge deletes rows that were never claimed
// (supabase/migrations/20261013105018_purge_expired_anonymous_ats_scores.sql).
//
// Account: résumé text, job text, optimizations and saved résumés stay until
// the user deletes the account. They are not expired on a timer, because the
// privacy policy keeps them for as long as the account is active. Deleting the
// account removes those rows and the files in the buckets below.

export const GUEST_CHECK_RETENTION_DAYS = 7;

/** Tables wiped by user id, children before the parents they point at. */
export const ACCOUNT_CONTENT_TABLES: Array<[table: string, column: string]> = [
  ["device_tokens", "user_id"],
  ["events", "user_id"],
  ["credit_transactions", "user_id"],
  ["agent_shadow_logs", "user_id"],
  ["anonymous_ats_scores", "user_id"],
  ["applications", "user_id"],
  ["expert_workflow_runs", "user_id"],
  ["application_expert_reports", "user_id"],
  ["chat_sessions", "user_id"],
  ["content_modifications", "user_id"],
  ["style_customization_history", "user_id"],
  ["ai_threads", "user_id"],
  ["ai_consent_records", "user_id"],
  ["design_assignments", "user_id"],
  ["resume_design_assignments", "user_id"],
  ["optimization_review_runs", "user_id"],
  ["saved_resumes", "user_id"],
  ["export_unlocks", "user_id"],
  ["optimizations", "user_id"],
  ["job_descriptions", "user_id"],
  ["resumes", "user_id"],
  ["conversations", "profile_id"],
  ["plans", "profile_id"],
  ["idempotency_keys", "profile_id"],
  ["profiles", "user_id"],
  ["profiles", "auth_user_id"],
];

export const ACCOUNT_FILE_BUCKETS = [
  { bucket: "resume-uploads", folder: (userId: string) => userId },
  { bucket: "resume-exports", folder: (userId: string) => userId },
  { bucket: "applications", folder: (userId: string) => `applications/${userId}` },
] as const;

export function storageObjectPath(folder: string, name: string): string {
  return `${folder}/${name}`;
}

/** Supabase storage lists a folder with a null id. */
export function isStorageFolder(entry: { id: string | null }): boolean {
  return entry.id == null;
}

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function jsonResponse(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

type Result = { error: { message: string; code?: string } | null };
type Entry = { name: string; id: string | null };

interface AccountServices {
  bucket(name: string): {
    list(folder: string, options: { limit: number; offset: number }): Promise<Result & { data: Entry[] | null }>;
    remove(paths: string[]): Promise<Result>;
  };
  wipe(table: string, column: string, id: string): PromiseLike<Result>;
  deleteUser(id: string): Promise<Result>;
}

type Bucket = ReturnType<AccountServices["bucket"]>;
const batchSize = 100;

async function listPage(bucket: Bucket, folder: string, offset: number): Promise<Entry[]> {
  const { data, error } = await bucket.list(folder, { limit: batchSize, offset });
  if (error || !Array.isArray(data)) throw new Error("Storage listing failed");
  return data;
}

function isPathComponent(value: string): boolean {
  return typeof value === "string" && value.length > 0 && value !== "." && value !== ".." && !/[\\/]/.test(value);
}

async function removeTree(bucket: Bucket, root: string) {
  const folders = [root];
  const paths: string[] = [];
  // Finish paging before mutating the listing. No depth cutoff can skip a subtree.
  while (folders.length) {
    const folder = folders.pop()!;
    let offset = 0;
    for (;;) {
      const page = await listPage(bucket, folder, offset);
      for (const entry of page) {
        if (!isPathComponent(entry.name)) {
          throw new Error("Invalid storage path component");
        }
        const path = storageObjectPath(folder, entry.name);
        if (isStorageFolder(entry)) folders.push(path);
        else paths.push(path);
      }
      if (page.length < batchSize) break;
      offset += page.length;
    }
  }
  for (let start = 0; start < paths.length; start += batchSize) {
    const { error } = await bucket.remove(paths.slice(start, start + batchSize));
    if (error) throw new Error("Storage removal failed");
  }
}

export async function deleteAuthenticatedAccount(userId: string, services: AccountServices): Promise<Response> {
  if (!isPathComponent(userId)) {
    return jsonResponse(401, { error: "Invalid account identity" });
  }
  try {
    const roots = ACCOUNT_FILE_BUCKETS.map(({ bucket, folder }) => ({
      bucket: services.bucket(bucket), root: folder(userId),
    }));
    for (const { bucket, root } of roots) await removeTree(bucket, root);
    // A successful remove response alone does not prove every object was removed.
    for (const { bucket, root } of roots) {
      if ((await listPage(bucket, root, 0)).length) throw new Error("Storage cleanup incomplete");
    }
  } catch {
    console.error("[delete_account] file removal failed");
    return jsonResponse(500, { error: "Some account files could not be deleted. Please try again." });
  }

  const failures: string[] = [];
  for (const [table, column] of ACCOUNT_CONTENT_TABLES) {
    const { error } = await services.wipe(table, column, userId);
    // Ignore "relation does not exist" so schema drift never blocks the rest.
    if (error && error.code !== "42P01") {
      failures.push(`${table}.${column}: ${error.message}`);
    }
  }

  if (failures.length > 0) {
    console.error("[delete_account] partial failure", { userId, failures });
    return jsonResponse(500, {
      error: "Some account data could not be deleted. Please try again.",
    });
  }

  const { error: deleteUserError } = await services.deleteUser(userId);
  if (deleteUserError) {
    console.error("[delete_account] auth user deletion failed", deleteUserError);
    return jsonResponse(500, { error: "Account data was removed but the account could not be deleted. Please try again." });
  }

  console.log("[delete_account] account deleted", { userId });
  return jsonResponse(200, { success: true });
}
