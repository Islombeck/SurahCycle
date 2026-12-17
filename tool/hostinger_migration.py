#!/usr/bin/env python3
"""Read-only SurahCycle migration evidence. Python 3.10+, standard library only.

No create/update/delete/restore/deploy operation exists in this program. A
snapshot is private comparison evidence, not a password/session or server
backup. See docs/HOSTINGER_MIGRATION.md before using it against real accounts.
"""

from __future__ import annotations

import argparse
from collections import Counter
from datetime import date, datetime, timezone
import hashlib
import hmac
import ipaddress
import json
import os
from pathlib import Path
import re
import ssl
import stat
import sys
import tempfile
from typing import Any, Callable
from urllib.error import HTTPError, URLError
from urllib.parse import quote, urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, HTTPSHandler, Request, build_opener


FORMAT = "surahcycle-read-only-snapshot"
VERSION = 1
CLIENT_PAYLOAD_SCHEMA_VERSION = 1  # lib/core/sync/sync_envelope.dart
MAX_RESPONSE = 32 * 1024 * 1024
MAX_SNAPSHOT = 512 * 1024 * 1024
RESOURCE_ID = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,35}$")
USER_FIELDS = frozenset({
    "$id", "$createdAt", "$updatedAt", "name", "email", "phone", "status",
    "emailVerification", "phoneVerification", "labels", "prefs", "registration",
    "mfa", "passwordUpdate",
})
IDENTITY_FIELDS = frozenset({
    "$id", "$createdAt", "$updatedAt", "userId", "provider", "providerUid",
    "providerEmail",
})
ENTITY_TYPES = {
    "recitationEvent", "learningState", "learningEvent", "recallAttempt",
    "rotationState", "rotationScheme", "rotationAdjustment", "masteredSurah",
    "prayerRoutineTemplate", "prayerSession", "appSetting",
}
BUSINESS_FIELDS = {
    "userId", "deviceId", "entityType", "entityId", "operation", "schemaVersion",
    "createdAtUtc", "updatedAtUtc", "idempotencyKey", "payload",
}
EXPECTED_COLUMNS = {
    "userId": ("string", True, 64), "deviceId": ("string", True, 64),
    "entityType": ("enum", True, None), "entityId": ("string", True, 64),
    "operation": ("enum", True, None), "schemaVersion": ("integer", True, None),
    "createdAtUtc": ("datetime", True, None),
    "updatedAtUtc": ("datetime", True, None),
    "idempotencyKey": ("string", True, 128), "payload": ("longtext", False, None),
}
EXPECTED_INDEXES = {
    "by_owner_updated": ("key", ["userId", "updatedAtUtc"]),
    "by_owner_entity": ("key", ["userId", "entityType", "entityId"]),
    "by_owner_idempotency": ("unique", ["userId", "idempotencyKey"]),
}
DATA_LISTS = ("columns", "indexes", "users", "identities", "rows")
# Bounded decoder preflight, derived from lib/core/sync/*_sync_payload*.dart.
# These required fields do NOT implement domain constraints, optional-field
# validation, dependencies, alias resolution or an actual client/database replay.
PAYLOAD_SHAPES = {
    "recitationEvent": {
        "surahId": "string", "prayerType": "string", "isQada": "bool",
        "createdAtUtc": "timestamp", "localDate": "date", "rakaatSpanCount": "int",
        "qadaOriginIsUnknown": "bool", "rotationSchemeId": "string", "coveredPartIds": "strings",
    },
    "masteredSurah": {
        "isCurrentlyMastered": "bool", "isActive": "bool", "hasEnteredRotation": "bool",
        "displayOrder": "int",
    },
    "rotationScheme": {
        "surahId": "string", "version": "int", "ayahCountSnapshot": "int",
        "baselineScore": "int", "baselineTotalRecitations": "int",
        "resetsRotationBaseline": "bool", "isActive": "bool", "parts": "parts",
    },
    "rotationAdjustment": {
        "surahId": "string", "rotationSchemeId": "string", "delta": "int",
        "reason": "string", "createdAtUtc": "timestamp",
    },
    "recallAttempt": {
        "surahId": "string", "ayahStart": "int", "ayahEnd": "int", "learningCycle": "int",
        "result": "string", "createdAtUtc": "timestamp", "localDate": "date", "source": "string",
    },
    "learningState": {"surahId": "string", "ayahCount": "int", "learningCycle": "int", "status": "string"},
    "learningEvent": {
        "learningSurahId": "string", "type": "string", "createdAtUtc": "timestamp", "learningCycle": "int",
    },
    "prayerSession": {"prayerType": "string", "isQada": "bool", "startedAtUtc": "timestamp", "parts": "parts"},
    "prayerRoutineTemplate": {
        "prayerType": "string", "displayName": "string", "enabled": "bool", "revision": "int", "parts": "parts",
    },
    "appSetting": {"value": "text", "valueType": "string", "updatedAtUtc": "timestamp"},
}
PART_SHAPES = {
    "rotationScheme": {"id": "string", "ordinal": "int", "startAyah": "int", "endAyah": "int"},
    "prayerSession": {
        "id": "string", "stableKey": "string", "orderIndex": "int", "label": "string",
        "kind": "string", "rakaatCount": "int", "requiredSurahSlots": "int",
        "allowsFollowingImam": "bool", "completionMode": "string",
    },
    "prayerRoutineTemplate": {
        "id": "string", "stableKey": "string", "orderIndex": "int", "kind": "string",
        "rakaatCount": "int", "requiredSurahSlots": "int", "allowsFollowingImam": "bool",
        "defaultCompletionMode": "string",
    },
}


class MigrationError(Exception):
    """A fixed, non-sensitive error code safe to emit on stdout/stderr."""


def fail(code: str) -> None:
    raise MigrationError(code)


