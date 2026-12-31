"""Sign the staged Air app on a disposable macOS release runner."""

import base64
import os
import plistlib
import re
import secrets
import shlex
import shutil
import signal
import subprocess
import tempfile
from pathlib import Path

from source import APP

TEAM = "4N949UKQ55"


def secret(name):
    key = "ACG_MACOS_" + name
    value = os.environ.pop(key, "")
    if not value:
        raise SystemExit(f"Missing release secret {key}")
    return value


def run(tool, *args, timeout=180, env=None):
    # Never echo command arguments, credentials, or private service responses.
    operation = Path(tool).name
    if operation in ("security", "xcrun"):
        operation = " ".join([operation, *args[:2 if operation == "xcrun" else 1]])
    try:
        result = subprocess.run([tool, *args], capture_output=True, timeout=timeout,
                                stdin=subprocess.DEVNULL, env=env)
    except subprocess.TimeoutExpired:
        raise SystemExit(f"{operation} timed out") from None
    if result.returncode:
        raise SystemExit(f"{operation} failed with status {result.returncode}")
    return result.stdout


def verify_app(app):
    run("./scripts/sign_update.sh", "--verify", app)
    run("/usr/bin/codesign", "--verify", "--deep", "--strict", "--verbose=2",
        f'-R=certificate leaf[subject.OU] = "{TEAM}"', app)
    permissions = run("/usr/bin/codesign", "--display", "--entitlements", "-", "--xml", app)
    if plistlib.loads(permissions) != {"com.apple.security.automation.apple-events": True}:
        raise SystemExit("Unexpected Air entitlements")
    binary = app / "Contents/MacOS/Air"
    build = run("/usr/bin/xcrun", "vtool", "-show-build", binary).split()
    if (run("/usr/bin/lipo", "-archs", binary).strip() != b"arm64"
            or build[build.index(b"platform") + 1] != b"MACOS"
            or build[build.index(b"minos") + 1] != b"26.0"):
        raise SystemExit("Expected an arm64 macOS 26.0 build")


def security(*args):
    return run("/usr/bin/security", *args).decode()


def settings():
    paths = shlex.split(security("list-keychains", "-d", "user"))
    default = shlex.split(security("default-keychain", "-d", "user"))
    if not paths or len(default) != 1:
        raise SystemExit("Cannot determine user keychain settings")
    return paths, default[0]


def sign():
    encoded = secret("DEVELOPER_ID_APPLICATION_P12_BASE64")
    password = secret("DEVELOPER_ID_APPLICATION_P12_PASSWORD")
    payload = base64.b64decode("".join(encoded.split()), validate=True)
    original = settings()
    key = secrets.token_hex(32)
    # Keep the keychain outside TemporaryDirectory. Restore the user settings
    # and confirm them before deleting the keychain, even on cancellation.
    directory = Path(tempfile.mkdtemp()).resolve()
    store = str(directory / "air.keychain-db")
    certificate = directory / "developer.p12"
    try:
        certificate.write_bytes(payload)
        security("create-keychain", "-p", key, store)
        security("unlock-keychain", "-p", key, store)
        security("import", str(certificate), "-k", store, "-P", password,
                 "-T", "/usr/bin/codesign", "-T", "/usr/bin/security")
        certificate.unlink()
        security("list-keychains", "-d", "user", "-s", store)
        security("default-keychain", "-d", "user", "-s", store)
        if settings() != ([store], store):
            raise SystemExit("Could not isolate the signing keychain")
        security("set-key-partition-list", "-S", "apple-tool:,apple:", "-s", "-k", key, store)
        identities = security("find-identity", "-v", "-p", "codesigning", store)
        matches = re.findall(r'^\s*\d+\) ([0-9A-Fa-f]{40}) "([^"]+)"', identities, re.M)
        if len(matches) != 1 or not re.fullmatch(rf"Developer ID Application: .+ \({TEAM}\)", matches[0][1]):
            raise SystemExit(f"Expected one Developer ID Application identity for team {TEAM}")
        run("./scripts/sign_update.sh", env=dict(os.environ, AIR_SIGN_IDENTITY=matches[0][0],
                                                AIR_SIGN_KEYCHAIN=store))
    finally:
        certificate.unlink(missing_ok=True)
        try:
            security("list-keychains", "-d", "user", "-s", *original[0])
        finally:
            security("default-keychain", "-d", "user", "-s", original[1])
        if settings() != original:
            raise SystemExit("Could not restore user keychains")
        if Path(store).exists():
            security("delete-keychain", store)
        shutil.rmtree(directory)
        if settings() != original:
            raise SystemExit("User keychain settings changed after cleanup")
    verify_app(APP)


def cancel_on_signal():
    def cancel(*_):
        for sig in signals:
            signal.signal(sig, signal.SIG_IGN)
        raise SystemExit("Release cancelled")

    signals = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)
    for sig in signals:
        signal.signal(sig, cancel)


if __name__ == "__main__":
    cancel_on_signal()
    sign()
