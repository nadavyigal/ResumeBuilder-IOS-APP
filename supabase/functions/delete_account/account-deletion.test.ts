// deno test supabase/functions/delete_account/account-deletion.test.ts
import assert from "node:assert/strict";
import { test } from "node:test";
import {
  ACCOUNT_CONTENT_TABLES,
  ACCOUNT_FILE_BUCKETS,
  GUEST_CHECK_RETENTION_DAYS,
  deleteAuthenticatedAccount,
  isStorageFolder,
  storageObjectPath,
} from "./account-deletion.ts";

function indexOf(table: string): number {
  return ACCOUNT_CONTENT_TABLES.findIndex(([name]) => name === table);
}

test("a guest check is kept for 7 days", () => {
  assert.equal(GUEST_CHECK_RETENTION_DAYS, 7);
});

test("deleting an account removes résumé text, job text and saved résumés", () => {
  for (const table of ["resumes", "job_descriptions", "optimizations", "saved_resumes", "anonymous_ats_scores", "ai_consent_records"]) {
    assert.ok(indexOf(table) >= 0, table);
  }
  assert.ok(indexOf("saved_resumes") < indexOf("optimizations"));
  assert.ok(indexOf("job_descriptions") > indexOf("optimizations"));
});

test("deleting an account removes the uploaded files, not only the rows", () => {
  const userId = "user-1";
  const folders = ACCOUNT_FILE_BUCKETS.map((location) => [location.bucket, location.folder(userId)]);
  assert.deepEqual(folders, [
    ["resume-uploads", "user-1"],
    ["resume-exports", "user-1"],
    ["applications", "applications/user-1"],
  ]);
  assert.equal(storageObjectPath("user-1", "resume.pdf"), "user-1/resume.pdf");
  assert.equal(isStorageFolder({ id: null }), true);
  assert.equal(isStorageFolder({ id: "file-1" }), false);
});

const deepPath = "user-1/a/b/c/d/e/resume.pdf";

function fixture(fault?: "list" | "remove" | "partial" | "throw" | "invalid") {
  const files = new Map([
    ["resume-uploads", new Set([deepPath, "user-10/other.pdf"])],
    ["resume-exports", new Set(Array.from({ length: 101 }, (_, i) => `user-1/${i}.pdf`))],
    ["applications", new Set(["applications/user-1/cv.pdf", "applications/user-10/cv.pdf"])],
  ]);
  const buckets: string[] = [];
  const rows: string[] = [];
  const users: string[] = [];
  const run = (id = "user-1") => deleteAuthenticatedAccount(id, {
    bucket(name) {
      buckets.push(name);
      const objects = files.get(name)!;
      return {
        async list(folder, { limit, offset }) {
          if (fault === "list" && folder.endsWith("/e")) {
            return { data: null, error: { message: "list failed" } };
          }
          if (fault === "invalid") return { data: null, error: null };
          const data = [];
          for (const key of objects) {
            if (!key.startsWith(folder + "/")) continue;
            const parts = key.slice(folder.length + 1).split("/");
            data.push({ name: parts[0], id: parts.length > 1 ? null : key });
          }
          return { data: data.slice(offset, offset + limit), error: null };
        },
        async remove(paths) {
          if (fault === "throw") throw new Error("storage unavailable");
          if (fault === "remove") return { error: { message: "remove failed" } };
          for (const path of paths) {
            if (fault !== "partial" || path !== deepPath) objects.delete(path);
          }
          return { error: null };
        },
      };
    },
    async wipe(table, _column, id) {
      rows.push(`${table}/${id}`);
      return { error: null };
    },
    async deleteUser(id) {
      users.push(id);
      return { error: null };
    },
  });
  return { buckets, files, rows, users, run };
}

test("cleans deep and paginated files for only the authenticated account", async () => {
  const { files, rows, users, run } = fixture();
  assert.equal((await run()).status, 200);
  assert.deepEqual([...files.get("resume-uploads")!], ["user-10/other.pdf"]);
  assert.equal(files.get("resume-exports")!.size, 0);
  assert.deepEqual([...files.get("applications")!], ["applications/user-10/cv.pdf"]);
  assert.deepEqual(rows, ACCOUNT_CONTENT_TABLES.map(([table]) => `${table}/user-1`));
  assert.deepEqual(users, ["user-1"]);
});

for (const fault of ["list", "remove", "partial", "throw", "invalid"] as const) {
  test(`storage failure (${fault}) returns 500 before row or Auth deletion`, async () => {
    const { rows, users, run } = fixture(fault);
    const response = await run();
    assert.equal(response.status, 500);
    assert.match((await response.json()).error, /try again/i);
    assert.deepEqual(rows, []);
    assert.deepEqual(users, []);
  });
}

test("a missing or unsafe identity never lists or removes files", async () => {
  const { buckets, rows, users, files, run } = fixture();
  const before = structuredClone(files);
  for (const id of ["", "..", "user-1/../user-10"]) {
    assert.equal((await run(id)).status, 401);
  }
  assert.deepEqual(buckets, []);
  assert.deepEqual(files, before);
  assert.deepEqual(rows, []);
  assert.deepEqual(users, []);
});