def canonical(value: Any) -> bytes:
    try:
        return json.dumps(value, sort_keys=True, separators=(",", ":"),
                          ensure_ascii=False, allow_nan=False).encode("utf-8")
    except (ValueError, TypeError, UnicodeError, RecursionError):
        fail("INVALID_JSON_VALUE")


def digest(value: Any) -> str:
    return hashlib.sha256(canonical(value)).hexdigest()


def _unique_pairs(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    result: dict[str, Any] = {}
    for key, value in pairs:
        if key in result:
            fail("DUPLICATE_JSON_KEY")
        result[key] = value
    return result


def parse_json(raw: bytes | str) -> Any:
    try:
        return json.loads(raw, object_pairs_hook=_unique_pairs,
                          parse_constant=lambda _: fail("INVALID_JSON_NUMBER"))
    except (ValueError, UnicodeError, RecursionError):
        fail("INVALID_JSON")


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")


def timestamp(value: Any) -> datetime:
    if not isinstance(value, str) or len(value) > 64:
        fail("INVALID_TIMESTAMP")
    try:
        result = datetime.fromisoformat(value.replace("Z", "+00:00"))
        if result.tzinfo is None or result.utcoffset() is None:
            fail("INVALID_TIMESTAMP")
        return result.astimezone(timezone.utc)
    except (ValueError, OverflowError):
        fail("INVALID_TIMESTAMP")


def identifier(value: Any) -> str:
    if not isinstance(value, str) or not RESOURCE_ID.fullmatch(value):
        fail("INVALID_RESOURCE_ID")
    return value


def normalized_endpoint(value: str, allow_loopback_http: bool = False) -> str:
    try:
        part = urlsplit(value)
        hostname = part.hostname
        port = part.port
        if (not hostname or part.username is not None or part.password is not None
                or part.query or part.fragment or not part.path.rstrip("/").endswith("/v1")
                or any(c.isspace() or ord(c) < 32 for c in value)
                or "%" in part.path or "\\" in value
                or any(p in (".", "..") for p in part.path.split("/"))):
            fail("INVALID_ENDPOINT")
        if port is not None and not 1 <= port <= 65535:
            fail("INVALID_ENDPOINT")
        if part.scheme != "https":
            try:
                loopback = ipaddress.ip_address(hostname).is_loopback
            except ValueError:
                loopback = False
            if not (part.scheme == "http" and allow_loopback_http and loopback):
                fail("HTTPS_REQUIRED")
        return value.rstrip("/")
    except ValueError:
        fail("INVALID_ENDPOINT")


def backend_identity(endpoint: str, project_id: str) -> str:
    """Fingerprint a declared backend, normalizing harmless URL spelling."""
    part = urlsplit(normalized_endpoint(endpoint, allow_loopback_http=True))
    port = part.port or (443 if part.scheme == "https" else 80)
    return digest([part.scheme.lower(), part.hostname.lower().rstrip("."), port,
                   part.path.rstrip("/"), identifier(project_id)])


def migration_bindings(source: dict[str, Any], destination: dict[str, Any]) -> tuple[str, str]:
    a = backend_identity(source["capture"]["endpoint"], source["capture"]["projectId"])
    b = backend_identity(destination["capture"]["endpoint"], destination["capture"]["projectId"])
    if a == b:
        fail("SOURCE_AND_DESTINATION_ARE_SAME_BACKEND")
    return a, b


def verification_scope() -> dict[str, Any]:
    return {"validationScope": "structure-and-bounded-payload-shape",
            "clientPayloadSchemaVersion": CLIENT_PAYLOAD_SCHEMA_VERSION,
            "clientReplayVerified": False, "clientConsumability": "pending-actual-client-replay",
            "migrationReady": False}


def private_read(path: str | Path, limit: int) -> bytes:
    """Refuse symlinks, non-regular files and group/world-readable evidence."""
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0)
    try:
        fd = os.open(path, flags)
        with os.fdopen(fd, "rb") as handle:
            info = os.fstat(handle.fileno())
            if (not stat.S_ISREG(info.st_mode) or info.st_mode & 0o077
                    or (hasattr(os, "getuid") and info.st_uid != os.getuid())):
                fail("PRIVATE_FILE_REQUIRED")
            if info.st_size > limit:
                fail("FILE_TOO_LARGE")
            result = handle.read(limit + 1)
            if len(result) > limit:
                fail("FILE_TOO_LARGE")
            return result
    except OSError:
        fail("PRIVATE_FILE_UNREADABLE")


def read_secret(env_name: str | None, key_file: str | None) -> str:
    if key_file:
        try:
            value = private_read(key_file, 65536).decode("utf-8").rstrip("\r\n")
        except UnicodeError:
            fail("INVALID_SECRET")
    else:
        if not env_name or not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", env_name):
            fail("INVALID_SECRET_ENV_NAME")
        value = os.environ.get(env_name, "")
    if not value or len(value) > 65536 or any(ord(c) < 33 or ord(c) > 126 for c in value):
        fail("SECRET_MISSING_OR_INVALID")
    return value


def private_write(path: str | Path, value: Any) -> None:
    """Atomic, mode 0600, no overwrite (including an existing symlink)."""
    target = Path(path)
    encoded = canonical(value) + b"\n"
    if len(encoded) > MAX_SNAPSHOT:
        fail("FILE_TOO_LARGE")
    temporary: str | None = None
    try:
        # Existing parent is intentional: never put private history in a guessed
        # directory or silently create a directory with permissive permissions.
        parent_info = target.parent.stat()
        if (not stat.S_ISDIR(parent_info.st_mode) or parent_info.st_mode & 0o077
                or (hasattr(os, "getuid") and parent_info.st_uid != os.getuid())):
            fail("PRIVATE_DIRECTORY_REQUIRED")
        fd, temporary = tempfile.mkstemp(prefix=".surahcycle-", dir=target.parent)
        with os.fdopen(fd, "wb") as handle:
            os.fchmod(handle.fileno(), 0o600)
            handle.write(encoded)
            handle.flush()
            os.fsync(handle.fileno())
        # Unlike replace(), link() cannot overwrite a file created concurrently.
        os.link(temporary, target, follow_symlinks=False)
        directory_fd = os.open(target.parent, os.O_RDONLY)
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
    except FileExistsError:
        fail("OUTPUT_EXISTS")
    except OSError:
        fail("PRIVATE_FILE_WRITE_FAILED")
    finally:
        if temporary:
            try:
                os.unlink(temporary)
            except OSError:
                pass


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        fail("REDIRECT_REFUSED")


