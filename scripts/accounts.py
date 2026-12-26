#!/usr/bin/env python3
"""Manage a private KIQSIDE_USERS JSON file outside the checkout."""
import argparse
import base64
import getpass
import hashlib
import json
import os
from pathlib import Path
import secrets
import tempfile


def save(path, users):
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as f:
        json.dump(users, f)
    os.replace(f.name, path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", type=Path)
    parser.add_argument("action", choices=["list", "set", "remove"])
    parser.add_argument("name", nargs="?")
    parser.add_argument("--role", choices=["admin", "operator", "viewer"])
    parser.add_argument("--totp", action="store_true", help="Set or replace the Base32 TOTP secret")
    args = parser.parse_args()
    path = args.file.resolve()
    if Path(__file__).resolve().parents[1] in path.parents:
        parser.error("Keep account data outside this checkout")
    users = json.loads(path.read_text()) if path.exists() else {}
    if args.action == "list":
        for name, account in users.items():
            print(name, account["role"], "TOTP" if account.get("totp") else "password")
        return
    if not args.name or args.name == "admin" or ":" in args.name or len(args.name.encode()) > 80:
        parser.error("Provide a username other than the bootstrap admin")
    if args.action == "remove":
        if args.name not in users:
            parser.error("Unknown user")
        del users[args.name]
    else:
        if not args.role:
            parser.error("Specify --role")
        password = getpass.getpass("New password (12+ characters) ")
        if len(password) < 12 or password != getpass.getpass("Repeat password "):
            parser.error("Short or mismatched password")
        salt = secrets.token_bytes(16)
        digest = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, 600000)
        account = {"role": args.role, "pbkdf2": [salt.hex(), digest.hex()]}
        if users.get(args.name, {}).get("totp"):
            account["totp"] = users[args.name]["totp"]
        if args.totp:
            secret = getpass.getpass("Base32 TOTP secret ").upper().rstrip("=")
            if len(base64.b32decode(secret + "=" * (-len(secret) % 8))) < 20:
                parser.error("Expected at least 20 bytes of key material")
            account["totp"] = secret
        users[args.name] = account
    save(path, users)


if __name__ == "__main__":
    main()
