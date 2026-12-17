"""Offline migration acceptance tests. No real server or user data is read."""

from __future__ import annotations

from contextlib import redirect_stdout
import copy
import importlib.util
import io
import json
import os
from pathlib import Path
import stat
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, urlsplit


MODULE_PATH = Path(__file__).resolve().parents[2] / "tool" / "hostinger_migration.py"
SPEC = importlib.util.spec_from_file_location("hostinger_migration", MODULE_PATH)
assert SPEC and SPEC.loader
migration = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(migration)

WHEN = "2020-01-01T12:00:00.000Z"
OWNER = "original-user"
PRIVATE_EMAIL = "private-person@example.invalid"
PRIVATE_SUBJECT = "private-google-subject"
PRIVATE_PAYLOAD = "private-prayer-history"
API_SECRET = "test-only-server-key-do-not-print"
PROVIDER_SECRET = "test-only-google-access-token"
HASH_SECRET = "test-only-password-hash"


def fixture() -> dict:
    columns = []
    for key, (kind, required, size) in migration.EXPECTED_COLUMNS.items():
        column = {"key": key, "type": kind, "required": required,
                  "status": "available", "array": False, "error": "",
                  "$createdAt": WHEN, "$updatedAt": WHEN}
        if size is not None:
            column["size"] = size
        if kind == "enum":
            column["type"] = "string"
            column["format"] = "enum"
            column["elements"] = sorted(migration.ENTITY_TYPES if key == "entityType" else {"upsert", "delete"})
        columns.append(column)
    indexes = [
        {"key": key, "type": kind, "columns": fields, "status": "available",
         "error": "", "$createdAt": WHEN, "$updatedAt": WHEN}
        for key, (kind, fields) in migration.EXPECTED_INDEXES.items()
    ]
    rows = []
    for number in range(1, 6):
        rows.append({
            "$id": f"row-{number:03d}", "$createdAt": WHEN, "$updatedAt": WHEN,
            "$databaseId": "surahcycle", "$tableId": "sync_log",
            "$sequence": str(number),
            "$permissions": [f'{verb}("user:{OWNER}")' for verb in ("read", "update", "delete")],
            "userId": OWNER, "deviceId": "test-device", "entityType": "recitationEvent",
            "entityId": "same-entity-retain-all-versions", "operation": "delete" if number in (3, 5) else "upsert",
            "schemaVersion": 1, "createdAtUtc": WHEN, "updatedAtUtc": WHEN,
            "idempotencyKey": f"event-{number}",
            "payload": None if number in (3, 5) else json.dumps({
                "surahId": "surah-1", "prayerType": "fajr", "isQada": False,
                "createdAtUtc": WHEN, "localDate": "2020-01-01", "rakaatSpanCount": 1,
                "qadaOriginIsUnknown": False, "rotationSchemeId": "scheme-1",
                "coveredPartIds": ["part-1"], "private": PRIVATE_PAYLOAD, "version": number,
            }),
        })
    return {
        "table": {"$id": "sync_log", "databaseId": "surahcycle", "$createdAt": WHEN,
                  "$updatedAt": WHEN, "$permissions": ['create("users")'],
                  "name": "Sync log", "rowSecurity": True, "enabled": True,
                  "columns": [], "indexes": []},
        "columns": sorted(columns, key=lambda i: i["key"]),
        "indexes": sorted(indexes, key=lambda i: i["key"]),
        "users": [{"$id": OWNER, "$createdAt": WHEN, "$updatedAt": WHEN,
                   "name": "Private Person", "email": PRIVATE_EMAIL, "status": True,
                   "emailVerification": True, "phone": "", "phoneVerification": False,
                   "labels": [], "prefs": {}, "password": HASH_SECRET,
                   "hash": "argon2", "hashOptions": {"salt": "secret-salt"}}],
        "identities": [{"$id": "google-identity", "$createdAt": WHEN, "$updatedAt": WHEN,
                        "userId": OWNER, "provider": "google", "providerUid": PRIVATE_SUBJECT,
                        "providerEmail": PRIVATE_EMAIL, "providerAccessToken": PROVIDER_SECRET,
                        "providerRefreshToken": "private-refresh", "providerIdToken": "private-jwt",
                        "providerAccessTokenExpiry": WHEN}],
        "rows": rows,
        "session": {"$id": "session-private", "userId": OWNER, "provider": "google",
                    "providerUid": PRIVATE_SUBJECT, "current": True,
                    "providerAccessToken": PROVIDER_SECRET},
    }