class ReadOnlyClient:
    """Only GET; never follows redirects carrying an Appwrite credential."""

    def __init__(self, endpoint: str, project_id: str, secret: str, *,
                 session: bool = False, allow_loopback_http: bool = False,
                 timeout: float = 30, ca_file: str | None = None,
                 opener: Any = None):
        self.endpoint = normalized_endpoint(endpoint, allow_loopback_http)
        self.project_id = identifier(project_id)
        self._secret = secret
        self._session = session
        self._timeout = timeout
        try:
            self._opener = opener or build_opener(
                NoRedirect(), HTTPSHandler(context=ssl.create_default_context(cafile=ca_file)))
        except (OSError, ssl.SSLError):
            fail("TLS_CONFIGURATION_INVALID")

    def get(self, path: str, queries: list[str] | None = None) -> dict[str, Any]:
        if (not path.startswith("/") or path.startswith("//") or "?" in path
                or "#" in path or ".." in path or "\\" in path):
            fail("INVALID_API_PATH")
        params: list[tuple[str, str]] = [("queries[]", q) for q in queries or []]
        # total defaults true. Do not opt into the optional newer API cache/TTL.
        url = self.endpoint + path + ("?" + urlencode(params) if params else "")
        auth_header = "X-Appwrite-Session" if self._session else "X-Appwrite-Key"
        request = Request(url, method="GET", headers={
            "Accept": "application/json", "Cache-Control": "no-cache",
            "X-Appwrite-Project": self.project_id, auth_header: self._secret,
            "User-Agent": "SurahCycle-read-only-migration/1",
        })
        try:
            with self._opener.open(request, timeout=self._timeout) as response:
                if response.status != 200:
                    fail("UNEXPECTED_HTTP_STATUS")
                raw = response.read(MAX_RESPONSE + 1)
                if len(raw) > MAX_RESPONSE:
                    fail("RESPONSE_TOO_LARGE")
                if self._secret.encode("utf-8") in raw:
                    fail("RESPONSE_CONTAINS_AUTH_SECRET")
                result = parse_json(raw)
                if not isinstance(result, dict):
                    fail("INVALID_API_RESPONSE")
                return result
        except HTTPError as error:
            # No URL, provider text, email, token or response body in errors.
            if error.code == 403:
                try:
                    body = parse_json(error.read(65536))
                    if isinstance(body, dict) and body.get("type") == "project_paused":
                        fail("PROJECT_PAUSED")
                except MigrationError as sanitized:
                    if str(sanitized) == "PROJECT_PAUSED":
                        raise
            if 300 <= error.code < 400:
                fail("REDIRECT_REFUSED")
            fail(f"HTTP_{int(error.code)}")
        except (URLError, OSError, TimeoutError):
            fail("NETWORK_OR_TLS_ERROR")


def query(method: str, value: Any = None, *, attribute: str | None = None) -> str:
    result: dict[str, Any] = {"method": method}
    if attribute is not None:
        result["attribute"] = attribute
    if value is not None:
        result["values"] = value if isinstance(value, list) else [value]
    return canonical(result).decode("utf-8")


def scan(client: Any, path: str, list_key: str, *, page_size: int = 100,
         key: str = "$id", max_items: int = 1000000,
         project: Callable[[dict[str, Any]], dict[str, Any]] | None = None
         ) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    """Exhaust pagination through an empty page; detect drift and bad cursors.

    Resources use orderAsc($id)/cursorAfter. Schema definitions use ordered
    key/offset because columns have no resource $id. A second full scan in
    capture_snapshot detects same-total mutations; neither is an atomic lock.
    """
    if not 1 <= page_size <= 100 or not 1 <= max_items <= 10000000:
        fail("INVALID_SCAN_LIMIT")
    records: list[dict[str, Any]] = []
    last: str | None = None
    seen: set[str] = set()
    expected_total: int | None = None
    pages = 0
    while True:
        queries = [query("orderAsc", attribute=key), query("limit", page_size)]
        if last is not None:
            queries.append(query("cursorAfter", last) if key == "$id"
                           else query("offset", len(records)))
        response = client.get(path, queries)
        pages += 1
        total = response.get("total")
        items = response.get(list_key)
        if type(total) is not int or total < 0 or not isinstance(items, list):
            fail("INVALID_LIST_RESPONSE")
        if total > max_items:
            fail("SCAN_LIMIT_EXCEEDED")
        if expected_total is None:
            expected_total = total
        if total != expected_total:
            fail("TOTAL_CHANGED_DURING_SCAN")
        if len(items) > page_size:
            fail("PAGE_LIMIT_IGNORED")
        if not items:
            if len(records) != total:
                fail("INCOMPLETE_SCAN")
            break
        for item in items:
            if not isinstance(item, dict):
                fail("INVALID_LIST_ITEM")
            item_id = item.get(key)
            if not isinstance(item_id, str) or not item_id:
                fail("INVALID_LIST_ID")
            if key == "$id":
                identifier(item_id)
            if item_id in seen:
                fail("DUPLICATE_RESOURCE_ID")
            if last is not None and item_id <= last:
                fail("NON_MONOTONIC_PAGE_ORDER")
            seen.add(item_id)
            last = item_id
            records.append(project(item) if project else item)
            if len(records) > total or len(records) > max_items:
                fail("SCAN_COUNT_EXCEEDED")
    return records, {"complete": True, "total": expected_total,
                     "items": len(records), "pages": pages,
                     "terminalEmptyPage": True,
                     "ordering": key, "sha256": digest(records)}


