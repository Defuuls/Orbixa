#!/usr/bin/env python3
"""Uploads TestFlight 'What to Test' release notes via App Store Connect API.

Uses only the Python standard library and `openssl` so no pip install is
required on CI runners.
"""

import base64
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

BASE_URL = "https://api.appstoreconnect.apple.com/v1"


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def der_ecdsa_to_raw(der: bytes, size: int = 32) -> bytes:
    """Converts a DER-encoded ECDSA signature to fixed-width r || s."""
    if len(der) < 8 or der[0] != 0x30:
        raise ValueError("Invalid DER signature")
    idx = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    if der[idx] != 0x02:
        raise ValueError("Missing R integer tag")
    r_len = der[idx + 1]
    r_bytes = der[idx + 2 : idx + 2 + r_len]
    idx = idx + 2 + r_len
    if der[idx] != 0x02:
        raise ValueError("Missing S integer tag")
    s_len = der[idx + 1]
    s_bytes = der[idx + 2 : idx + 2 + s_len]
    r = r_bytes.lstrip(b"\x00").rjust(size, b"\x00")
    s = s_bytes.lstrip(b"\x00").rjust(size, b"\x00")
    if len(r) != size or len(s) != size:
        raise ValueError("Unexpected R/S component length")
    return r + s


def make_jwt(key_path: str, key_id: str, issuer_id: str) -> str:
    now = int(time.time())
    header = b64url(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    payload = b64url(
        json.dumps(
            {
                "iss": issuer_id,
                "iat": now,
                "exp": now + 900,
                "aud": "appstoreconnect-v1",
            }
        ).encode()
    )
    signing_input = f"{header}.{payload}".encode("ascii")
    proc = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", key_path],
        input=signing_input,
        capture_output=True,
        check=True,
    )
    sig = b64url(der_ecdsa_to_raw(proc.stdout))
    return f"{header}.{payload}.{sig}"


def asc_request(method: str, path: str, token: str, body: dict | None = None) -> dict:
    url = path if path.startswith("https://") else f"{BASE_URL}{path}"
    data = json.dumps(body).encode("utf-8") if body is not None else None
    headers = {
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/json",
    }
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            raw = resp.read().decode("utf-8")
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as err:
        detail = err.read().decode("utf-8", "ignore")
        raise RuntimeError(f"App Store Connect {method} {url} -> {err.code}: {detail}")


def main() -> int:
    if len(sys.argv) < 4:
        print(
            "Usage: upload_testflight_notes.py <bundle_id> <build_number> <notes_file>",
            file=sys.stderr,
        )
        return 2

    bundle_id, build_number, notes_file = sys.argv[1], sys.argv[2], sys.argv[3]
    key_path = os.environ["ASC_KEY_PATH"]
    key_id = os.environ["ASC_KEY_ID"]
    issuer_id = os.environ["ASC_ISSUER_ID"]
    locale = os.environ.get("TESTFLIGHT_LOCALE", "en-US")

    with open(notes_file, "r", encoding="utf-8") as f:
        whats_new = f.read().strip()
    if not whats_new:
        print("::error::TestFlight release notes file is empty.", file=sys.stderr)
        return 1

    token = make_jwt(key_path, key_id, issuer_id)

    apps = asc_request(
        "GET",
        f"/apps?filter[bundleId]={urllib.parse.quote(bundle_id)}",
        token,
    )
    if not apps.get("data"):
        print(f"::error::No App Store Connect app found for {bundle_id}.", file=sys.stderr)
        return 1
    app_id = apps["data"][0]["id"]

    # Wait up to 6 minutes for App Store Connect to register the uploaded build.
    build_id = None
    for attempt in range(24):
        token = make_jwt(key_path, key_id, issuer_id)
        builds = asc_request(
            "GET",
            f"/builds?filter[app]={app_id}&filter[version]={urllib.parse.quote(build_number)}&limit=5",
            token,
        )
        if builds.get("data"):
            build_id = builds["data"][0]["id"]
            break
        print(f"Waiting for build {build_number} in App Store Connect (attempt {attempt + 1}/24)...")
        time.sleep(15)

    if not build_id:
        print(
            f"::warning::Build {build_number} did not appear in App Store Connect within 6 minutes; skipping What to Test update.",
        )
        return 0

    locs = asc_request(
        "GET",
        f"/builds/{build_id}/betaBuildLocalizations?limit=50",
        token,
    )
    existing = [
        item
        for item in (locs.get("data") or [])
        if (item.get("attributes") or {}).get("locale") == locale
    ]
    if existing:
        loc_id = existing[0]["id"]
        asc_request(
            "PATCH",
            f"/betaBuildLocalizations/{loc_id}",
            token,
            {
                "data": {
                    "type": "betaBuildLocalizations",
                    "id": loc_id,
                    "attributes": {"whatsNew": whats_new},
                }
            },
        )
        print(f"Updated TestFlight '{locale}' What to Test for build {build_number} ({build_id}).")
    else:
        asc_request(
            "POST",
            "/betaBuildLocalizations",
            token,
            {
                "data": {
                    "type": "betaBuildLocalizations",
                    "attributes": {"locale": locale, "whatsNew": whats_new},
                    "relationships": {
                        "build": {"data": {"type": "builds", "id": build_id}}
                    },
                }
            },
        )
        print(f"Created TestFlight '{locale}' What to Test for build {build_number} ({build_id}).")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
