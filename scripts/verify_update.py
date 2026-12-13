"""Checks that the appcast signature matches the archive and the public key built into the app.

A mismatch here would mean installed copies reject the update, so the release stops instead.
"""
import base64
import plistlib
import re
import sys

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

info_plist, archive, appcast = sys.argv[1:4]
with open(info_plist, "rb") as f:
    public_key = base64.b64decode(plistlib.load(f)["SUPublicEDKey"])
with open(archive, "rb") as f:
    data = f.read()
with open(appcast, encoding="utf-8") as f:
    feed = f.read()

signature = base64.b64decode(re.search(r'sparkle:edSignature="([^"]+)"', feed).group(1))
length = int(re.search(r'length="(\d+)"', feed).group(1))
if length != len(data):
    raise SystemExit(f"length in appcast ({length}) does not match the archive ({len(data)})")
Ed25519PublicKey.from_public_bytes(public_key).verify(signature, data)
print("Update signature matches the app's public key.")