def only_fields(fields: frozenset[str]) -> Callable[[dict[str, Any]], dict[str, Any]]:
    return lambda item: {key: value for key, value in item.items() if key in fields}


def table_path(database_id: str, table_id: str) -> str:
    return f"/tablesdb/{quote(identifier(database_id), safe='')}/tables/{quote(identifier(table_id), safe='')}"


def capture_once(client: Any, database_id: str, table_id: str, page_size: int,
                 max_items: int) -> tuple[dict[str, Any], dict[str, Any]]:
    path = table_path(database_id, table_id)
    table = client.get(path)
    if table.get("$id") != table_id or table.get("databaseId") != database_id:
        fail("TABLE_IDENTITY_MISMATCH")
    # Embedded lists may be truncated; the separate fully paginated endpoints
    # below, not these convenient list fields, are authoritative.
    data: dict[str, Any] = {"table": {k: v for k, v in table.items()
                                    if k not in ("columns", "indexes", "attributes")}}
    evidence: dict[str, Any] = {}
    for label, endpoint, key, projection in [
        ("columns", path + "/columns", "key", None),
        ("indexes", path + "/indexes", "key", None),
        ("users", "/users", "$id", only_fields(USER_FIELDS)),
        ("identities", "/users/identities", "$id", only_fields(IDENTITY_FIELDS)),
        ("rows", path + "/rows", "$id", None),
    ]:
        data[label], evidence[label] = scan(
            client, endpoint, label, key=key, page_size=page_size,
            max_items=max_items, project=projection)
    if client.get(path) != table:
        fail("TABLE_CHANGED_DURING_SCAN")
    return data, evidence


def counts(data: dict[str, Any]) -> dict[str, int]:
    result = {name: len(data[name]) for name in DATA_LISTS}
    result["tombstones"] = sum(row.get("operation") == "delete" for row in data["rows"])
    result["googleIdentities"] = sum(i.get("provider") == "google" for i in data["identities"])
    return result


def capture_snapshot(client: Any, *, database_id: str = "surahcycle",
                     table_id: str = "sync_log", page_size: int = 100,
                     max_items: int = 1000000) -> dict[str, Any]:
    started = utc_now()
    first, first_evidence = capture_once(client, database_id, table_id, page_size, max_items)
    second, second_evidence = capture_once(client, database_id, table_id, page_size, max_items)
    if digest(first) != digest(second):
        fail("DATA_CHANGED_BETWEEN_SCANS")
    snapshot: dict[str, Any] = {
        "format": FORMAT, "version": VERSION,
        "capture": {"startedAtUtc": started, "completedAtUtc": utc_now(),
                    "endpoint": client.endpoint, "projectId": client.project_id,
                    "databaseId": database_id, "tableId": table_id},
        "completeness": {"complete": True, "verifiedPasses": 2,
                         "atomic": False, "passes": [first_evidence, second_evidence]},
        "exclusions": ["passwordHashes", "providerTokens", "sessions", "serverSecrets"],
        "counts": counts(first), "data": first,
        "verification": verification_scope(),
    }
    snapshot["sha256"] = digest(snapshot)
    validate_snapshot(snapshot)
    return snapshot


def validate_snapshot(snapshot: Any) -> None:
    if not isinstance(snapshot, dict) or snapshot.get("format") != FORMAT or snapshot.get("version") != VERSION:
        fail("UNSUPPORTED_SNAPSHOT")
    stored_hash = snapshot.get("sha256")
    if not isinstance(stored_hash, str) or not hmac.compare_digest(
            stored_hash, digest({k: v for k, v in snapshot.items() if k != "sha256"})):
        fail("SNAPSHOT_HASH_MISMATCH")
    capture = snapshot.get("capture")
    if not isinstance(capture, dict):
        fail("INVALID_CAPTURE_METADATA")
    normalized_endpoint(capture.get("endpoint", ""), allow_loopback_http=True)
    for field in ("projectId", "databaseId", "tableId"):
        identifier(capture.get(field))
    if timestamp(capture.get("startedAtUtc")) > timestamp(capture.get("completedAtUtc")):
        fail("INVALID_CAPTURE_INTERVAL")
    data = snapshot.get("data")
    completeness = snapshot.get("completeness")
    if not isinstance(data, dict) or not isinstance(data.get("table"), dict) or not isinstance(completeness, dict):
        fail("INVALID_SNAPSHOT_STRUCTURE")
    if (completeness.get("complete") is not True or completeness.get("verifiedPasses") != 2
            or completeness.get("atomic") is not False or not isinstance(completeness.get("passes"), list)
            or len(completeness["passes"]) != 2):
        fail("INCOMPLETE_SNAPSHOT")
    if (data["table"].get("$id") != capture["tableId"]
            or data["table"].get("databaseId") != capture["databaseId"]):
        fail("TABLE_IDENTITY_MISMATCH")
    for name in DATA_LISTS:
        items = data.get(name)
        if not isinstance(items, list):
            fail("INVALID_SNAPSHOT_STRUCTURE")
        key = "key" if name in ("columns", "indexes") else "$id"
        previous = None
        seen = set()
        for item in items:
            if not isinstance(item, dict) or not isinstance(item.get(key), str) or not item[key]:
                fail("INVALID_SNAPSHOT_ITEM")
            if key == "$id":
                identifier(item[key])
            if item[key] in seen:
                fail("DUPLICATE_RESOURCE_ID")
            if previous is not None and item[key] <= previous:
                fail("NON_MONOTONIC_PAGE_ORDER")
            previous = item[key]
            seen.add(item[key])
            if name in ("users", "identities"):
                allowed = USER_FIELDS if name == "users" else IDENTITY_FIELDS
                if set(item) - allowed:
                    fail("SECRET_OR_UNKNOWN_ACCOUNT_FIELD")
            if name in ("users", "identities", "rows"):
                timestamp(item.get("$createdAt"))
                timestamp(item.get("$updatedAt"))
            if name == "rows" and (item.get("$databaseId") != capture["databaseId"]
                                   or item.get("$tableId") != capture["tableId"]):
                fail("ROW_TABLE_IDENTITY_MISMATCH")
        for evidence in completeness["passes"]:
            entry = evidence.get(name) if isinstance(evidence, dict) else None
            if (not isinstance(entry, dict) or entry.get("complete") is not True
                    or entry.get("terminalEmptyPage") is not True
                    or entry.get("total") != len(items) or entry.get("items") != len(items)
                    or type(entry.get("pages")) is not int or entry["pages"] < 1
                    or entry.get("ordering") != key or entry.get("sha256") != digest(items)):
                fail("INCOMPLETE_OR_CORRUPT_SNAPSHOT")
    if snapshot.get("counts") != counts(data):
        fail("SNAPSHOT_COUNT_MISMATCH")


