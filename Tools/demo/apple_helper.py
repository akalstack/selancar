#!/usr/bin/python3
"""Speaks like the helper program of Apple Passwords, with made-up passwords in memory. Written without a look at how
Selancar does it, so that both have to agree on what the messages mean.

  apple_helper.py <state.json>   The file says what is saved, and receives the code it "shows" and what it was asked.
"""
import base64
import hashlib
import json
import os
import secrets
import struct
import sys

N = int(
    "FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B"
    "302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE6"
    "49286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F83655D23DCA3AD961C62F356208552BB9ED529077096966D"
    "670C354E4ABC9804F1746C08CA18217C32905E462E36CE3BE39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF695581718"
    "3995497CEA956AE515D2261898FA051015728E5A8AAAC42DAD33170D04507A33A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7D"
    "B3970F85A6E1E4C7ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6BF12FFA06D98A0864D87602733EC86A64521F2B18177B200C"
    "BBE117577A615D6C770988C0BAD946E208E24FA074E5AB3143DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF", 16)
G = 5


def raw(number):
    return number.to_bytes((number.bit_length() + 7) // 8, "big")


def sha(*parts):
    return hashlib.sha256(b"".join(parts)).digest()


def number(data):
    return int.from_bytes(data, "big")


# AES-GCM, which Python does not bring along.
def _boxes():
    box, p, q = [0] * 256, 1, 1
    while True:
        p = p ^ (p << 1) & 255 ^ (0x1B if p & 128 else 0)
        for shift in (1, 2, 4):
            q ^= q << shift & 255
        if q & 128:
            q ^= 9
        turned = q
        for shift in range(1, 5):
            turned ^= (q << shift | q >> 8 - shift) & 255
        box[p] = turned ^ 0x63
        if p == 1:
            break
    box[0] = 0x63
    return box


BOX = _boxes()


def double(byte):
    return byte << 1 & 255 ^ (0x1B if byte & 128 else 0)


def expand(key):
    words, round_ = [list(key[i:i + 4]) for i in range(0, 16, 4)], 1
    while len(words) < 44:
        word = list(words[-1])
        if len(words) % 4 == 0:
            word = [BOX[b] for b in word[1:] + word[:1]]
            word[0] ^= round_
            round_ = double(round_)
        words.append([a ^ b for a, b in zip(word, words[-4])])
    return [sum(words[i:i + 4], []) for i in range(0, 44, 4)]


def encrypt(keys, block):
    state = [a ^ b for a, b in zip(block, keys[0])]
    for turn, key in enumerate(keys[1:], 1):
        state = [BOX[state[(i + 4 * (i % 4)) % 16]] for i in range(16)]
        if turn < 10:
            mixed = []
            for column in range(0, 16, 4):
                a = state[column:column + 4]
                mixed += [double(a[i]) ^ double(a[(i + 1) % 4]) ^ a[(i + 1) % 4] ^ a[(i + 2) % 4] ^ a[(i + 3) % 4]
                          for i in range(4)]
            state = mixed
        state = [a ^ b for a, b in zip(state, key)]
    return bytes(state)


def ghash(key, data):
    total = 0
    for place in range(0, len(data), 16):
        value, total = total ^ number(data[place:place + 16].ljust(16, b"\0")), 0
        factor = key
        for bit in range(127, -1, -1):
            if value >> bit & 1:
                total ^= factor
            factor = factor >> 1 ^ (0xE1 << 120 if factor & 1 else 0)
    return total


def padded(data):
    return data + bytes(-len(data) % 16)


def gcm(key, nonce, data, seals):
    keys = expand(key)
    h = number(encrypt(keys, bytes(16)))
    start = ghash(h, padded(nonce) + struct.pack(">QQ", 0, len(nonce) * 8))
    text = b""
    for place in range(0, len(data), 16):
        counter = (start & ~0xFFFFFFFF | start + 1 + place // 16 & 0xFFFFFFFF).to_bytes(16, "big")
        text += bytes(a ^ b for a, b in zip(data[place:place + 16], encrypt(keys, counter)))
    secret = text if seals else data
    tag = ghash(h, padded(secret) + struct.pack(">QQ", 0, len(data) * 8)) ^ number(encrypt(keys, start.to_bytes(16, "big")))
    return text, tag.to_bytes(16, "big")


class Helper:
    def __init__(self, path):
        self.path, self.name, self.key = path, None, None
        with open(path) as file:
            self.state = json.load(file)
        self.base64 = self.state.get("base64", True)
        self.state.setdefault("log", [])

    def note(self, **more):
        self.state.update(more)
        with open(self.path + ".new", "w") as file:
            json.dump(self.state, file)
        os.replace(self.path + ".new", self.path)

    def text(self, data):
        return base64.b64encode(data).decode() if self.base64 else "0x" + data.hex()

    def data(self, text):
        return base64.b64decode(text) if self.base64 else bytes.fromhex(text[2:] if text.startswith("0x") else text)

    def answer(self, message):
        cmd = message["cmd"]
        if cmd == 14:
            return {"cmd": 14, "capabilities": {"shouldUseBase64": self.base64, "secretSessionVersion": 1}}
        if cmd == 2:
            pake = json.loads(base64.b64decode(message["msg"]["PAKE"]))
            reply = self.hello(message["msg"], pake) if pake["MSG"] == 0 else self.verify(pake)
            return {"cmd": 2, "payload": {"PAKE": base64.b64encode(json.dumps(reply).encode()).decode()}}
        return self.query(cmd, message)

    def hello(self, message, pake):
        self.key, self.name = None, pake["TID"]
        self.a = number(self.data(pake["A"]))
        assert self.a % N and pake["PROTO"] == [1] and pake["VER"] == "1.0"
        code = "%06d" % secrets.randbelow(1000000)
        # A salt that begins with zeros is as good as any other.
        self.salt = raw(secrets.randbits(128) | 1)
        x = number(sha(self.salt, sha((self.name + ":" + code).encode())))
        self.v, self.b = pow(G, x, N), secrets.randbits(256)
        k = number(sha(raw(N), raw(G).rjust(384, b"\0")))
        self.server = (k * self.v + pow(G, self.b, N)) % N
        self.note(code=code, browser=message["HSTBRSR"])
        return {"TID": self.name, "MSG": 1, "PROTO": 1, "VER": "1.0", "B": self.text(raw(self.server)), "s": self.text(self.salt)}

    def verify(self, pake):
        u = number(sha(raw(self.a).rjust(384, b"\0"), raw(self.server).rjust(384, b"\0")))
        key = sha(raw(pow(self.a * pow(self.v, u, N) % N, self.b, N)))
        group = bytes(x ^ y for x, y in zip(sha(raw(N)), sha(raw(G).rjust(384, b"\0"))))
        proof = sha(group, sha(self.name.encode()), self.salt, raw(self.a), raw(self.server), key)
        if self.data(pake["M"]) != proof:
            return {"TID": self.name, "MSG": 3, "ErrCode": 1}
        self.key = key[:16]
        # One that lies about knowing the code.
        right = sha(raw(self.a), proof, key) if not self.state.get("lies") else bytes(32)
        return {"TID": self.name, "MSG": 3, "ErrCode": 0, "HAMK": self.text(right)}

    def query(self, cmd, message):
        secret = json.loads(message["payload"]["SMSG"])
        if self.key is None or secret["TID"] != self.name:
            return {"cmd": 10}
        sealed = self.data(secret["SDATA"])
        text, tag = gcm(self.key, sealed[-16:], sealed[:-32], False)
        assert tag == sealed[-32:-16]
        body = json.loads(text)
        self.state["log"].append([cmd, body["ACT"], body.get("URL") or body.get("NURL") or body["frameURLs"][0]])
        with open(self.path) as file:
            self.state["logins"] = json.load(file)["logins"]
        found, logins = [], self.state["logins"]
        if cmd == 4 and body["ACT"] == 5:
            found = [{"USR": item["name"], "sites": item["sites"]} for item in logins]
        elif cmd == 5 and body["ACT"] == 2:
            found = [{"USR": item["name"], "PWD": item["password"], "sites": item["sites"]}
                     for item in logins if item["name"] == body["USR"]]
        elif cmd == 6 and body["ACT"] == 4:
            logins.append({"name": body["NUSR"], "password": body["NPWD"], "sites": [body["NURL"]]})
            found = [{}]
        elif cmd in (16, 17):
            found = [{"username": item["name"], "domain": item["sites"][0], "source": "totp",
                      **({"code": item["code"]} if cmd == 17 else {})} for item in logins if item.get("code")]
        self.note()
        status = {"STATUS": 0, "Entries": found} if found else {"STATUS": 3}
        nonce = secrets.token_bytes(16)
        text, tag = gcm(self.key, nonce, json.dumps(status).encode(), True)
        answer = {"TID": self.name, "SDATA": self.text(nonce + text + tag)}
        return {"cmd": 4 if cmd == 6 else cmd, "payload": {"SMSG": answer if self.base64 else json.dumps(answer)}}


def main():
    helper, pipe = Helper(sys.argv[1]), sys.stdin.buffer
    while True:
        length = pipe.read(4)
        if len(length) < 4:
            return
        message = json.loads(pipe.read(struct.unpack("=I", length)[0]))
        if message["cmd"] == 0:
            return
        answer = json.dumps(helper.answer(message)).encode()
        sys.stdout.buffer.write(struct.pack("=I", len(answer)) + answer)
        sys.stdout.buffer.flush()


main()
