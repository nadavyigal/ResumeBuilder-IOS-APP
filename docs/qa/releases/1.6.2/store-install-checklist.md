# 1.6.2 (41) store install checklist

Build 1.6.2 (41) is live on the App Store since 2026-11-26. It is build 40's code (commit `6d38d59`) with one change: the Supabase key is the `sb_publishable_` key. It fixes the 2026-11-25 outage, when build 40 got 401 on every call after the legacy keys were disabled.

Run this on a real iPhone, installed from the App Store, not TestFlight or Xcode.

## Before you start

- Delete any older Resumely build from the phone.
- Have one test email account you are happy to delete at the end.
- Sign in with Apple is switched off in this build (`isAppleSignInEnabled = false` in `Core/API/BackendConfig.swift`). The sign-in screen should show email only. If an Apple button appears, stop and report it.

## Steps

| # | Step | Expected | Result |
|---|------|----------|--------|
| 1 | Install Resumely from the App Store. In Settings > General > iPhone Storage > Resumely, check the version. | 1.6.2 | |
| 2 | Open the app. Look at the sign-in screen. | Email sign-in only. No Apple button. | |
| 3 | Sign in with email (your real account). | Home loads. No "Unauthorized" (HE: "לא מורשה") banner. | |
| 4 | Force quit the app (swipe it away). Wait at least 1 hour. Reopen with Wi-Fi or mobile data on. Note the time. | Still signed in, Home loads. This alone does not prove the refresh: the app keeps the saved session if a refresh fails on the network. Pass only when the Supabase logs below show a `200` refresh-token request for build 41 at that time. | |
| 5 | Run one Match Score: pick a CV, add a job link (for example the Indeed link that failed on 2026-11-25), tap check. | A Match Score appears. No 401 or "Unauthorized". | |
| 6 | Export one PDF ("Download PDF", HE: "הורד PDF"). | The PDF saves, or the paywall shows if you have no downloads left. Both are a pass; an error is a fail. | |
| 7 | Sign out ("Sign Out", HE: "התנתק"). Sign in with the test email account. | Sign-in works. | |
| 8 | Me ("אזור אישי") > "Delete Account" ("מחק חשבון") on the test account. Confirm. | The app returns to the signed-out state. Signing in again with that email fails. | |

Any step that shows "Unauthorized" or "לא מורשה" is a fail. Note the time (Israel time) so the logs below can be matched.

## Confirm in Supabase that build 41 uses the new key

The legacy keys are disabled, so any successful auth call from build 41 proves it sends the `sb_publishable_` key. Supabase does not show the key value in the logs, and it should not.

1. Supabase dashboard > project `brtdyamysfmctrhuankn` > Logs > Logs Explorer.
2. Set the time range to cover your test run (API logs are kept for a limited time).
3. Run:

```sql
select timestamp, event_message
from logs
where source = 'edge_logs'
  and event_message like '%ResumeBuilder%20IOS%20APP/41%'
order by timestamp desc
limit 50
```

4. Pass: rows like `POST | 200 | .../auth/v1/token?grant_type=refresh_token | ResumeBuilder%20IOS%20APP/41 ...`.
5. For step 4, find the `POST | 200 | .../auth/v1/token?grant_type=refresh_token` row for build 41 at the time you reopened the app. No such row means step 4 fails.
6. Check for 401s across the whole test window with a separate query, with no row limit, so a 401 cannot be hidden behind newer rows:

```sql
select timestamp, event_message
from logs
where source = 'edge_logs'
  and event_message like '%ResumeBuilder%20IOS%20APP/41%'
  and event_message like '% | 401 | %'
order by timestamp desc
```

7. Fail: any row from that query. The response body would read "Legacy API keys are disabled".

Recorded so far: 2026-11-26 11:46 UTC, `POST | 200 | /auth/v1/token?grant_type=refresh_token | ResumeBuilder%20IOS%20APP/41`.

To check that `delete_account` worked in step 8, use the same Logs Explorer with source `function_edge_logs` and look for a 200 on `delete_account` at the time of step 8.

## Result

| Date | Tester | iPhone / iOS | Pass or fail | Notes |
|------|--------|--------------|--------------|-------|
| | | | | |