def load_snapshot(path: str | Path) -> dict[str, Any]:
    snapshot = parse_json(private_read(path, MAX_SNAPSHOT))
    validate_snapshot(snapshot)
    return snapshot


def permissions(value: Any) -> list[str] | None:
    if not isinstance(value, list) or any(not isinstance(p, str) for p in value):
        return None
    if len(value) != len(set(value)):
        return None
    return sorted(value)


def column_kind(column: dict[str, Any]) -> Any:
    # REST represents an enum as string+format=enum on supported Appwrite
    # versions; the declarative provisioning input calls it enum.
    return "enum" if column.get("type") == "string" and column.get("format") == "enum" else column.get("type")


def payload_shape_valid(entity_type: str, payload: dict[str, Any]) -> bool:
    """Reject missing/wrong required decoder shapes without claiming replay."""
    required = dict(PAYLOAD_SHAPES.get(entity_type, {}))
    if not required:
        return False
    prefixes = {"learningState": ("current",), "learningEvent": ("from", "to")}.get(entity_type, ())
    for prefix in prefixes:
        for field, kind in {"PlanKind": "string", "TargetStartAyah": "int", "TargetEndAyah": "int",
                            "StageKind": "string", "StageStartAyah": "int", "StageEndAyah": "int"}.items():
            required[prefix + field] = kind

    def matches(value: Any, kind: str) -> bool:
        if kind == "string":
            return isinstance(value, str) and bool(value)
        if kind == "text":
            return isinstance(value, str)
        if kind == "int":
            return type(value) is int
        if kind == "bool":
            return type(value) is bool
        if kind == "strings":
            return isinstance(value, list) and bool(value) and all(matches(item, "string") for item in value)
        if kind == "parts":
            shape = PART_SHAPES[entity_type]
            return (isinstance(value, list) and all(isinstance(item, dict) and
                    all(matches(item.get(key), field_kind) for key, field_kind in shape.items()) for item in value))
        if kind == "timestamp":
            try:
                timestamp(value)
                return True
            except MigrationError:
                return False
        if kind == "date":
            if not isinstance(value, str) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", value):
                return False
            try:
                date.fromisoformat(value)
                return True
            except ValueError:
                return False
        return False

    return all(matches(payload.get(key), kind) for key, kind in required.items())