class FakeAppwrite:
    endpoint = "https://staging.example.invalid/v1"
    project_id = "test-project"

    def __init__(self, data=None, hook=None, *, destination=False):
        self.data = data or fixture()
        self.requests = []
        self.hook = hook
        if destination:
            self.endpoint = "https://destination.example.invalid/v1"

    def get(self, path, queries=None):
        self.requests.append((path, queries))
        if self.hook:
            changed = self.hook(self, path, queries)
            if changed is not None:
                return copy.deepcopy(changed)
        if path == "/tablesdb/surahcycle/tables/sync_log":
            return copy.deepcopy(self.data["table"])
        if path == "/account":
            return copy.deepcopy(self.data["users"][0])
        if path == "/account/sessions/current":
            return copy.deepcopy(self.data["session"])
        label = path.split("/")[-1]
        if label not in migration.DATA_LISTS:
            raise AssertionError("Unknown test API path")
        parsed = {item["method"]: item for item in map(json.loads, queries)}
        key = "key" if label in ("columns", "indexes") else "$id"
        assert parsed["orderAsc"]["attribute"] == key
        items = sorted(copy.deepcopy(self.data[label]), key=lambda i: i[key])
        limit = parsed["limit"]["values"][0]
        offset = parsed.get("offset", {"values": [0]})["values"][0]
        if "cursorAfter" in parsed:
            cursor = parsed["cursorAfter"]["values"][0]
            positions = [i for i, item in enumerate(items) if item[key] == cursor]
            if not positions:
                raise migration.MigrationError("TEST_UNKNOWN_CURSOR")
            offset = positions[0] + 1
        return {"total": len(items), label: items[offset:offset + limit]}


def capture(data=None, *, destination=False, **kwargs):
    return migration.capture_snapshot(FakeAppwrite(data, destination=destination), page_size=2, **kwargs)


def reseal(snapshot):
    """Simulate internally consistent on-disk edits for structural attack tests."""
    for name in migration.DATA_LISTS:
        for evidence in snapshot["completeness"]["passes"]:
            evidence[name]["total"] = len(snapshot["data"][name])
            evidence[name]["items"] = len(snapshot["data"][name])
            evidence[name]["sha256"] = migration.digest(snapshot["data"][name])
    snapshot["counts"] = migration.counts(snapshot["data"])
    snapshot.pop("sha256", None)
    snapshot["sha256"] = migration.digest(snapshot)
    return snapshot


