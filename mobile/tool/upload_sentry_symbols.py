"""Validate and upload the symbol files for one AssetPilot mobile release."""

import hashlib
from itertools import islice
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
from uuid import UUID
from zipfile import BadZipFile, ZipFile


ANDROID_BUNDLE = Path("build/app/outputs/bundle/release/app-release.aab")
ANDROID_METADATA = "BUNDLE-METADATA/com.android.tools.build."
IOS_ARCHIVE = Path("build/ios/archive/Runner.xcarchive")
BUNDLE_ID = "com.assetpilot.assetpilot"
ANDROID_ABIS = {"android-arm": "armeabi-v7a", "android-arm64": "arm64-v8a"}
DART_ARCHITECTURES = {"android": tuple(ANDROID_ABIS), "ios": ("ios-arm64",)}
NIL_DEBUG_ID = str(UUID(int=0))


def inspect_debug_file(path):
    result = subprocess.run(
        ["sentry-cli", "debug-files", "check", "--json", str(path)],
        stdout=subprocess.PIPE,
        text=True,
    )
    # check --json returns 1 for recognized binaries that lack usable symbols.
    if result.returncode not in (0, 1) or not result.stdout:
        result.check_returncode()
    metadata = json.loads(result.stdout)
    ids = {variant["debug_id"] for variant in metadata["variants"]} - {NIL_DEBUG_ID}
    return ids, result.returncode == 0 and bool(ids)


def debug_ids(path):
    ids, usable = inspect_debug_file(path)
    if not usable:
        raise ValueError(f"No usable debug IDs in {path}")
    return ids


def upload_debug_files(label, files):
    if not files:
        raise ValueError(f"No files for {label}")

    print(f"Uploading {label} ({len(files)} files).", flush=True)
    for path, ids in files.items():
        for debug_id in sorted(ids):
            # Check one ID in one file. CLI 3.8.2 excludes checksums that are
            # already processed from --require-all, reporting a false missing
            # ID despite confirming the exact file is already on the server.
            result = subprocess.run(
                [
                    "sentry-cli", "debug-files", "upload", "--no-sources",
                    "--wait", "--require-all", "--id", debug_id, str(path),
                ],
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
            )
            print(result.stdout, end="", flush=True)
            if (
                result.returncode == 1
                and "Nothing to upload, all files are on the server" in result.stdout
                and "The following symbols are still missing:" in result.stdout
            ):
                continue
            result.check_returncode()


def r8_uuid(mapping):
    with mapping.open("rb") as source:
        for line in islice(source, 20):
            match = re.fullmatch(rb"# pg_map_id: ([0-9a-fA-F]+)\s*", line)
            if match:
                # Java UUID.nameUUIDFromBytes over the lowercased R8 marker
                # is the algorithm used by the Sentry Android Flutter SDK.
                digest = hashlib.md5(match[1].lower(), usedforsecurity=False).digest()
                return str(UUID(bytes=digest, version=3))
    raise ValueError(f"R8 map ID is missing from {mapping}")