def audit(snapshot: dict[str, Any]) -> dict[str, int]:
    """Issue counts only. Never include values from private rows in stdout."""
    validate_snapshot(snapshot)
    data = snapshot["data"]
    issues: Counter[str] = Counter()
    user_ids = {user["$id"] for user in data["users"]}
    if not user_ids:
        issues["noUsers"] += 1
    if not data["rows"]:
        # This migration has known history. Two accidentally empty projects
        # must never yield an apparently ready comparison just by agreeing.
        issues["noRows"] += 1
    table = data["table"]
    if table.get("rowSecurity") is not True:
        issues["rowSecurityDisabled"] += 1
    if table.get("enabled") is not True:
        issues["tableDisabled"] += 1
    if permissions(table.get("$permissions")) != ['create("users")']:
        issues["unexpectedTablePermissions"] += 1
    columns = {column["key"]: column for column in data["columns"]}
    for key, (kind, required, size) in EXPECTED_COLUMNS.items():
        column = columns.get(key)
        if column is None:
            issues["missingColumns"] += 1
            continue
        if (column_kind(column) != kind or column.get("required") is not required
                or column.get("array", False) not in (False, None)
                or (size is not None and column.get("size") != size)):
            issues["columnContractMismatch"] += 1
        if key in ("entityType", "operation"):
            expected = ENTITY_TYPES if key == "entityType" else {"upsert", "delete"}
            elements = column.get("elements")
            if not isinstance(elements, list) or any(not isinstance(e, str) for e in elements) or set(elements) != expected:
                issues["enumContractMismatch"] += 1
    issues["unexpectedColumns"] += len(set(columns) - set(EXPECTED_COLUMNS))
    for item in data["columns"] + data["indexes"]:
        if item.get("status") != "available" or item.get("error"):
            issues["schemaNotReady"] += 1
    indexes = {index["key"]: index for index in data["indexes"]}
    for key, (kind, fields) in EXPECTED_INDEXES.items():
        index = indexes.get(key)
        if index is None:
            issues["missingIndexes"] += 1
        elif index.get("type") != kind or index.get("columns", index.get("attributes")) != fields:
            issues["indexContractMismatch"] += 1
    issues["unexpectedIndexes"] += len(set(indexes) - set(EXPECTED_INDEXES))
    seen_keys = set()
    for row in data["rows"]:
        owner = row.get("userId")
        owner_valid = isinstance(owner, str) and owner in user_ids
        if not owner_valid:
            issues["rowOwnerMissing"] += 1
        expected_acl = sorted(f'{verb}("user:{owner}")' for verb in ("read", "update", "delete"))
        if permissions(row.get("$permissions")) != expected_acl:
            issues["rowOwnerPermissionMismatch"] += 1
        if not isinstance(row.get("entityType"), str) or row["entityType"] not in ENTITY_TYPES:
            issues["unsupportedEntityType"] += 1
        elif row["entityType"] == "rotationState":
            # It exists in the provisioned enum, but SyncEnvelopeRouter
            # deliberately rejects this locally rebuilt projection.
            issues["unsupportedProjectionEntity"] += 1
        if type(row.get("schemaVersion")) is not int or row["schemaVersion"] < 1:
            issues["invalidEnvelopeVersion"] += 1
        elif row["schemaVersion"] > CLIENT_PAYLOAD_SCHEMA_VERSION:
            issues["unsupportedPayloadSchemaVersion"] += 1
        for field, limit in (("deviceId", 64), ("entityId", 64), ("idempotencyKey", 128)):
            if not isinstance(row.get(field), str) or not 1 <= len(row[field]) <= limit:
                issues["invalidEnvelopeField"] += 1
        if isinstance(owner, str) and isinstance(row.get("idempotencyKey"), str):
            pair = owner, row["idempotencyKey"]
            if pair in seen_keys:
                issues["duplicateOwnerIdempotencyKey"] += 1
            seen_keys.add(pair)
        try:
            created = timestamp(row.get("createdAtUtc"))
            updated = timestamp(row.get("updatedAtUtc"))
            if created > updated:
                issues["businessTimestampOrder"] += 1
            if timestamp(row["$createdAt"]) > timestamp(row["$updatedAt"]):
                issues["serverTimestampOrder"] += 1
        except MigrationError:
            issues["invalidBusinessTimestamp"] += 1
        operation = row.get("operation")
        if operation not in ("upsert", "delete"):
            issues["invalidOperation"] += 1
        elif operation == "delete":
            if row.get("payload") is not None:
                issues["tombstoneHasPayload"] += 1
        elif not isinstance(row.get("payload"), str):
            issues["invalidPayload"] += 1
        else:
            try:
                payload = parse_json(row["payload"])
                if not isinstance(payload, dict):
                    issues["invalidPayload"] += 1
                elif not isinstance(row.get("entityType"), str) or not payload_shape_valid(row["entityType"], payload):
                    issues["invalidRequiredPayloadShape"] += 1
            except MigrationError:
                issues["invalidPayload"] += 1
        if {key for key in row if not key.startswith("$")} - BUSINESS_FIELDS:
            issues["unexpectedRowFields"] += 1
    subjects: dict[tuple[str, str], str] = {}
    google_users = set()
    for identity in data["identities"]:
        owner, provider, subject = (identity.get(key) for key in ("userId", "provider", "providerUid"))
        if not isinstance(owner, str) or owner not in user_ids:
            issues["identityOwnerMissing"] += 1
        if not isinstance(provider, str) or not provider or not isinstance(subject, str) or not subject:
            issues["invalidProviderMapping"] += 1
            continue
        pair = provider, subject
        if pair in subjects:
            issues["duplicateProviderSubject"] += 1
        subjects[pair] = owner
        if provider == "google" and isinstance(owner, str):
            google_users.add(owner)
    # A valid snapshot can contain email-only users. This Google-auth migration
    # nevertheless requires an intact Google mapping before it can ship.
    if not google_users:
        issues["noGoogleIdentity"] += 1
    return {key: count for key, count in sorted(issues.items()) if count}


def _semantic_schema(item: dict[str, Any]) -> dict[str, Any]:
    # Preserve original metadata in snapshot; compare portable schema behavior.
    result = {k: v for k, v in item.items() if not k.startswith("$") and k not in ("error", "description")}
    if "attributes" in result and "columns" not in result:
        result["columns"] = result.pop("attributes")
    if "required" in result:
        result["type"] = column_kind(item)
        if result["type"] == "enum":
            result.pop("format", None)
            if isinstance(result.get("elements"), list):
                result["elements"] = sorted(result["elements"])
    return result


def _item_diff(source: list[dict[str, Any]], destination: list[dict[str, Any]],
               *, key: str = "$id", semantic: Callable[[dict[str, Any]], Any] | None = None
               ) -> dict[str, list[str]]:
    left = {item[key]: item for item in source}
    right = {item[key]: item for item in destination}
    transform = semantic or (lambda item: item)
    return {
        "missing": sorted(left.keys() - right.keys()),
        "extra": sorted(right.keys() - left.keys()),
        "different": sorted(k for k in left.keys() & right.keys()
                            if transform(left[k]) != transform(right[k])),
    }


