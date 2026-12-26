#!/usr/bin/python3
"""A made-up server for the Bitwarden extension, with one made-up account in memory. Only for this Mac and only for tests:
nothing of it is safe, and no real vault belongs here.

  vault.py <port> <folder>    Writes what was asked for to vault.log there, and to vault.key by which key the browser can know
this server, because the extension only takes https. The account is made-up@vault.example, its password "made-up vault password".
"""
import base64
import hashlib
import hmac
import json
import os
import ssl
import subprocess
import sys
import time
import uuid
from http.server import BaseHTTPRequestHandler
from urllib.parse import parse_qs

from quick import QuickServer

EMAIL, PASSWORD, ROUNDS = "made-up@vault.example", "made-up vault password", 600000
USER = "8d1f1f8a-3f0e-4c8e-9d8a-000000000001"
NOW = "2026-12-01T10:00:00.000000Z"


def b64(data):
    return base64.b64encode(data).decode()


def openssl(*arguments, data=None):
    return subprocess.run(["/usr/bin/openssl", *arguments], input=data, capture_output=True, check=True).stdout


def seal(data, key):
    """What Bitwarden calls type 2: AES-256 in CBC mode, then an HMAC."""
    iv = os.urandom(16)
    text = openssl("enc", "-aes-256-cbc", "-K", key[:32].hex(), "-iv", iv.hex(), data=data)
    return "2.%s|%s|%s" % (b64(iv), b64(text), b64(hmac.new(key[32:], iv + text, "sha256").digest()))


def expand(key, info):
    return hmac.new(key, info + b"\x01", "sha256").digest()


MASTER = hashlib.pbkdf2_hmac("sha256", PASSWORD.encode(), EMAIL.encode(), ROUNDS)
PROOF = b64(hashlib.pbkdf2_hmac("sha256", MASTER, PASSWORD.encode(), 1))
KEY = os.urandom(64)
WRAPPED = seal(KEY, expand(MASTER, b"enc") + expand(MASTER, b"mac"))
PEM = openssl("genrsa", "2048")
PRIVATE = seal(openssl("pkcs8", "-topk8", "-nocrypt", "-outform", "DER", data=PEM), KEY)
PUBLIC = b64(openssl("rsa", "-pubout", "-outform", "DER", data=PEM))


def text(words):
    return seal(words.encode(), KEY)


def cipher(fields):
    # What the extension sends is lacking what only a server adds.
    now = time.strftime("%Y-%m-%dT%H:%M:%S.000000Z", time.gmtime())
    return {
        "object": "cipherDetails", "id": str(uuid.uuid4()), "organizationId": None, "folderId": None, "type": 1,
        "favorite": False, "reprompt": 0, "edit": True, "viewPassword": True, "collectionIds": [], "attachments": None,
        "organizationUseTotp": False, "creationDate": now, "deletedDate": None, "archivedDate": None, "notes": None,
        "passwordHistory": None, "fields": None, "key": None, "permissions": {"delete": True, "restore": True},
        **{name: value for name, value in fields.items() if value is not None}, "revisionDate": now,
    }


CIPHERS = [cipher({"name": text("Tides"), "login": {
    "uris": [{"uri": text("http://tides.localhost:8126/login"), "match": None}], "username": text("vault-ann"),
    "password": text("vault-made-up-secret"), "totp": None, "passwordRevisionDate": None, "fido2Credentials": None}})]
CHANGED = [NOW]

UNLOCK = {"kdf": {"kdfType": 0, "iterations": ROUNDS}, "salt": EMAIL, "masterKeyEncryptedUserKey": WRAPPED}
KEYS = {"publicKeyEncryptionKeyPair": {"publicKey": PUBLIC, "wrappedPrivateKey": PRIVATE}}


def token():
    now = int(time.time())
    claims = {"nbf": now, "exp": now + 7200, "iss": "http://localhost|login", "client_id": "browser", "sub": USER, "email": EMAIL,
              "auth_time": now, "idp": "bitwarden", "premium": True, "email_verified": True, "sstamp": "made-up", "name": "Ann",
              "device": "made-up", "scope": ["api", "offline_access"], "amr": ["Application"]}
    parts = [json.dumps(part).encode() for part in ({"alg": "RS256", "typ": "JWT"}, claims)] + [b"made-up"]
    return ".".join(base64.urlsafe_b64encode(part).decode().rstrip("=") for part in parts)