def upload_android(dart_files):
    with TemporaryDirectory(prefix="assetpilot-symbols-") as work, ZipFile(ANDROID_BUNDLE) as bundle:
        names = set(bundle.namelist())
        shipped_abis = {
            Path(name).parts[2]
            for name in names
            if name.startswith("base/lib/") and name.endswith(".so")
        }
        if shipped_abis != set(ANDROID_ABIS.values()):
            raise ValueError(f"Unexpected ABIs in Play bundle: {', '.join(sorted(shipped_abis))}")

        # Read both native artifact types from the AAB that will be sent to Play.
        mapping = Path(bundle.extract(f"{ANDROID_METADATA}obfuscation/proguard.map", work))
        mapping_id = r8_uuid(mapping)
        for (path, ids), abi in zip(dart_files.items(), ANDROID_ABIS.values(), strict=True):
            libapp = Path(bundle.extract(f"base/lib/{abi}/libapp.so", work))
            if debug_ids(libapp) != ids:
                raise ValueError(f"Dart symbols {path} do not match the AAB's {abi} libapp.so")

        native = {}
        native_prefix = f"{ANDROID_METADATA}debugsymbols/"
        for name in sorted(names):
            if not name.startswith("base/lib/") or not name.endswith(".so"):
                continue
            if name.endswith("/libapp.so"):
                continue  # The Dart group already covers the AOT binaries.
            packaged = Path(bundle.extract(name, work))
            packaged_ids, packaged_usable = inspect_debug_file(packaged)
            metadata_path = native_prefix + name.removeprefix("base/lib/")
            for extension in (".dbg", ".sym"):
                if metadata_path + extension not in names:
                    continue
                symbols = Path(bundle.extract(metadata_path + extension, work))
                symbol_ids, symbols_usable = inspect_debug_file(symbols)
                if symbols_usable:
                    if symbol_ids != packaged_ids:
                        raise ValueError(f"Native symbols do not match packaged library: {name}")
                    native[symbols] = symbol_ids
                    break
            else:
                # Prestripped dependencies can still ship a usable symbol
                # table or unwind data in the binary itself.
                if packaged_usable:
                    native[packaged] = packaged_ids
                else:
                    print(f"No usable native symbols for {name}", flush=True)

        upload_debug_files("Android Dart symbols", dart_files)
        if native:
            upload_debug_files("Android NDK symbols", native)
        else:
            print("The AAB has no additional identifiable NDK symbols.")
        subprocess.run(
            ["sentry-cli", "upload-proguard", "--uuid", mapping_id, str(mapping)],
            check=True,
        )


def macho_uuids(path):
    output = subprocess.check_output(["xcrun", "dwarfdump", "--uuid", str(path)], text=True)
    return set(re.findall(r"^uuid: ([0-9a-f-]+) ", output.lower(), re.MULTILINE))


def upload_ios(version, build_number, dart_files):
    app = IOS_ARCHIVE / "Products/Applications/Runner.app"
    with (app / "Info.plist").open("rb") as source:
        info = plistlib.load(source)
    if (
        info["CFBundleIdentifier"],
        info["CFBundleShortVersionString"],
        info["CFBundleVersion"],
    ) != (BUNDLE_ID, version, build_number):
        raise ValueError(f"{app} does not match {BUNDLE_ID} {version}+{build_number}")

    executable = info["CFBundleExecutable"]
    dsyms = IOS_ARCHIVE / "dSYMs"
    main_dsym = dsyms / "Runner.app.dSYM/Contents/Resources/DWARF" / executable
    app_uuids = macho_uuids(app / executable)
    if not app_uuids or app_uuids != macho_uuids(main_dsym):
        raise ValueError(f"Runner dSYM UUIDs do not match {app / executable}")
    aot_binary = app / "Frameworks/App.framework/App"
    (dart_uuids,) = dart_files.values()
    if macho_uuids(aot_binary) != dart_uuids:
        raise ValueError(f"Dart symbols do not match {aot_binary}")

    native = {
        path: debug_ids(path)
        for path in sorted(dsyms.glob("*.dSYM/Contents/Resources/DWARF/*"))
        if path.is_file()
    }
    upload_debug_files("iOS Dart symbols", dart_files)
    upload_debug_files("iOS archive dSYMs", native)


def main(platform, version, build_number):
    dart_dir = Path("build/debug-info") / platform / f"{version}+{build_number}"
    dart_files = [dart_dir / f"app.{arch}.symbols" for arch in DART_ARCHITECTURES[platform]]
    for path in dart_files:
        if not path.is_file() or path.stat().st_size == 0:
            raise ValueError(f"Dart symbol file is missing or empty: {path}")

    dart_ids = {path: debug_ids(path) for path in dart_files}
    if platform == "android":
        upload_android(dart_ids)
    else:
        upload_ios(version, build_number, dart_ids)

    # Keep the release open until it is promoted out of Play testing or TestFlight.
    subprocess.run(["sentry-cli", "releases", "new", os.environ["SENTRY_RELEASE"]], check=True)


if __name__ == "__main__":
    try:
        main(*sys.argv[1:])
    except (BadZipFile, KeyError, OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Sentry symbol upload failed: {error}")
