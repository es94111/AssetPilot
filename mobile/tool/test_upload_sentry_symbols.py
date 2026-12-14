import json
import os
from pathlib import Path
import plistlib
import subprocess
from tempfile import TemporaryDirectory
from unittest import TestCase, main
from unittest.mock import patch
from zipfile import ZipFile

import upload_sentry_symbols as uploader


SCRIPT = Path(__file__).with_name("upload_sentry_symbols.sh").resolve()
VERSION = "6.17.0"
BUILD = "123"
RELEASE = f"{uploader.BUNDLE_ID}@{VERSION}+{BUILD}"


class UploadSentrySymbolsTest(TestCase):
    def setUp(self):
        work = self.enterContext(TemporaryDirectory())
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(work)
        Path("pubspec.yaml").touch()
        self.enterContext(patch.dict(os.environ, {"SENTRY_RELEASE": RELEASE}))

    def dart_symbols(self, platform):
        directory = Path("build/debug-info") / platform / f"{VERSION}+{BUILD}"
        directory.mkdir(parents=True)
        for architecture in uploader.DART_ARCHITECTURES[platform]:
            (directory / f"app.{architecture}.symbols").write_bytes(b"dart fixture")
        return directory

    def android_bundle(
        self, *, include_mapping=True, include_native=True, include_dif=True, extra_abi=False,
    ):
        uploader.ANDROID_BUNDLE.parent.mkdir(parents=True)
        with ZipFile(uploader.ANDROID_BUNDLE, "w") as bundle:
            for abi in uploader.ANDROID_ABIS.values():
                bundle.writestr(f"base/lib/{abi}/libapp.so", b"aot fixture")
            if extra_abi:
                bundle.writestr("base/lib/x86_64/libstandin.so", b"foreign ABI")
            if include_mapping:
                bundle.writestr(
                    f"{uploader.ANDROID_METADATA}obfuscation/proguard.map",
                    "# pg_map_id: FOO\n# pg_map_id: B8C9D00\nOriginal -> a:\n",
                )
            if include_native:
                bundle.writestr("base/lib/arm64-v8a/libstandin.so", b"shipped native fixture")
            if include_native and include_dif:
                bundle.writestr(
                    f"{uploader.ANDROID_METADATA}debugsymbols/arm64-v8a/libstandin.so.dbg",
                    b"ndk fixture",
                )

    def ios_archive(self, **overrides):
        app = uploader.IOS_ARCHIVE / "Products/Applications/Runner.app"
        dsym = uploader.IOS_ARCHIVE / "dSYMs/Runner.app.dSYM/Contents/Resources/DWARF"
        app.mkdir(parents=True)
        dsym.mkdir(parents=True)
        app.joinpath("Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": uploader.BUNDLE_ID,
            "CFBundleShortVersionString": VERSION,
            "CFBundleVersion": BUILD,
            "CFBundleExecutable": "Runner",
            **overrides,
        }))
        app.joinpath("Runner").write_bytes(b"macho fixture")
        dsym.joinpath("Runner").write_bytes(b"dsym fixture")

    def commands(self, *, fail_on=None):
        def run(args, **kwargs):
            if fail_on and fail_on(args):
                raise subprocess.CalledProcessError(1, args)
            return subprocess.CompletedProcess(args, 0, stdout="")
        return self.enterContext(patch.object(uploader.subprocess, "run", side_effect=run))

    def fixture_ids(self, *, mismatch=False, native_mismatch=False):
        def inspect(path):
            if path.name == "libapp.so" and not mismatch:
                for target, abi in uploader.ANDROID_ABIS.items():
                    if path.parent.name == abi:
                        return {f"app.{target}.symbols"}, True
            if path.name == "libstandin.so.dbg" and not native_mismatch:
                return {"libstandin.so"}, True
            return {path.name}, True
        return self.enterContext(patch.object(uploader, "inspect_debug_file", side_effect=inspect))

    def test_without_token_works_for_both_platforms(self):
        env = os.environ.copy()
        env.pop("SENTRY_AUTH_TOKEN", None)
        for platform in ("android", "ios"):
            with self.subTest(platform=platform):
                result = subprocess.run(
                    [str(SCRIPT), platform, VERSION, BUILD],
                    env=env, check=True, capture_output=True, text=True,
                )
                self.assertIn("skipping Sentry symbol upload", result.stdout)

    def test_android_uploads_both_abis_and_bundle_metadata(self):
        self.dart_symbols("android")
        self.android_bundle()
        self.fixture_ids()
        commands = self.commands()
        uploader.main("android", VERSION, BUILD)
        arm, arm64, ndk, mapping, release = [call.args[0] for call in commands.call_args_list]
        self.assertTrue(arm[-1].endswith("/app.android-arm.symbols"))
        self.assertTrue(arm64[-1].endswith("/app.android-arm64.symbols"))
        self.assertIn("--require-all", arm)
        self.assertIn("--no-sources", arm)
        self.assertIn("--wait", arm)
        self.assertTrue(ndk[-1].endswith("/libstandin.so.dbg"))
        self.assertEqual(
            mapping[1:4], ["upload-proguard", "--uuid", "c74fde19-2c0d-3082-81d0-96047da596b5"],
        )
        self.assertEqual(release, ["sentry-cli", "releases", "new", RELEASE])

    def test_android_requires_each_dart_abi(self):
        directory = self.dart_symbols("android")
        directory.joinpath("app.android-arm64.symbols").write_bytes(b"")
        commands = self.commands()
        with self.assertRaisesRegex(ValueError, "arm64.symbols"):
            uploader.main("android", VERSION, BUILD)
        commands.assert_not_called()

    def test_android_requires_r8_mapping_from_bundle(self):
        self.dart_symbols("android")
        self.android_bundle(include_mapping=False)
        self.fixture_ids()
        commands = self.commands()
        with self.assertRaises(KeyError):
            uploader.main("android", VERSION, BUILD)
        commands.assert_not_called()

    def test_android_rejects_aab_with_unexpected_architecture(self):
        self.dart_symbols("android")
        self.android_bundle(extra_abi=True)
        self.fixture_ids()
        commands = self.commands()
        with self.assertRaisesRegex(ValueError, "x86_64"):
            uploader.main("android", VERSION, BUILD)
        commands.assert_not_called()

    def test_android_rejects_dart_symbols_from_a_different_build(self):
        self.dart_symbols("android")
        self.android_bundle()
        self.fixture_ids(mismatch=True)
        commands = self.commands()
        with self.assertRaisesRegex(ValueError, "do not match the AAB"):
            uploader.main("android", VERSION, BUILD)
        commands.assert_not_called()

    def test_required_debug_file_cannot_be_a_stripped_elf(self):
        result = subprocess.CompletedProcess(
            [], 1, stdout=json.dumps({
                "type": "elf",
                "variants": [{"debug_id": uploader.NIL_DEBUG_ID}],
                "features": "symtab",
            }),
        )
        with patch.object(uploader.subprocess, "run", return_value=result):
            file = Path("libstripped.so.dbg")
            self.assertEqual(uploader.inspect_debug_file(file), (set(), False))
            with self.assertRaises(ValueError):
                uploader.debug_ids(file)

    def test_android_with_prestripped_ndk_libraries(self):
        self.dart_symbols("android")
        self.android_bundle(include_native=False)
        self.fixture_ids()
        commands = self.commands()
        uploader.main("android", VERSION, BUILD)
        self.assertEqual(commands.call_count, 4)

    def test_android_cannot_continue_after_ndk_or_r8_upload_failure(self):
        self.dart_symbols("android")
        self.android_bundle()
        self.fixture_ids()
        for failing_argument in ("libstandin.so.dbg", "upload-proguard"):
            with self.subTest(failing_argument=failing_argument):
                with patch.object(uploader.subprocess, "run") as commands:
                    def run(args, **kwargs):
                        if any(arg.endswith(failing_argument) for arg in args):
                            failure = subprocess.CompletedProcess(args, 1, stdout="Error: uploading failed\n")
                            if kwargs.get("check"):
                                failure.check_returncode()
                            return failure
                        return subprocess.CompletedProcess(args, 0, stdout="")
                    commands.side_effect = run
                    with self.assertRaises(subprocess.CalledProcessError):
                        uploader.main("android", VERSION, BUILD)
                    self.assertFalse(any("releases" in call.args[0] for call in commands.call_args_list))

    def test_ios_rejects_archive_version_mismatch(self):
        self.dart_symbols("ios")
        self.ios_archive(CFBundleVersion="122")
        self.fixture_ids()
        commands = self.commands()
        with self.assertRaisesRegex(ValueError, "does not match"):
            uploader.main("ios", VERSION, BUILD)
        commands.assert_not_called()

    def test_ios_requires_matching_runner_dsym(self):
        self.dart_symbols("ios")
        self.ios_archive()
        self.fixture_ids()
        with patch.object(uploader, "macho_uuids", side_effect=[{"a"}, {"b"}]):
            commands = self.commands()
            with self.assertRaisesRegex(ValueError, "UUIDs do not match"):
                uploader.main("ios", VERSION, BUILD)
            commands.assert_not_called()

    def test_ios_uses_only_dsyms_from_the_matching_archive(self):
        self.dart_symbols("ios")
        self.ios_archive()
        self.fixture_ids()
        self.enterContext(patch.object(
            uploader, "macho_uuids",
            side_effect=[{"runner"}, {"runner"}, {"app.ios-arm64.symbols"}],
        ))
        commands = self.commands()
        uploader.main("ios", VERSION, BUILD)
        dart, dsym, release = [call.args[0] for call in commands.call_args_list]
        self.assertIn("app.ios-arm64.symbols", dart)
        self.assertTrue(dsym[-1].endswith("/Runner.app.dSYM/Contents/Resources/DWARF/Runner"))
        self.assertIn("--require-all", dsym)
        self.assertEqual(release, ["sentry-cli", "releases", "new", RELEASE])


    def test_android_falls_back_to_the_shipped_elf_without_separate_symbols(self):
        self.dart_symbols("android")
        self.android_bundle(include_dif=False)
        self.fixture_ids()
        commands = self.commands()
        uploader.main("android", VERSION, BUILD)
        self.assertTrue(commands.call_args_list[2].args[0][-1].endswith("/base/lib/arm64-v8a/libstandin.so"))

    def test_android_rejects_native_symbols_for_a_different_library(self):
        self.dart_symbols("android")
        self.android_bundle()
        self.fixture_ids(native_mismatch=True)
        commands = self.commands()
        with self.assertRaisesRegex(ValueError, "Native symbols do not match"):
            uploader.main("android", VERSION, BUILD)
        commands.assert_not_called()

    def test_ios_rejects_dart_symbols_for_a_different_archive(self):
        self.dart_symbols("ios")
        self.ios_archive()
        self.fixture_ids()
        with patch.object(uploader, "macho_uuids", side_effect=[{"runner"}, {"runner"}, {"older"}]):
            commands = self.commands()
            with self.assertRaisesRegex(ValueError, "Dart symbols do not match"):
                uploader.main("ios", VERSION, BUILD)
            commands.assert_not_called()

    def test_retry_allows_one_exact_previously_processed_file(self):
        status = (
            "> Nothing to upload, all files are on the server\n"
            "Error: Some symbols could not be found!\n"
            "The following symbols are still missing:\n"
            "  dart-id\n"
        )
        old = Path("previous.symbols")
        new = Path("new.symbols")
        with patch.object(uploader.subprocess, "run", side_effect=[
            subprocess.CompletedProcess([], 1, stdout=status),
            subprocess.CompletedProcess([], 0, stdout="> File processing complete.\n"),
        ]) as commands:
            uploader.upload_debug_files("Dart symbols", {old: {"dart-id"}, new: {"new-id"}})
            self.assertEqual([call.args[0][-1] for call in commands.call_args_list], [str(old), str(new)])


if __name__ == "__main__":
    main()
