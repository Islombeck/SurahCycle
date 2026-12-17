# SurahCycle engineering handoff

## Active task — Hostinger migration preparation, 2026-12-17

The owner authorised completing migration preparation and fixes, but requires
**separate explicit consent before switching the working application**. No
silence, completed test run, forgotten chat or prepared branch is that consent.

Preparation branch: `preparation/hostinger-2026-12-17`.
Base commit: `0e40dc161de545b6f62cddfbbb08b3b8f764ce50`.
Read `docs/HOSTINGER_MIGRATION.md` before continuing this task. Detailed personal
and historical operational notes have been retained in a private handoff for the
owner; they are intentionally omitted from this public engineering document.

## Invariants

- Keep the existing Cloud endpoint/project defaults until a reviewed cutover.
- Preserve application ID `dev.murajaah.murajaah`, Dart package `murajaah`,
  database identifiers and schema v11. Do not uninstall the owner's application.
- Authentication establishes identity; sync activation remains an explicit
  local backup, preview and merge decision.
- Preserve user IDs, all journal versions, original timestamps, permissions,
  queued work and tombstones. Email equality does not establish identity.
- Do not expose private staging services, secrets, snapshots or personal data.
- Do not merge to the production branch, change DNS, publish a migration build,
  delete Cloud data or change a paid plan as part of preparation.

## Evidence boundaries

The owner’s historical migration report, current provider/account status and
server-access observations are held in a private preparation report. Earlier
copy results must not be presented as a current snapshot, proof of retained
Google login, or a verified public API endpoint. Real source/destination data
and live account/server acceptance remain unverified by this repository’s
offline tests. Obtain actual values from authorised private access.

## Implemented preparation

- Validate API endpoint and project together with mobile callback constraints.
  An optional `APPWRITE_EXPECTED_USER_ID` guards the retained migration account.
- Derive the Android OAuth callback from Flutter's actual `dart-defines`,
  including define-file values. Keep the default Cloud build unchanged.
- Share one SDK client and cookie jar between Account and TablesDB. Coordinate
  identity changes and transport requests with a common session guard.
- Reject a wrong account after login/linking and offer explicit sign-out
  recovery. Refuse stale identity controls after an account refresh error.
- Scope destination queue, cursor, activation, inbox and scan watermark by
  endpoint/project and user. Preserve the original Cloud transport keys.
- Copy old pending work only after backup and an explicit migration merge.
  Preserve its IDs and hard-delete tombstones, leave the source queue intact,
  and block on quarantined or foreign-owner events.
- Preserve a newer destination event when an old Cloud event is copied again.
  The old-delete/newer-restore regression failed before this correction and
  passed afterwards. Ordinary live enqueue policy is unchanged.
- Reject foreign-owner remote rows before advancing the pull cursor.
- Provide a GET-only Python snapshot/audit/compare/session verification tool.
  It checks complete stable captures and binds evidence to distinct backends.
- Provide an opt-in Flutter replay gate that uses real application decoders,
  routers and in-memory Drift storage. Missing real evidence remains pending.
- Add an isolated Android compilation workflow for the preparation branch. It
  builds the Cloud default and a synthetic `.invalid` endpoint override, then
  inspects the actual APK callback and application ID. It does not deploy,
  install, upload an APK, use production secrets or call a production backend.

The pinned Flutter Appwrite SDK remains 26.2.0. The official server 2.7.2 matrix
lists Flutter SDK 28.4.0; this is a compatibility check to perform, not proof of
an established incompatibility or permission for a blind dependency upgrade.
For the pinned Flutter iOS OAuth implementation, adding `CFBundleURLTypes` is
not required. A real Apple-device OAuth check remains a separate acceptance gate.

## Verification observed locally

- Full existing Flutter suite: **1,403 passed, 1 skipped, 0 failed**.
- Targeted auth/config/session/UI suite: **76 passed** (included above).
- Backend migration regression suite: **11 passed** (included above).
- Python migration utility: **51 passed**.
- Full `flutter analyze --no-pub`: **No issues found**.
- Replay-harness suite: **8 synthetic tests passed**, with the real-snapshot
  gate explicitly skipped. Its independent review reproduced and fixed a
  three-event equal-timestamp false pass. It now verifies every possible
  combination up to six complete journal orders per owner and refuses larger
  unresolved sets. This does not change production ordering or cursor logic.
- Real private snapshot replay, actual Google OAuth, live SDK/server
  compatibility and physical two-device acceptance have not been proved by
  these offline results. Native Android compilation was verified separately
  as recorded below.

## Native Android verification

[CI run 49965740477](https://github.com/Islombeck/SurahCycle/actions/runs/49965740477)
completed successfully for both configurations on commit
`ce52367b5d70749028223ff0daf969e938e7a9de`.

- The default Cloud and synthetic migration-override debug APKs both compiled.
- Both retain application ID `dev.murajaah.murajaah`.
- The callback matches the actual project in each build, including values
  supplied through `--dart-define-from-file`.
- AAPT2 independently decoded an explicitly empty `taskAffinity` on exactly
  `com.linusu.flutter_web_auth_2.CallbackActivity`.

Earlier runs compiled both APKs but failed the packaging checker because
`apkanalyzer` rendered the empty string as `@string/0x20`. The final checker
resolves the actual attribute using installed Android Build Tools and requires
the decoded empty string. It does not accept arbitrary references, absent
attributes, nulls or named affinities. No application code or endpoint changed
during those checker corrections.

This is compilation/packaging evidence, not a successful Google round trip,
a signed release, an installed update or live API acceptance. The workflow does
not deploy, upload APKs, use production secrets or call production backends.
Subsequent documentation-only checkpoints do not change this tested code.

## Exact continuation

Python audit/compare and real-client replay are separate required gates;
neither replaces the other. Preserve actual results and explicitly skipped gates.

1. Obtain authenticated shell access to the existing VPS and inspect its real
   private Appwrite installation without altering unrelated hosted services.
2. Restore authorised access to the source if required for the final delta,
   without changing the plan or deleting data. Obtain fresh private
   source and destination captures; do not reuse the historical count as proof.
3. Verify retained user ID, Google subject and a current Google-created session
   on the destination. Use the session-verification command, not email matching.
4. Run the opt-in client replay on the verified destination snapshot, perform
   live API/two-device checks, and restore a current full backup in isolation.
5. Prepare the exact endpoint, configuration, commit/build, fresh counts/hashes,
   callback changes and return plan. Then ask the owner for cutover consent.

If access is unavailable, keep the remaining gates explicitly blocked. Do not
ask for approval to switch an unverified destination, and do not call the
migration complete. Production switching is **not authorised** at this point.