class SnapshotTests(unittest.TestCase):
    def test_full_pagination_keeps_all_versions_tombstones_and_timestamps(self):
        client = FakeAppwrite()
        snapshot = migration.capture_snapshot(client, page_size=2)
        self.assertEqual(snapshot["counts"]["rows"], 5)
        self.assertEqual(snapshot["counts"]["tombstones"], 2)
        self.assertEqual(snapshot["data"]["rows"], client.data["rows"])
        self.assertEqual(migration.audit(snapshot), {})
        self.assertNotIn("historicalBaseline", snapshot)
        self.assertFalse(snapshot["completeness"]["atomic"])
        for evidence in snapshot["completeness"]["passes"]:
            self.assertEqual(evidence["rows"]["pages"], 4)
            self.assertEqual(evidence["columns"]["pages"], 6)
            self.assertTrue(evidence["rows"]["terminalEmptyPage"])
        row_calls = [call for call in client.requests if call[0].endswith("/rows")]
        self.assertEqual(len(row_calls), 8)

    def test_passwords_and_all_provider_token_types_are_excluded(self):
        snapshot = capture()
        serialized = migration.canonical(snapshot).decode()
        for sensitive in (HASH_SECRET, PROVIDER_SECRET, "private-refresh", "private-jwt", "secret-salt"):
            self.assertNotIn(sensitive, serialized)
        self.assertIn(PRIVATE_EMAIL, serialized)  # Kept only inside private evidence.
        self.assertIn(PRIVATE_SUBJECT, serialized)
        self.assertEqual(snapshot["data"]["users"][0]["$id"], OWNER)

    def test_duplicate_cursor_page_rejected(self):
        def hook(client, path, queries):
            if path.endswith("/rows") and any(json.loads(q)["method"] == "cursorAfter" for q in queries):
                return {"total": 5, "rows": [client.data["rows"][0]]}
        with self.assertRaisesRegex(migration.MigrationError, "DUPLICATE_RESOURCE_ID"):
            migration.capture_snapshot(FakeAppwrite(hook=hook), page_size=2)

    def test_non_monotonic_order_rejected(self):
        def hook(client, path, queries):
            if path.endswith("/rows"):
                return {"total": 5, "rows": list(reversed(client.data["rows"][:2]))}
        with self.assertRaisesRegex(migration.MigrationError, "NON_MONOTONIC_PAGE_ORDER"):
            migration.capture_snapshot(FakeAppwrite(hook=hook), page_size=2)

    def test_early_empty_page_cannot_claim_complete(self):
        def hook(client, path, queries):
            if path.endswith("/rows") and len(queries) == 3:
                return {"total": 5, "rows": []}
        with self.assertRaisesRegex(migration.MigrationError, "INCOMPLETE_SCAN"):
            migration.capture_snapshot(FakeAppwrite(hook=hook), page_size=2)

    def test_total_change_rejected(self):
        def hook(client, path, queries):
            if path.endswith("/rows") and len(queries) == 3:
                return {"total": 6, "rows": client.data["rows"][2:4]}
        with self.assertRaisesRegex(migration.MigrationError, "TOTAL_CHANGED_DURING_SCAN"):
            migration.capture_snapshot(FakeAppwrite(hook=hook), page_size=2)

    def test_mutation_without_count_change_between_full_passes_rejected(self):
        state = {"row_starts": 0}
        def hook(client, path, queries):
            if path.endswith("/rows") and len(queries) == 2:
                state["row_starts"] += 1
                if state["row_starts"] == 2:
                    client.data["rows"][0]["payload"] = '{"changed":true}'
        with self.assertRaisesRegex(migration.MigrationError, "DATA_CHANGED_BETWEEN_SCANS"):
            migration.capture_snapshot(FakeAppwrite(hook=hook), page_size=2)

    def test_invalid_limits_and_server_ignored_limit_rejected(self):
        with self.assertRaisesRegex(migration.MigrationError, "SCAN_LIMIT_EXCEEDED"):
            capture(max_items=3)
        with self.assertRaisesRegex(migration.MigrationError, "INVALID_SCAN_LIMIT"):
            migration.capture_snapshot(FakeAppwrite(), page_size=101)
        def hook(client, path, queries):
            if path.endswith("/rows"):
                return {"total": 5, "rows": client.data["rows"][:3]}
        with self.assertRaisesRegex(migration.MigrationError, "PAGE_LIMIT_IGNORED"):
            migration.capture_snapshot(FakeAppwrite(hook=hook), page_size=2)

    def test_invalid_server_dates_and_wrong_table_fail_closed(self):
        data = fixture()
        data["rows"][0]["$createdAt"] = "2020-01-01T12:00:00"  # Missing timezone.
        with self.assertRaisesRegex(migration.MigrationError, "INVALID_TIMESTAMP"):
            capture(data)
        data = fixture()
        data["rows"][0]["$tableId"] = "other-table"
        with self.assertRaisesRegex(migration.MigrationError, "ROW_TABLE_IDENTITY_MISMATCH"):
            capture(data)

    def test_table_permissions_changed_mid_scan_rejected(self):
        state = {"calls": 0}
        def hook(client, path, queries):
            if path.endswith("/sync_log"):
                state["calls"] += 1
                if state["calls"] == 2:
                    client.data["table"]["rowSecurity"] = False
        with self.assertRaisesRegex(migration.MigrationError, "TABLE_CHANGED_DURING_SCAN"):
            migration.capture_snapshot(FakeAppwrite(hook=hook), page_size=2)


class IntegrityTests(unittest.TestCase):
    def test_content_hash_rejects_payload_corruption(self):
        snapshot = capture()
        snapshot["data"]["rows"][0]["payload"] = "corrupted"
        with self.assertRaisesRegex(migration.MigrationError, "SNAPSHOT_HASH_MISMATCH"):
            migration.validate_snapshot(snapshot)

    def test_valid_outer_hash_does_not_override_incomplete_manifest(self):
        snapshot = capture()
        snapshot["completeness"]["passes"][0]["rows"]["terminalEmptyPage"] = False
        reseal(snapshot)
        with self.assertRaisesRegex(migration.MigrationError, "INCOMPLETE_OR_CORRUPT_SNAPSHOT"):
            migration.validate_snapshot(snapshot)

    def test_forged_counts_rejected(self):
        snapshot = capture()
        snapshot["data"]["rows"].pop()
        snapshot.pop("sha256")
        snapshot["sha256"] = migration.digest(snapshot)
        with self.assertRaisesRegex(migration.MigrationError, "INCOMPLETE_OR_CORRUPT_SNAPSHOT"):
            migration.validate_snapshot(snapshot)

    def test_duplicate_ids_rejected_even_with_resealed_hashes(self):
        snapshot = capture()
        snapshot["data"]["rows"].insert(1, copy.deepcopy(snapshot["data"]["rows"][0]))
        reseal(snapshot)
        with self.assertRaisesRegex(migration.MigrationError, "DUPLICATE_RESOURCE_ID"):
            migration.validate_snapshot(snapshot)

    def test_password_fields_not_allowed_in_snapshot(self):
        snapshot = capture()
        snapshot["data"]["users"][0]["password"] = HASH_SECRET
        reseal(snapshot)
        with self.assertRaisesRegex(migration.MigrationError, "SECRET_OR_UNKNOWN_ACCOUNT_FIELD"):
            migration.validate_snapshot(snapshot)

    def test_ambiguous_json_and_non_finite_numbers_rejected(self):
        for value, expected in [(b'{"x":1,"x":2}', "DUPLICATE_JSON_KEY"),
                                (b'{"x":NaN}', "INVALID_JSON_NUMBER"),
                                (b'{"unfinished":', "INVALID_JSON")]:
            with self.subTest(value=value), self.assertRaisesRegex(migration.MigrationError, expected):
                migration.parse_json(value)


