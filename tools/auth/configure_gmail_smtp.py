#!/usr/bin/env python3
"""Configure Gmail in ASP.NET Core Development User Secrets from a local TTY."""
import getpass
import json
import os
from pathlib import Path
import re
import sys
import tempfile
import warnings
import xml.etree.ElementTree as ET


def main():
    if os.name != "posix" or not sys.stdin.isatty() or not sys.stderr.isatty():
        sys.exit("Run this command in your local interactive Terminal.")
    project = Path(__file__).resolve().parents[2] / "src/CoreUp.Api/CoreUp.Api.csproj"
    secret_id = ET.parse(project).findtext(".//UserSecretsId")
    if not secret_id or not re.fullmatch(r"[a-zA-Z0-9_-]+", secret_id):
        sys.exit("Missing or invalid ASP.NET Core UserSecretsId.")
    warnings.filterwarnings("error", category=getpass.GetPassWarning)
    sender = getpass.getpass("Gmail address to send OTP (hidden): ").strip()
    if not re.fullmatch(r"[^\s@]+@gmail\.com", sender, re.IGNORECASE):
        sys.exit("Enter the personal Gmail address that owns the App Password.")
    password = re.sub(r"\s+", "", getpass.getpass("Gmail App Password (hidden): "))
    if not re.fullmatch(r"[A-Za-z]{16}", password):
        sys.exit("Enter a Gmail App Password of 16 letters.")

    os.umask(0o077)
    directory = Path.home() / ".microsoft" / "usersecrets" / secret_id
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    path = directory / "secrets.json"
    settings = json.loads(path.read_text(encoding="utf-8-sig")) if path.exists() else {}
    # Replace any existing nested or flat SMTP values without touching unrelated secrets.
    for key in list(settings):
        if key.lower() == "smtp" or key.lower().startswith("smtp:"):
            del settings[key]
        elif key.lower() == "auth:requireregistrationotp":
            del settings[key]
        elif key.lower() == "auth" and isinstance(settings[key], dict):
            settings[key] = {
                k: v for k, v in settings[key].items() if k.lower() != "requireregistrationotp"
            }
    settings.update({
        "Smtp:Host": "smtp.gmail.com",
        "Smtp:Port": "587",
        "Smtp:EnableSsl": "true",
        "Smtp:From": sender,
        "Smtp:Username": sender,
        "Smtp:Password": password,
        "Auth:RequireRegistrationOtp": "true",
    })
    temp = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=directory,
                                         delete=False) as stream:
            temp = Path(stream.name)
            json.dump(settings, stream, indent=2)
            stream.write("\n")
        temp.replace(path)
    finally:
        if temp is not None and temp.exists():
            temp.unlink()
    print("Development Gmail SMTP and registration OTP are configured locally.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, getpass.GetPassWarning, KeyboardInterrupt, EOFError):
        sys.exit("Local configuration was not completed. Existing secrets were kept.")
