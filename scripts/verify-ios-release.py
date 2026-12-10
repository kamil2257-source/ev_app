"""Verify the packaged app/extension identities before handing out an IPA.

Reads ZIP members directly; never extracts an untrusted archive.
"""
import argparse
import json
import plistlib
import re
import zipfile
import hashlib
from pathlib import Path


def verify_ipa(path, version):
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        raise ValueError("Niepoprawny numer wydania")
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        apps = [n for n in names if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n)]
        if len(apps) != 1:
            raise ValueError("IPA musi zawierać jedną aplikację w Payload")
        app_root = apps[0].removesuffix("Info.plist")
        widget_root = app_root + "PlugIns/ELEKTROVOLTWidget.appex/"
        products = []
        for prefix, expected_id in [(app_root, "pl.elektrovolt.serwis.kamil"), (widget_root, "pl.elektrovolt.serwis.kamil.widget")]:
            info_path = prefix + "Info.plist"
            if info_path not in names:
                raise ValueError("Brak aplikacji lub rozszerzenia widżetu: " + info_path)
            info = plistlib.loads(archive.read(info_path))
            if info.get("CFBundleShortVersionString") != version:
                raise ValueError("Niezgodna wersja w " + prefix)
            if info.get("CFBundleIdentifier") != expected_id:
                raise ValueError("Niezgodny identyfikator aplikacji; nie zmieniaj go przy aktualizacji")
            executable = info.get("CFBundleExecutable", "")
            if not executable or "/" in executable or prefix + executable not in names or archive.getinfo(prefix + executable).file_size == 0:
                raise ValueError("Brak zbudowanego pliku wykonywalnego w " + prefix)
            build = str(info.get("CFBundleVersion", ""))
            if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", build):
                raise ValueError("Niepoprawny numer kompilacji w " + prefix)
            products.append({"id": expected_id, "version": version, "build": build})
        if products[0]["build"] != products[1]["build"]:
            raise ValueError("Aplikacja i widżet mają różne numery kompilacji")
        return products


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("version")
    parser.add_argument("--revision", default="local")
    args = parser.parse_args()
    try:
        products = verify_ipa(args.ipa, args.version)
        print(json.dumps({"platform": "iOS", "version": args.version, "sourceCommit": args.revision,
                          "ipaSHA256": hashlib.sha256(args.ipa.read_bytes()).hexdigest(), "products": products}, ensure_ascii=False, indent=2))
    except (ValueError, KeyError, zipfile.BadZipFile, plistlib.InvalidFileException) as error:
        parser.exit(1, f"BŁĄD WYDANIA: {error}\n")