class AuditAndCompareTests(unittest.TestCase):
    def test_identical_snapshots_equivalent_without_cutover_authorization(self):
        plan = migration.compare(capture(), capture(destination=True))
        self.assertTrue(plan["equivalent"])
        self.assertFalse(plan["productionSwitchAuthorized"])
        self.assertFalse(plan["verification"]["migrationReady"])
        self.assertFalse(plan["verification"]["clientReplayVerified"])
        self.assertEqual(plan["verification"]["clientConsumability"], "pending-actual-client-replay")
        self.assertNotEqual(plan["sourceBinding"]["sha256"], plan["destinationBinding"]["sha256"])
        self.assertFalse(plan["policy"]["deleteExtraDestinationRows"])
        self.assertFalse(plan["policy"]["autoLinkUsersByEmail"])

    def test_self_comparison_and_same_backend_second_snapshot_are_rejected(self):
        source = capture()
        for destination in (source, capture()):
            with self.assertRaisesRegex(migration.MigrationError, "SOURCE_AND_DESTINATION_ARE_SAME_BACKEND"):
                migration.compare(source, destination)

    def test_backend_binding_normalizes_host_port_and_trailing_slash(self):
        source = capture()
        destination = capture()
        destination["capture"]["endpoint"] = "https://STAGING.EXAMPLE.INVALID:443/v1/"
        reseal(destination)
        with self.assertRaisesRegex(migration.MigrationError, "SOURCE_AND_DESTINATION_ARE_SAME_BACKEND"):
            migration.compare(source, destination)
        destination["capture"]["projectId"] = "separate-destination-project"
        reseal(destination)
        self.assertTrue(migration.compare(source, destination)["equivalent"])

    def test_future_payload_version_and_unrouted_projection_never_look_equivalent(self):
        for mutation, issue in (({"schemaVersion": 999}, "unsupportedPayloadSchemaVersion"),
                                ({"entityType": "rotationState"}, "unsupportedProjectionEntity")):
            with self.subTest(issue=issue):
                data = fixture()
                data["rows"][0].update(mutation)
                source = capture(data)
                self.assertEqual(migration.audit(source)[issue], 1)
                self.assertFalse(migration.compare(source, capture(data, destination=True))["equivalent"])

    def test_required_payload_shapes_fail_for_empty_and_wrong_types(self):
        for entity_type in migration.PAYLOAD_SHAPES:
            with self.subTest(entity_type=entity_type):
                self.assertFalse(migration.payload_shape_valid(entity_type, {}))
        data = fixture()
        data["rows"][0]["payload"] = "{}"
        payload = json.loads(data["rows"][1]["payload"])
        payload["isQada"] = "false"  # A string must not become a religious fact.
        data["rows"][1]["payload"] = json.dumps(payload)
        snapshot = capture(data)
        self.assertEqual(migration.audit(snapshot)["invalidRequiredPayloadShape"], 2)

    def test_projection_tombstone_is_also_unhandled_and_replay_stays_pending(self):
        data = fixture()
        data["rows"][2]["entityType"] = "rotationState"
        snapshot = capture(data)
        self.assertEqual(migration.audit(snapshot)["unsupportedProjectionEntity"], 1)
        self.assertFalse(snapshot["verification"]["clientReplayVerified"])
        self.assertFalse(snapshot["verification"]["migrationReady"])

    def test_bounded_shape_check_does_not_claim_domain_or_dependency_replay(self):
        payload = json.loads(fixture()["rows"][0]["payload"])
        payload["surahId"] = "nonexistent-prerequisite"
        self.assertTrue(migration.payload_shape_valid("recitationEvent", payload))
        self.assertEqual(migration.verification_scope()["clientConsumability"], "pending-actual-client-replay")
        version_source = (MODULE_PATH.parents[1] / "lib/core/sync/sync_envelope.dart").read_text()
        self.assertIn(f"const int kSyncPayloadSchemaVersion = {migration.CLIENT_PAYLOAD_SCHEMA_VERSION};", version_source)

    def test_two_empty_projects_cannot_look_ready_for_known_existing_history(self):
        data = fixture()
        data["rows"] = []
        source = capture(data)
        self.assertEqual(source["counts"]["rows"], 0)
        self.assertEqual(migration.audit(source)["noRows"], 1)
        self.assertFalse(migration.compare(source, capture(data, destination=True))["equivalent"])

    def test_omitted_tombstone_payload_is_reported_separately_from_null(self):
        data = fixture()
        del data["rows"][2]["payload"]
        plan = migration.compare(capture(), capture(data, destination=True))
        self.assertEqual(plan["summary"]["rows"]["differentPayload"], 1)

    def test_differences_separate_payload_acl_business_and_server_dates(self):
        source = capture()
        changed = fixture()
        changed["rows"][0]["payload"] = '{"different":"value"}'
        changed["rows"][1]["$permissions"] = ['read("any")']
        changed["rows"][2]["updatedAtUtc"] = "2026-11-26T12:00:00.000Z"
        changed["rows"][3]["$updatedAt"] = "2026-11-26T12:00:00.000Z"
        changed["rows"][4]["deviceId"] = "other-device"
        plan = migration.compare(source, capture(changed, destination=True))
        for category in ("differentPayload", "differentPermissions", "differentBusinessTimestamps",
                         "differentServerTimestamps", "differentEnvelope"):
            self.assertEqual(plan["summary"]["rows"][category], 1)
        self.assertFalse(plan["equivalent"])

    def test_missing_tombstones_and_extra_destination_rows_never_deleted(self):
        data = fixture()
        data["rows"].pop()
        extra = copy.deepcopy(data["rows"][0])
        extra["$id"] = "row-006"
        extra["idempotencyKey"] = "extra-event"
        data["rows"].append(extra)
        plan = migration.compare(capture(), capture(data, destination=True))
        self.assertEqual(plan["rows"]["missing"], ["row-005"])
        self.assertEqual(plan["rows"]["missingTombstones"], ["row-005"])
        self.assertEqual(plan["rows"]["extra"], ["row-006"])
        self.assertTrue(plan["policy"]["copyAllLogVersionsAndTombstones"])
        self.assertFalse(plan["policy"]["deleteExtraDestinationRows"])

    def test_acl_order_is_semantic_but_new_server_sequence_is_reported(self):
        data = fixture()
        data["rows"][0]["$permissions"].reverse()
        self.assertTrue(migration.compare(capture(), capture(data, destination=True))["equivalent"])
        data["rows"][0]["$sequence"] = "999"
        plan = migration.compare(capture(), capture(data, destination=True))
        self.assertEqual(plan["summary"]["rows"]["differentPermissions"], 0)
        self.assertEqual(plan["summary"]["rows"]["differentServerMetadata"], 1)

    def test_missing_google_identity_is_visible_despite_matching_email(self):
        data = fixture()
        data["identities"] = []
        plan = migration.compare(capture(), capture(data, destination=True))
        self.assertEqual(plan["summary"]["googleMappingDifferences"], 1)
        self.assertEqual(plan["summary"]["destinationAudit"]["noGoogleIdentity"], 1)
        self.assertFalse(plan["equivalent"])

    def test_google_subject_pointing_to_different_user_is_not_email_linked(self):
        data = fixture()
        new_user = copy.deepcopy(data["users"][0])
        new_user["$id"] = "other-user"
        data["users"].append(new_user)  # Same email deliberately insufficient.
        data["identities"][0]["userId"] = "other-user"
        plan = migration.compare(capture(), capture(data, destination=True))
        self.assertEqual(plan["summary"]["googleMappingDifferences"], 1)
        self.assertEqual(plan["providerMappings"][0]["sourceUserId"], OWNER)
        self.assertEqual(plan["providerMappings"][0]["destinationUserId"], "other-user")
        self.assertNotIn(PRIVATE_EMAIL, migration.canonical(plan).decode())
        self.assertNotIn(PRIVATE_SUBJECT, migration.canonical(plan).decode())

    def test_foreign_owner_broad_acl_and_duplicate_idempotency_are_detected(self):
        data = fixture()
        data["rows"][0]["userId"] = "absent-user"
        data["rows"][1]["$permissions"] = ['read("any")']
        data["rows"][3]["idempotencyKey"] = data["rows"][2]["idempotencyKey"]
        issues = migration.audit(capture(data))
        self.assertEqual(issues["rowOwnerMissing"], 1)
        self.assertEqual(issues["rowOwnerPermissionMismatch"], 2)
        self.assertEqual(issues["duplicateOwnerIdempotencyKey"], 1)

    def test_bad_payload_and_business_dates_do_not_silently_drop_rows(self):
        data = fixture()
        data["rows"][0]["payload"] = "invalid-json-with-private-history"
        data["rows"][1]["updatedAtUtc"] = "not-a-date"
        snapshot = capture(data)
        self.assertEqual(snapshot["counts"]["rows"], 5)
        issues = migration.audit(snapshot)
        self.assertEqual(issues["invalidPayload"], 1)
        self.assertEqual(issues["invalidBusinessTimestamp"], 1)

    def test_unready_schema_and_disabled_row_security_block_readiness(self):
        data = fixture()
        data["table"]["rowSecurity"] = False
        data["columns"][0]["status"] = "processing"
        data["indexes"][0]["columns"] = ["wrongColumn"]
        issues = migration.audit(capture(data))
        self.assertEqual(issues["rowSecurityDisabled"], 1)
        self.assertEqual(issues["schemaNotReady"], 1)
        self.assertEqual(issues["indexContractMismatch"], 1)