def compare(source: dict[str, Any], destination: dict[str, Any]) -> dict[str, Any]:
    validate_snapshot(source)
    validate_snapshot(destination)
    source_backend, destination_backend = migration_bindings(source, destination)
    if any(source["capture"][k] != destination["capture"][k] for k in ("databaseId", "tableId")):
        fail("DIFFERENT_TABLES_CANNOT_BE_COMPARED")
    left, right = source["data"], destination["data"]
    left_rows = {row["$id"]: row for row in left["rows"]}
    right_rows = {row["$id"]: row for row in right["rows"]}
    rows: dict[str, list[str]] = {
        "missing": sorted(left_rows.keys() - right_rows.keys()),
        "extra": sorted(right_rows.keys() - left_rows.keys()),
        "differentPayload": [], "differentPermissions": [], "differentBusinessTimestamps": [],
        "differentServerTimestamps": [], "differentEnvelope": [], "differentServerMetadata": [],
    }
    for row_id in sorted(left_rows.keys() & right_rows.keys()):
        a, b = left_rows[row_id], right_rows[row_id]
        if ("payload" in a) != ("payload" in b) or a.get("payload") != b.get("payload"):
            rows["differentPayload"].append(row_id)
        if permissions(a.get("$permissions")) != permissions(b.get("$permissions")):
            rows["differentPermissions"].append(row_id)
        for label, fields in (("differentBusinessTimestamps", {"createdAtUtc", "updatedAtUtc"}),
                              ("differentServerTimestamps", {"$createdAt", "$updatedAt"})):
            if any(a.get(k) != b.get(k) for k in fields):
                rows[label].append(row_id)
        excluded = {"payload", "createdAtUtc", "updatedAtUtc"}
        if ({k: v for k, v in a.items() if not k.startswith("$") and k not in excluded}
                != {k: v for k, v in b.items() if not k.startswith("$") and k not in excluded}):
            rows["differentEnvelope"].append(row_id)
        metadata = {"$id", "$createdAt", "$updatedAt", "$permissions", "$databaseId", "$tableId"}
        if ({k: v for k, v in a.items() if k.startswith("$") and k not in metadata}
                != {k: v for k, v in b.items() if k.startswith("$") and k not in metadata}):
            rows["differentServerMetadata"].append(row_id)
    rows["missingTombstones"] = [k for k in rows["missing"] if left_rows[k].get("operation") == "delete"]
    users = _item_diff(left["users"], right["users"])
    identities = _item_diff(left["identities"], right["identities"])

    def mappings(data: dict[str, Any]) -> dict[tuple[str, str], str]:
        return {(i.get("provider"), i.get("providerUid")): i.get("userId")
                for i in data["identities"]
                if isinstance(i.get("provider"), str) and isinstance(i.get("providerUid"), str)}

    a_map, b_map = mappings(left), mappings(right)
    mapping_changes = []
    for provider, subject in sorted(a_map.keys() | b_map.keys()):
        old, new = a_map.get((provider, subject)), b_map.get((provider, subject))
        if old != new:
            # Only the private plan contains IDs; neither provider subject nor
            # provider email is included even there. Snapshot contains originals.
            mapping_changes.append({"provider": provider,
                                    "subjectSha256": hashlib.sha256(subject.encode()).hexdigest(),
                                    "sourceUserId": old, "destinationUserId": new})
    columns = _item_diff(left["columns"], right["columns"], key="key", semantic=_semantic_schema)
    indexes = _item_diff(left["indexes"], right["indexes"], key="key", semantic=_semantic_schema)
    table_fields = ("$id", "$permissions", "rowSecurity", "enabled", "name")
    table_diff = [key for key in table_fields if
                  (permissions(left["table"].get(key)) if key == "$permissions" else left["table"].get(key)) !=
                  (permissions(right["table"].get(key)) if key == "$permissions" else right["table"].get(key))]
    source_issues, destination_issues = audit(source), audit(destination)
    summary = {"rows": {key: len(items) for key, items in rows.items()},
               "users": {key: len(items) for key, items in users.items()},
               "identities": {key: len(items) for key, items in identities.items()},
               "columns": {key: len(items) for key, items in columns.items()},
               "indexes": {key: len(items) for key, items in indexes.items()},
               "tableDifferences": len(table_diff), "providerMappingDifferences": len(mapping_changes),
               "googleMappingDifferences": sum(c["provider"] == "google" for c in mapping_changes),
               "sourceAudit": source_issues, "destinationAudit": destination_issues}
    differences = (any(any(section.values()) for section in
                       (summary["rows"], summary["users"], summary["identities"], summary["columns"], summary["indexes"]))
                   or bool(table_diff or mapping_changes or source_issues or destination_issues))
    plan = {
        "format": "surahcycle-read-only-delta-plan", "version": 1,
        "createdAtUtc": utc_now(), "sourceSha256": source["sha256"],
        "destinationSha256": destination["sha256"], "readOnly": True,
        "equivalent": not differences, "productionSwitchAuthorized": False,
        "sourceBinding": {"endpoint": source["capture"]["endpoint"],
                          "projectId": source["capture"]["projectId"], "sha256": source_backend},
        "destinationBinding": {"endpoint": destination["capture"]["endpoint"],
                               "projectId": destination["capture"]["projectId"], "sha256": destination_backend},
        "verification": verification_scope(),
        "summary": summary, "rows": rows, "users": users, "identities": identities,
        "columns": columns, "indexes": indexes, "table": table_diff,
        "providerMappings": mapping_changes,
        "policy": {"copyAllLogVersionsAndTombstones": True, "deleteExtraDestinationRows": False,
                   "autoLinkUsersByEmail": False, "preserveOriginalTimestamps": True},
    }
    plan["sha256"] = digest(plan)
    return plan


