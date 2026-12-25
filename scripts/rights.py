#!/usr/bin/env python3
"""Writes the rights of the app with its own part of the Keychain, when Apple's profile allows them.

  scripts/rights.py <profile> <certificate.pem> <Info.plist> <usual rights> > <all rights>

Ends with an error and one line that says why when the profile is missing, too old, or made for another app or certificate.
It names no team and no person, because build logs are read by others.
"""
import base64
import datetime
import plistlib
import re
import subprocess
import sys

# The parts of the Keychain that Selancar uses. The team comes from the profile.
# The first one is where a new entry goes that names none, so every entry names its own.
GROUPS = ["com.akalstack.selancar.sign-in", "com.akalstack.selancar.passkeys"]
USUAL = {"com.apple.application-identifier", "com.apple.developer.team-identifier", "keychain-access-groups"}


def rights(profile, certificate, bundle, usual, now):
    """All rights of the app. Raises ValueError when the profile does not fit."""
    if profile["ExpirationDate"] <= now:
        raise ValueError("the profile is too old")
    if certificate not in profile.get("DeveloperCertificates", []):
        raise ValueError("the profile was made for another certificate")
    if not profile.get("ProvisionsAllDevices"):
        raise ValueError("the profile is not for every Mac")
    given = profile["Entitlements"]
    team = given["com.apple.developer.team-identifier"]
    if given["com.apple.application-identifier"] != f"{team}.{bundle}":
        raise ValueError("the profile is for another app")
    groups = [f"{team}.{group}" for group in GROUPS]
    allowed = given.get("keychain-access-groups", [])
    for group in groups:
        if not any(group == one or one.endswith("*") and group.startswith(one[:-1]) for one in allowed):
            raise ValueError("the profile does not allow a part of the Keychain")
    return {
        **{name: value for name, value in usual.items() if name not in USUAL},
        "com.apple.application-identifier": f"{team}.{bundle}",
        "com.apple.developer.team-identifier": team,
        "keychain-access-groups": groups,
    }


def der(pem):
    found = re.search(r"-----BEGIN CERTIFICATE-----(.+?)-----END CERTIFICATE-----", pem, re.S)
    if not found:
        raise ValueError("there is no certificate")
    return base64.b64decode(found.group(1))


def main():
    path, certificate, info, usual = sys.argv[1:]
    try:
        with open(path, "rb"):
            pass
    except OSError:
        raise ValueError("there is no profile") from None
    said = subprocess.run(["security", "cms", "-D", "-i", path], capture_output=True)
    if said.returncode:
        raise ValueError("the profile cannot be read")
    with open(certificate) as one, open(info, "rb") as two, open(usual, "rb") as three:
        all_rights = rights(
            plistlib.loads(said.stdout), der(one.read()), plistlib.load(two)["CFBundleIdentifier"], plistlib.load(three),
            datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None))
    sys.stdout.buffer.write(plistlib.dumps(all_rights))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError) as problem:
        sys.exit(f"rights: {problem}")