class FileAndCliTests(unittest.TestCase):
    def test_cli_cannot_compare_one_file_to_itself(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "source.json"
            plan = Path(directory) / "plan.json"
            migration.private_write(source, capture())
            output = io.StringIO()
            with redirect_stdout(output):
                result = migration.main(["compare", "--source", str(source), "--destination", str(source),
                                         "--plan-output", str(plan)])
            self.assertEqual(result, 2)
            self.assertFalse(plan.exists())
            self.assertEqual(json.loads(output.getvalue())["error"], "SOURCE_AND_DESTINATION_ARE_SAME_BACKEND")

    def test_private_atomic_write_no_overwrite_and_no_symlink(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "snapshot.json"
            snapshot = capture()
            migration.private_write(path, snapshot)
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
            self.assertEqual(migration.load_snapshot(path), snapshot)
            with self.assertRaisesRegex(migration.MigrationError, "OUTPUT_EXISTS"):
                migration.private_write(path, {"replacement": True})
            link = Path(directory) / "link.json"
            link.symlink_to(path)
            with self.assertRaisesRegex(migration.MigrationError, "PRIVATE_FILE_UNREADABLE"):
                migration.load_snapshot(link)
            with self.assertRaisesRegex(migration.MigrationError, "OUTPUT_EXISTS"):
                migration.private_write(link, {"replacement": True})
            self.assertEqual(migration.load_snapshot(path), snapshot)
            self.assertFalse(list(Path(directory).glob(".surahcycle-*")))

    def test_read_and_write_reject_permissive_files_or_directories(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "snapshot.json"
            migration.private_write(path, capture())
            path.chmod(0o644)
            with self.assertRaisesRegex(migration.MigrationError, "PRIVATE_FILE_REQUIRED"):
                migration.load_snapshot(path)
            os.chmod(directory, 0o755)
            with self.assertRaisesRegex(migration.MigrationError, "PRIVATE_DIRECTORY_REQUIRED"):
                migration.private_write(Path(directory) / "second.json", {})

    def test_key_only_from_env_or_private_file_not_arguments(self):
        with patch.dict(os.environ, {"TEST_MIGRATION_KEY": API_SECRET}, clear=False):
            self.assertEqual(migration.read_secret("TEST_MIGRATION_KEY", None), API_SECRET)
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "key"
            path.write_text(API_SECRET + "\n")
            path.chmod(0o600)
            self.assertEqual(migration.read_secret(None, str(path)), API_SECRET)
            path.chmod(0o644)
            with self.assertRaisesRegex(migration.MigrationError, "PRIVATE_FILE_REQUIRED"):
                migration.read_secret(None, str(path))
        with self.assertRaisesRegex(migration.MigrationError, "SECRET_MISSING_OR_INVALID"):
            migration.read_secret("TEST_MISSING_MIGRATION_KEY", None)

    def test_stdout_has_counts_hashes_and_no_private_values(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "source.json"
            destination = Path(directory) / "destination.json"
            plan = Path(directory) / "plan.json"
            migration.private_write(source, capture())
            changed = fixture()
            changed["rows"].pop()
            migration.private_write(destination, capture(changed, destination=True))
            output = io.StringIO()
            with redirect_stdout(output):
                self.assertEqual(migration.main(["audit", "--snapshot", str(source)]), 0)
                self.assertEqual(migration.main(["compare", "--source", str(source),
                                                "--destination", str(destination), "--plan-output", str(plan)]), 1)
            for secret in (OWNER, PRIVATE_EMAIL, PRIVATE_SUBJECT, PRIVATE_PAYLOAD,
                           API_SECRET, HASH_SECRET, PROVIDER_SECRET, "row-005", str(source)):
                self.assertNotIn(secret, output.getvalue())
            lines = [json.loads(line) for line in output.getvalue().splitlines()]
            self.assertEqual(lines[0]["counts"]["rows"], 5)
            self.assertEqual(lines[1]["summary"]["rows"]["missingTombstones"], 1)
            self.assertEqual(stat.S_IMODE(plan.stat().st_mode), 0o600)

    def test_failed_network_capture_never_creates_complete_file_or_prints_secret(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "source.json"
            output = io.StringIO()
            with patch.dict(os.environ, {"SURAHCYCLE_MIGRATION_KEY": API_SECRET}), \
                    patch.object(migration.ReadOnlyClient, "get", side_effect=migration.MigrationError("PROJECT_PAUSED")), \
                    redirect_stdout(output):
                result = migration.main(["snapshot", "--endpoint", FakeAppwrite.endpoint,
                                         "--project-id", FakeAppwrite.project_id, "--output", str(path)])
            self.assertEqual(result, 2)
            self.assertFalse(path.exists())
            self.assertEqual(json.loads(output.getvalue())["error"], "PROJECT_PAUSED")
            self.assertNotIn(API_SECRET, output.getvalue())


class FakeResponse:
    status = 200
    def __init__(self, value):
        self.raw = migration.canonical(value)
    def __enter__(self):
        return self
    def __exit__(self, *args):
        return False
    def read(self, limit):
        return self.raw[:limit]


class FakeOpener:
    def __init__(self, value=None, error=None):
        self.value = value if value is not None else {"total": 0, "users": []}
        self.error = error
        self.request = None
    def open(self, request, timeout):
        self.request = request
        if self.error:
            raise self.error
        return FakeResponse(self.value)


class NetworkSafetyTests(unittest.TestCase):
    def test_requests_are_get_query_encoded_key_only_in_header(self):
        opener = FakeOpener()
        client = migration.ReadOnlyClient(FakeAppwrite.endpoint, FakeAppwrite.project_id,
                                         API_SECRET, opener=opener)
        client.get("/users", [migration.query("limit", 2), migration.query("orderAsc", attribute="$id")])
        self.assertEqual(opener.request.method, "GET")
        self.assertIsNone(opener.request.data)
        self.assertNotIn(API_SECRET, opener.request.full_url)
        self.assertEqual(opener.request.get_header("X-appwrite-key"), API_SECRET)
        queries = parse_qs(urlsplit(opener.request.full_url).query)["queries[]"]
        self.assertEqual(json.loads(queries[0]), {"method": "limit", "values": [2]})

    def test_only_explicit_loopback_http_allowed(self):
        for value in ("http://staging.example.invalid/v1", "https://user:password@example.invalid/v1",
                      "https://example.invalid/v1?key=private", "https://example.invalid/v1#private",
                      "https://example.invalid/../v1", "https://example.invalid\\@bad/v1"):
            with self.subTest(value=value), self.assertRaises(migration.MigrationError):
                migration.normalized_endpoint(value, allow_loopback_http=True)
        with self.assertRaisesRegex(migration.MigrationError, "HTTPS_REQUIRED"):
            migration.normalized_endpoint("http://127.0.0.1:9999/v1")
        self.assertEqual(migration.normalized_endpoint("http://127.0.0.1:9999/v1", True),
                         "http://127.0.0.1:9999/v1")
        self.assertEqual(migration.normalized_endpoint("http://[::1]:9999/v1", True), "http://[::1]:9999/v1")

    def test_redirect_is_rejected_not_retried_with_credentials(self):
        with self.assertRaisesRegex(migration.MigrationError, "REDIRECT_REFUSED"):
            migration.NoRedirect().redirect_request(None, None, 302, "private-message", {},
                                                     "https://other.example.invalid/v1")

    def test_error_bodies_urls_and_provider_text_are_never_exposed(self):
        body = io.BytesIO(migration.canonical({"type": "project_paused", "message": API_SECRET + PRIVATE_EMAIL}))
        error = HTTPError("https://private.example.invalid/" + API_SECRET, 403, PRIVATE_EMAIL, {}, body)
        client = migration.ReadOnlyClient(FakeAppwrite.endpoint, FakeAppwrite.project_id, API_SECRET,
                                         opener=FakeOpener(error=error))
        with self.assertRaisesRegex(migration.MigrationError, "^PROJECT_PAUSED$"):
            client.get("/users")
        client = migration.ReadOnlyClient(FakeAppwrite.endpoint, FakeAppwrite.project_id, API_SECRET,
                                         opener=FakeOpener(error=URLError(API_SECRET)))
        with self.assertRaisesRegex(migration.MigrationError, "^NETWORK_OR_TLS_ERROR$"):
            client.get("/users")

    def test_auth_secret_reflected_in_response_is_not_snapshotted(self):
        client = migration.ReadOnlyClient(FakeAppwrite.endpoint, FakeAppwrite.project_id, API_SECRET,
                                         opener=FakeOpener({"unexpected": API_SECRET}))
        with self.assertRaisesRegex(migration.MigrationError, "RESPONSE_CONTAINS_AUTH_SECRET"):
            client.get("/users")


class SessionVerificationTests(unittest.TestCase):
    def test_existing_google_session_must_preserve_both_user_id_and_subject(self):
        client = FakeAppwrite(destination=True)
        result = migration.verify_session(client, OWNER, capture(), capture(destination=True))
        self.assertTrue(result["verified"])
        self.assertTrue(result["verifiedGoogleSession"])
        self.assertTrue(result["accountIdentityVerified"])
        self.assertIn(("/account/sessions/current", None), client.requests)
        self.assertFalse(result["productionSwitchAuthorized"])
        self.assertNotIn(PRIVATE_SUBJECT, migration.canonical(result).decode())
        self.assertNotIn(OWNER, migration.canonical(result).decode())

    def test_same_email_different_account_is_rejected(self):
        changed = fixture()
        changed["users"][0]["$id"] = "wrong-user"
        changed["identities"][0]["userId"] = "wrong-user"
        result = migration.verify_session(FakeAppwrite(changed, destination=True), OWNER,
                                          capture(), capture(destination=True))
        self.assertFalse(result["sameUserId"])
        self.assertFalse(result["identitiesOwnedByExpectedUser"])
        self.assertFalse(result["verified"])

    def test_google_subject_mismatch_or_missing_identity_is_rejected(self):
        changed = fixture()
        changed["identities"][0]["providerUid"] = "other-subject"
        self.assertFalse(migration.verify_session(FakeAppwrite(changed, destination=True), OWNER,
                                                 capture(), capture(destination=True))["verified"])
        changed["identities"] = []
        self.assertFalse(migration.verify_session(FakeAppwrite(changed, destination=True), OWNER,
                                                 capture(), capture(destination=True))["verified"])
        with self.assertRaisesRegex(migration.MigrationError, "SOURCE_GOOGLE_MAPPING_MISSING"):
            migration.verify_session(FakeAppwrite(destination=True), OWNER,
                                     capture(changed), capture(destination=True))

    def test_email_session_with_linked_google_identity_is_not_google_signin_proof(self):
        changed = fixture()
        changed["session"]["provider"] = "email"
        result = migration.verify_session(FakeAppwrite(changed, destination=True), OWNER,
                                          capture(), capture(destination=True))
        self.assertTrue(result["accountIdentityVerified"])
        self.assertFalse(result["sessionProviderIsGoogle"])
        self.assertFalse(result["verifiedGoogleSession"])
        self.assertFalse(result["verified"])

    def test_google_session_wrong_subject_owner_or_not_current_is_rejected(self):
        for field, value in (("providerUid", "wrong-subject"), ("userId", "wrong-user"), ("current", False)):
            with self.subTest(field=field):
                changed = fixture()
                changed["session"][field] = value
                result = migration.verify_session(FakeAppwrite(changed, destination=True), OWNER,
                                                  capture(), capture(destination=True))
                self.assertTrue(result["accountIdentityVerified"])
                self.assertFalse(result["verifiedGoogleSession"])

    def test_verification_must_be_bound_to_distinct_expected_destination(self):
        source = capture()
        client = FakeAppwrite()  # Accidentally points to Cloud/source.
        with self.assertRaisesRegex(migration.MigrationError, "SESSION_DESTINATION_BINDING_MISMATCH"):
            migration.verify_session(client, OWNER, source, capture(destination=True))
        self.assertEqual(client.requests, [])
        with self.assertRaisesRegex(migration.MigrationError, "SOURCE_AND_DESTINATION_ARE_SAME_BACKEND"):
            migration.verify_session(client, OWNER, source, source)

    def test_user_session_header_is_not_an_admin_key(self):
        opener = FakeOpener({"$id": OWNER})
        client = migration.ReadOnlyClient(FakeAppwrite.endpoint, FakeAppwrite.project_id, API_SECRET,
                                         session=True, opener=opener)
        client.get("/account")
        self.assertEqual(opener.request.get_header("X-appwrite-session"), API_SECRET)
        self.assertIsNone(opener.request.get_header("X-appwrite-key"))


if __name__ == "__main__":
    unittest.main()