def profile():
    return {"object": "profile", "id": USER, "name": "Ann", "email": EMAIL, "emailVerified": True, "premium": True,
            "premiumFromOrganization": False, "culture": "en-US", "twoFactorEnabled": False, "key": WRAPPED, "privateKey": PRIVATE,
            "accountKeys": KEYS, "securityStamp": "made-up", "forcePasswordReset": False, "usesKeyConnector": False,
            "avatarColor": None, "creationDate": NOW, "verifyDevices": False, "organizations": [], "providers": [],
            "providerOrganizations": []}


class Handler(BaseHTTPRequestHandler):
    def answer(self, body, status=200):
        data = json.dumps(body).encode() if not isinstance(body, str) else body.encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Access-Control-Allow-Origin", self.headers.get("Origin") or "*")
        self.send_header("Access-Control-Allow-Headers", self.headers.get("Access-Control-Request-Headers") or "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE")
        self.end_headers()
        self.wfile.write(data)

    def do_OPTIONS(self):
        self.answer({})

    def handle_all(self):
        data = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        path = self.path.split("?")[0]
        if "/prelogin" in path:
            kdf = {"kdfType": 0, "iterations": ROUNDS, "memory": None, "parallelism": None}
            return self.answer({"kdf": 0, "kdfIterations": ROUNDS, "kdfMemory": None, "kdfParallelism": None,
                                "kdfSettings": kdf, "salt": EMAIL})
        if path == "/identity/connect/token":
            form = {name: values[0] for name, values in parse_qs(data.decode()).items()}
            if form.get("grant_type") == "password" and form.get("password") != PROOF:
                return self.answer({"error": "invalid_grant", "ErrorModel": {"Message": "Wrong password"}}, 400)
            return self.answer({
                "access_token": token(), "expires_in": 7200, "token_type": "Bearer", "refresh_token": "made-up",
                "scope": "api offline_access", "Key": WRAPPED, "PrivateKey": PRIVATE, "AccountKeys": KEYS, "Kdf": 0,
                "KdfIterations": ROUNDS, "KdfMemory": None, "KdfParallelism": None, "ForcePasswordReset": False,
                "ResetMasterPassword": False, "MasterPasswordPolicy": {"object": "masterPasswordPolicy"},
                "UserDecryptionOptions": {"HasMasterPassword": True, "MasterPasswordUnlock": UNLOCK,
                                          "object": "userDecryptionOptions"}})
        if path == "/api/config":
            return self.answer({"object": "config", "version": "2026.11.0", "gitHash": "made-up", "server": None,
                                "environment": {}, "featureStates": {}, "push": {"pushTechnology": 0}, "settings": {}})
        if path == "/api/sync":
            return self.answer({"object": "sync", "profile": profile(), "folders": [], "collections": [], "ciphers": CIPHERS,
                                "domains": None, "policies": [], "sends": [], "userDecryption": {"masterPasswordUnlock": UNLOCK}})
        if path == "/api/accounts/revision-date":
            return self.answer(str(int(time.time() * 1000)))
        if path == "/api/accounts/profile":
            return self.answer(profile())
        if path.startswith("/api/ciphers"):
            sent = json.loads(data or b"{}")
            sent = sent.get("cipher", sent)
            known = next((item for item in CIPHERS if item["id"] in path), None)
            if self.command == "POST":
                known = cipher(sent)
                CIPHERS.append(known)
            elif self.command == "PUT" and known:
                known.update({name: value for name, value in sent.items() if value is not None and name in known})
            return self.answer(known or {}, 200 if known else 404)
        if path == "/made-up/count":
            return self.answer(str(len(CIPHERS)))
        self.answer({}, 200 if path.startswith("/api/devices") else 404)

    do_GET = do_POST = do_PUT = do_DELETE = handle_all

    def log_message(self, form, *arguments):
        with open(os.path.join(FOLDER, "vault.log"), "a") as file:
            file.write("%s %s %s\n" % (self.command, self.path.split("?")[0], arguments[1]))


FOLDER = sys.argv[2]
own, cert = os.path.join(FOLDER, "vault-own.pem"), os.path.join(FOLDER, "vault-cert.pem")
openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", own, "-out", cert, "-days", "2", "-subj", "/CN=localhost")
public = openssl("rsa", "-pubout", "-outform", "DER", data=open(own, "rb").read())
server = QuickServer(("127.0.0.1", int(sys.argv[1])), Handler)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(cert, own)
server.socket = context.wrap_socket(server.socket, server_side=True)
with open(os.path.join(FOLDER, "vault.key"), "w") as file:
    file.write(b64(hashlib.sha256(public).digest()))
server.serve_forever()
