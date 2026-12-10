"""Checks that an old/mismatched build cannot be delivered as a new release.

Fixtures contain mock executables and do not establish native code validity.
"""
import importlib.util
import plistlib
import tempfile
import unittest
import zipfile
from pathlib import Path

spec = importlib.util.spec_from_file_location("release", Path(__file__).resolve().parents[1] / "scripts/verify-ios-release.py")
release = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release)


class ReleasePackageTests(unittest.TestCase):
    def package(self, app_version="1.20.0", widget_version="1.20.0", widget=True, widget_build="14", binary=True):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        path = Path(directory.name) / "release.ipa"
        with zipfile.ZipFile(path, "w") as archive:
            products = [("Payload/ELEKTROVOLT.app/", "pl.elektrovolt.serwis.kamil", app_version, "14")]
            if widget:
                products.append(("Payload/ELEKTROVOLT.app/PlugIns/ELEKTROVOLTWidget.appex/", "pl.elektrovolt.serwis.kamil.widget", widget_version, widget_build))
            for prefix, identifier, version, build in products:
                info = {"CFBundleShortVersionString": version, "CFBundleVersion": build, "CFBundleIdentifier": identifier, "CFBundleExecutable": "mock-binary"}
                archive.writestr(prefix + "Info.plist", plistlib.dumps(info))
                if binary:
                    archive.writestr(prefix + "mock-binary", b"fixture-not-real-code")
        return path

    def test_matching_app_and_widget_metadata(self):
        self.assertEqual(len(release.verify_ipa(self.package(), "1.20.0")), 2)

    def test_reject_old_application(self):
        with self.assertRaisesRegex(ValueError, "wersja"):
            release.verify_ipa(self.package(app_version="1.5.0"), "1.20.0")

    def test_reject_old_widget(self):
        with self.assertRaisesRegex(ValueError, "wersja"):
            release.verify_ipa(self.package(widget_version="1.5.0"), "1.20.0")

    def test_reject_missing_extension(self):
        with self.assertRaisesRegex(ValueError, "Brak aplikacji lub rozszerzenia"):
            release.verify_ipa(self.package(widget=False), "1.20.0")

    def test_reject_mismatched_build_numbers(self):
        with self.assertRaisesRegex(ValueError, "różne numery"):
            release.verify_ipa(self.package(widget_build="13"), "1.20.0")

    def test_reject_source_only_archive(self):
        with self.assertRaisesRegex(ValueError, "pliku wykonywalnego"):
            release.verify_ipa(self.package(binary=False), "1.20.0")


if __name__ == "__main__":
    unittest.main()