def verify_session(client: Any, expected_user_id: str, source: dict[str, Any],
                   destination: dict[str, Any]) -> dict[str, Any]:
    """Checks an already obtained destination session; never creates one."""
    identifier(expected_user_id)
    validate_snapshot(source)
    validate_snapshot(destination)
    source_backend, destination_backend = migration_bindings(source, destination)
    if backend_identity(client.endpoint, client.project_id) != destination_backend:
        fail("SESSION_DESTINATION_BINDING_MISMATCH")
    users = {user["$id"] for user in source["data"]["users"]}
    if expected_user_id not in users:
        fail("EXPECTED_USER_ABSENT_FROM_SOURCE")
    if expected_user_id not in {user["$id"] for user in destination["data"]["users"]}:
        fail("EXPECTED_USER_ABSENT_FROM_DESTINATION")
    expected_subjects = {identity.get("providerUid") for identity in source["data"]["identities"]
                         if identity.get("userId") == expected_user_id and identity.get("provider") == "google"}
    if not expected_subjects or any(not isinstance(s, str) or not s for s in expected_subjects):
        fail("SOURCE_GOOGLE_MAPPING_MISSING")
    account = client.get("/account")
    same_user = account.get("$id") == expected_user_id
    session = client.get("/account/sessions/current")
    identities, _ = scan(client, "/account/identities", "identities", project=only_fields(IDENTITY_FIELDS))
    correct_owners = all(identity.get("userId") == expected_user_id for identity in identities)
    subjects = {identity.get("providerUid") for identity in identities if identity.get("provider") == "google"}
    enabled = account.get("status") is True
    identity_verified = same_user and enabled and correct_owners and subjects == expected_subjects
    session_owner = session.get("userId") == expected_user_id
    google_session = session.get("provider") == "google"
    current_session = session.get("current") is True
    subject_matches = isinstance(session.get("providerUid"), str) and session["providerUid"] in expected_subjects
    verified_google = identity_verified and session_owner and google_session and current_session and subject_matches
    return {"sameUserId": same_user, "accountEnabled": enabled,
            "identitiesOwnedByExpectedUser": correct_owners,
            "sameGoogleSubjects": subjects == expected_subjects,
            "accountIdentityVerified": identity_verified,
            "sessionBelongsToExpectedUser": session_owner, "sessionProviderIsGoogle": google_session,
            "sessionIsCurrent": current_session, "sessionGoogleSubjectMatches": subject_matches,
            "verifiedGoogleSession": verified_google, "verified": verified_google,
            "identities": len(identities), "googleIdentities": len(subjects),
            "sourceSha256": source["sha256"], "destinationSha256": destination["sha256"],
            "sourceBackendSha256": source_backend, "destinationBackendSha256": destination_backend,
            "verification": verification_scope(), "productionSwitchAuthorized": False}


class SafeParser(argparse.ArgumentParser):
    def error(self, message):
        fail("COMMAND_LINE_INVALID")


def parser() -> argparse.ArgumentParser:
    result = SafeParser(description=__doc__)
    commands = result.add_subparsers(dest="command", required=True)
    snap = commands.add_parser("snapshot", help="Read two complete passes and save private evidence")
    snap.add_argument("--output", required=True)
    snap.add_argument("--database-id", default="surahcycle")
    snap.add_argument("--table-id", default="sync_log")
    snap.add_argument("--page-size", type=int, default=100)
    snap.add_argument("--max-items", type=int, default=1000000)
    audit_command = commands.add_parser("audit", help="Validate a local snapshot and report issue counts")
    audit_command.add_argument("--snapshot", required=True)
    diff = commands.add_parser("compare", help="Read-only delta; never applies or deletes data")
    diff.add_argument("--source", required=True)
    diff.add_argument("--destination", required=True)
    diff.add_argument("--plan-output", required=True)
    verify = commands.add_parser("verify-session", help="Check existing session against original Google owner")
    verify.add_argument("--source-snapshot", required=True)
    verify.add_argument("--destination-snapshot", required=True)
    verify.add_argument("--expected-user-id", required=True)
    for command, secret_name in ((snap, "key"), (verify, "session")):
        command.add_argument("--endpoint", required=True)
        command.add_argument("--project-id", required=True)
        command.add_argument("--allow-loopback-http", action="store_true",
                             help="Allow only literal loopback IP, for the closed local staging API")
        command.add_argument("--ca-file", help="Additional trusted CA bundle; TLS validation stays enabled")
        group = command.add_mutually_exclusive_group()
        group.add_argument(f"--{secret_name}-env", default=f"SURAHCYCLE_MIGRATION_{secret_name.upper()}")
        group.add_argument(f"--{secret_name}-file", help="Owner-only 0600 file; no credential value in arguments")
    return result


def emit(value: Any) -> None:
    print(canonical(value).decode("utf-8"))


def main(argv: list[str] | None = None) -> int:
    try:
        args = parser().parse_args(argv)
        if args.command == "audit":
            snapshot = load_snapshot(args.snapshot)
            issues = audit(snapshot)
            emit({"command": "audit", "sha256": snapshot["sha256"],
                  "counts": snapshot["counts"], "audit": issues, "passed": not issues,
                  "verification": verification_scope()})
            return int(bool(issues))
        if args.command == "compare":
            plan = compare(load_snapshot(args.source), load_snapshot(args.destination))
            private_write(args.plan_output, plan)
            emit({"command": "compare", "sha256": plan["sha256"], "equivalent": plan["equivalent"],
                  "summary": plan["summary"], "productionSwitchAuthorized": False,
                  "sourceBackendSha256": plan["sourceBinding"]["sha256"],
                  "destinationBackendSha256": plan["destinationBinding"]["sha256"],
                  "verification": verification_scope()})
            return int(not plan["equivalent"])
        session = args.command == "verify-session"
        secret = read_secret(args.session_env if session else args.key_env,
                             args.session_file if session else args.key_file)
        client = ReadOnlyClient(args.endpoint, args.project_id, secret, session=session,
                                allow_loopback_http=args.allow_loopback_http, ca_file=args.ca_file)
        if session:
            result = verify_session(client, args.expected_user_id, load_snapshot(args.source_snapshot),
                                    load_snapshot(args.destination_snapshot))
            emit({"command": "verify-session", **result})
            return int(not result["verified"])
        snapshot = capture_snapshot(client, database_id=args.database_id, table_id=args.table_id,
                                    page_size=args.page_size, max_items=args.max_items)
        issues = audit(snapshot)
        private_write(args.output, snapshot)
        emit({"command": "snapshot", "sha256": snapshot["sha256"], "counts": snapshot["counts"],
              "audit": issues, "complete": True, "atomic": False,
              "verification": verification_scope()})
        return int(bool(issues))
    except MigrationError as error:
        emit({"error": str(error), "readOnly": True})
        return 2
    except KeyboardInterrupt:
        emit({"error": "INTERRUPTED", "readOnly": True})
        return 130
    except Exception:
        # Provider messages and Python tracebacks can contain URLs/tokens/data.
        emit({"error": "UNEXPECTED_LOCAL_ERROR", "readOnly": True})
        return 2


if __name__ == "__main__":
    sys.exit(main())
