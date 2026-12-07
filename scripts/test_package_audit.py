"""Regression tests for the offline package auditor; no network access."""

import hashlib
import json
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
import warnings
import zipfile

sys.dont_write_bytecode = True

import package_audit as audit


class MetadataPackage:
    def __init__(self, entries):
        self.entries = entries

    def infolist(self):
        return self.entries


class PackageAuditTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="moonjmes-package-tests-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.run_git("init", "-q")
        self.source = {
            "moon.mod": b'name = "sample/module"\nversion = "1.2.3"\n',
            "README.md": b"Package documentation\n",
            "lib/source.mbt": b"// Source text\n",
        }
        for name, content in self.source.items():
            target = self.root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(content)
        (self.root / ".gitignore").write_text("_build/\n", encoding="utf-8")
        self.run_git("add", "--", "moon.mod", "README.md", "lib/source.mbt", ".gitignore")
        self.run_git("-c", "user.name=Package Audit Test", "-c", "user.email=audit@example.invalid", "commit", "-qm", "fixture")
        self.sha = self.run_git("rev-parse", "HEAD").decode("ascii").strip()
        self.archive = self.root / "_build/publish/sample-module-1.2.3.zip"
        self.make_archive()
        self.receipt = self.root / "_build/audit-result.json"

    def run_git(self, *args):
        result = subprocess.run(
            ["git", "-C", str(self.root), *args],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False, timeout=20,
        )
        self.assertEqual(result.returncode, 0, result.stderr.decode("utf-8", errors="replace"))
        return result.stdout

    def make_archive(self, contents=None, extra=()):
        self.archive.parent.mkdir(parents=True, exist_ok=True)
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", UserWarning)
            with zipfile.ZipFile(self.archive, "w", zipfile.ZIP_DEFLATED) as package:
                for name, content in (self.source if contents is None else contents).items():
                    package.writestr(name, content)
                for name, content in extra:
                    if isinstance(name, str):
                        # ZipInfo normalizes backslashes on Windows; preserve hostile
                        # raw member names so the reader is tested on the actual ZIP.
                        entry = zipfile.ZipInfo(name)
                        entry.filename = name
                        entry.orig_filename = name
                    else:
                        entry = name
                    package.writestr(entry, content)

    def check(self, **options):
        return audit.audit_package(self.root, receipt=self.receipt, **options)

    def assert_failed(self, report, reason=None):
        self.assertEqual(report["status"], "failed")
        if reason is not None:
            self.assertIn(reason, report["error"])
        if self.receipt.exists():
            self.assertEqual(json.loads(self.receipt.read_text(encoding="utf-8"))["status"], "failed")

    def test_default_archive_and_source_are_bound_to_the_committed_manifest(self):
        report = self.check()
        self.assertEqual(report["status"], "passed")
        self.assertEqual(report["source"], self.sha)
        self.assertEqual((report["name"], report["version"]), ("sample/module", "1.2.3"))
        self.assertEqual(report["files"], 3)
        self.assertEqual(report["sha256"], hashlib.sha256(self.archive.read_bytes()).hexdigest())
        extracted = Path(report["extracted"])
        self.assertEqual(extracted.parent.parent, self.root / "_build/package-audits")
        self.assertEqual((extracted / "README.md").read_bytes(), self.source["README.md"])
        self.assertIsNone(report["installed"])
        self.assertEqual(json.loads(self.receipt.read_text(encoding="utf-8")), report)
        # Working-tree edits cannot redefine the source identity or package contents.
        (self.root / "moon.mod").write_text('name = "other/module"\nversion = "9.9.9"\n', encoding="utf-8")
        self.assertEqual(self.check()["status"], "passed")

    def test_utf8_source_can_use_crlf_in_the_archive(self):
        self.make_archive({name: text.replace(b"\n", b"\r\n") for name, text in self.source.items()})
        self.assertEqual(self.check()["status"], "passed")

    def test_source_blob_batch_preserves_binary_frame_and_duplicate_oids(self):
        binary = b"\x00a\n\xff\r\n"
        path = self.root / "frame.bin"
        path.write_bytes(binary)
        oid = self.run_git("hash-object", "-w", str(path)).decode().strip()
        self.assertEqual(list(audit.source_blobs(self.root, [oid, oid])), [binary, binary])

    def test_source_blob_batch_rejects_invalid_metadata_and_framing(self):
        oid = "a" * 40
        header = oid.encode() + b" blob 1\n"
        for response in (header + b"x", header + b"x!", header + b"x\nextra", b"b" + header[1:] + b"x\n"):
            with self.subTest(response=response), mock.patch.object(audit, "git", side_effect=[header, response]):
                with self.assertRaisesRegex(audit.AuditError, "response"):
                    list(audit.source_blobs(self.root, [oid]))
        for metadata in (b"", oid.encode() + b" missing\n", oid.encode() + b" tree 1\n"):
            with self.subTest(metadata=metadata), mock.patch.object(audit, "git", return_value=metadata) as git:
                with self.assertRaisesRegex(audit.AuditError, "metadata"):
                    list(audit.source_blobs(self.root, [oid]))
                self.assertEqual(git.call_count, 1)

    def test_binary_comparison_preserves_bytes(self):
        self.assertEqual(audit.comparable(b"\xff\r\n"), b"\xff\r\n")
        self.assertEqual(audit.comparable(b"text\r\n"), b"text\n")
        self.assertEqual(audit.comparable(b"binary\0\r\n"), b"binary\0\r\n")

    def test_manifest_requires_one_simple_quoted_assignment_per_field(self):
        invalid = [
            b'name = "one/pkg"\nname = "two/pkg"\nversion = "1.0.0"\n',
            b'name = "one/pkg"\nversion = "1.0.0"\nversion = "2.0.0"\n',
            b"name = 'one/pkg'\nversion = \"1.0.0\"\n",
            b'name = "../pkg"\nversion = "1.0.0"\n',
            b'name = "one/pkg"\nversion = "../../other"\n',
            b'name = "one/pkg"\n',
            b'name = "one/pa\\ck"\nversion = "1.0.0"\n',
        ]
        for data in invalid:
            with self.subTest(data=data), self.assertRaises(audit.AuditError):
                audit.manifest_identity(data)
        self.assertEqual(
            audit.manifest_identity(b'// name = "ignored/x"\nname = "one/pkg" // comment\nversion = "1.2.3-rc.1+build.2"\n'),
            ("one/pkg", "1.2.3-rc.1+build.2"),
        )

    def test_missing_and_abbreviated_source_are_rejected(self):
        for source in ["0" * 40, self.sha[:7], "HEAD", "--help"]:
            with self.subTest(source=source):
                self.assert_failed(self.check(source=source))

    def test_unknown_source_writes_a_unique_failed_default_receipt(self):
        report = audit.audit_package(self.root, source="0" * 40)
        self.assertEqual(report["status"], "failed")
        receipt = Path(report["receipt"])
        self.assertEqual(receipt.name, "summary.json")
        self.assertEqual(json.loads(receipt.read_text(encoding="utf-8"))["status"], "failed")

    def test_missing_source_file_fails(self):
        self.make_archive({key: value for key, value in self.source.items() if key != "README.md"})
        self.assert_failed(self.check(), "missing source file")

    def test_changed_file_and_untracked_extra_are_rejected_without_contents(self):
        contents = {**self.source, "README.md": b"SENSITIVE_CONTENT_NEVER_PRINT"}
        self.make_archive(contents)
        report = self.check()
        self.assert_failed(report, "differs from source")
        self.assertNotIn("SENSITIVE_CONTENT", json.dumps(report))
        self.make_archive(extra=[("unexpected.txt", b"SENSITIVE_CONTENT_NEVER_PRINT")])
        report = self.check()
        self.assert_failed(report, "unexpected file")
        self.assertNotIn("SENSITIVE_CONTENT", json.dumps(report))

    def test_hidden_and_credential_paths_are_rejected(self):
        for name in [".gitignore", ".git/config", ".tools/token", "_build/log", "nested/credentials.json", "scripts/__pycache__/cached.pyc"]:
            with self.subTest(name=name):
                self.make_archive(extra=[(name, b"private")])
                self.assert_failed(self.check(), "Unsafe package path")

    def test_traversal_and_windows_ambiguous_paths_are_rejected(self):
        for name in ["../escape", "/absolute", "a/../escape", "a//b", "a\\b",
                     "C:/absolute", "C:relative", "file:stream", "CON.txt", "nested/name.", "nested/name "]:
            with self.subTest(name=name):
                self.make_archive(extra=[(name, b"private")])
                self.assert_failed(self.check(), "Unsafe package path")
        self.assertFalse((self.root.parent / "escape").exists())

    def test_duplicate_and_case_colliding_archive_members_fail(self):
        for name in ["README.md", "readme.md"]:
            with self.subTest(name=name):
                self.make_archive(extra=[(name, self.source["README.md"])])
                self.assert_failed(self.check(), "case-colliding")
        self.make_archive(extra=[("branch", b"x"), ("branch/child", b"y")])
        self.assert_failed(self.check(), "path collision")

    def test_symlink_and_directory_zip_members_fail(self):
        symbolic = zipfile.ZipInfo("link")
        symbolic.create_system = 3
        symbolic.external_attr = (stat.S_IFLNK | 0o777) << 16
        self.make_archive(extra=[(symbolic, b"/outside")])
        self.assert_failed(self.check(), "regular unencrypted file")
        self.make_archive(extra=[("directory/", b"")])
        self.assert_failed(self.check())

    def test_corrupt_zip_retires_previous_success_and_writes_failure(self):
        self.assertEqual(self.check()["status"], "passed")
        self.archive.write_bytes(b"not a zip")
        report = self.check()
        self.assert_failed(report, "readable supported ZIP")
        self.assertEqual(json.loads(self.receipt.read_text(encoding="utf-8"))["status"], "failed")

    def test_corrupt_deflate_writes_a_failed_receipt(self):
        self.assertEqual(self.check()["status"], "passed")
        with zipfile.ZipFile(self.archive) as package:
            entry = package.getinfo("README.md")
            self.assertEqual(entry.compress_type, zipfile.ZIP_DEFLATED)
        raw = bytearray(self.archive.read_bytes())
        offset = entry.header_offset + 30
        name_length = int.from_bytes(raw[entry.header_offset + 26:entry.header_offset + 28], "little")
        extra_length = int.from_bytes(raw[entry.header_offset + 28:entry.header_offset + 30], "little")
        # DEFLATE BTYPE=3 is reserved and raises zlib.error before CRC validation.
        raw[offset + name_length + extra_length] = 7
        self.archive.write_bytes(raw)
        self.assert_failed(self.check(), "Cannot decode ZIP member")

    def test_unsafe_receipt_cannot_overwrite_source_archive_or_installed_files(self):
        readme = self.root / "README.md"
        original = readme.read_bytes()
        report = audit.audit_package(self.root, receipt=readme)
        self.assertEqual(report["status"], "failed")
        self.assertIsNone(report["receipt"])
        self.assertEqual(readme.read_bytes(), original)
        outside = self.root / "source.json"
        outside.write_text("preserve", encoding="utf-8")
        report = audit.audit_package(self.root, receipt=outside)
        self.assertEqual(report["status"], "failed")
        self.assertEqual(outside.read_text(encoding="utf-8"), "preserve")
        alias = self.root / "_build/archive.json"
        alias.write_bytes(self.archive.read_bytes())
        archive_before = alias.read_bytes()
        report = audit.audit_package(self.root, archive=alias, receipt=alias)
        self.assertEqual(report["status"], "failed")
        self.assertEqual(alias.read_bytes(), archive_before)
        installed = self.root / "_build/installed"
        installed.mkdir()
        nested_receipt = installed / "receipt.json"
        nested_receipt.write_text("installed content", encoding="utf-8")
        report = audit.audit_package(self.root, installed=installed, receipt=nested_receipt)
        self.assertEqual(report["status"], "failed")
        self.assertEqual(nested_receipt.read_text(encoding="utf-8"), "installed content")

    def test_installed_ancestor_reparse_is_refused_before_opening_files(self):
        installed = self.root / "_build/namespace/dependency"
        installed.mkdir(parents=True)
        original_lstat = Path.lstat

        def inspect(path, *args, **kwargs):
            result = original_lstat(path, *args, **kwargs)
            if path == installed.parent:
                return type("ReparseStat", (), {
                    "st_mode": result.st_mode, "st_file_attributes": 0x400,
                })()
            return result

        with mock.patch.object(Path, "lstat", inspect):
            with mock.patch.object(audit, "read_regular_file", wraps=audit.read_regular_file) as read:
                with self.assertRaisesRegex(audit.AuditError, "Links and reparse points"):
                    audit.verify_installed(installed, {"file": b"not read"})
                read.assert_not_called()

    def test_metadata_limits_run_before_reading_member_contents(self):
        huge = zipfile.ZipInfo("huge.txt")
        huge.file_size = audit.MAX_FILE_BYTES + 1
        with self.assertRaisesRegex(audit.AuditError, "per-file"):
            audit.zip_members(MetadataPackage([huge]))
        many = [zipfile.ZipInfo(f"file-{i}") for i in range(audit.MAX_FILES + 1)]
        with self.assertRaisesRegex(audit.AuditError, "file-count"):
            audit.zip_members(MetadataPackage(many))
        total = [zipfile.ZipInfo(f"file-{i}") for i in range(9)]
        for entry in total:
            entry.file_size = audit.MAX_FILE_BYTES
        with self.assertRaisesRegex(audit.AuditError, "total uncompressed"):
            audit.zip_members(MetadataPackage(total))
        encrypted = zipfile.ZipInfo("encrypted.txt")
        encrypted.flag_bits = 1
        with self.assertRaisesRegex(audit.AuditError, "unencrypted"):
            audit.zip_members(MetadataPackage([encrypted]))

    def test_oversized_archive_is_rejected_before_zip_parsing(self):
        with mock.patch.object(audit, "MAX_ARCHIVE_BYTES", 10):
            self.assert_failed(self.check(), "size bound")

    def test_installed_content_matches_the_archive_exactly(self):
        report = self.check()
        installed = Path(report["extracted"])
        report = self.check(installed=installed)
        self.assertEqual(report["status"], "passed")
        self.assertIsNone(report["extracted"])
        self.assertEqual(report["installed"], str(installed))
        (installed / "README.md").write_bytes(b"Package documentation\r\n")
        self.assert_failed(self.check(installed=installed), "Installed file differs")

    def test_installed_missing_and_extra_files_fail(self):
        installed = Path(self.check()["extracted"])
        (installed / "README.md").unlink()
        self.assert_failed(self.check(installed=installed), "file set differs")
        (installed / "README.md").write_bytes(self.source["README.md"])
        (installed / "extra.txt").write_bytes(b"unexpected")
        self.assert_failed(self.check(installed=installed), "file set differs")

    def test_installed_links_are_refused_before_reading(self):
        installed = Path(self.check()["extracted"])
        alias = self.root / "installed-alias"
        try:
            alias.symlink_to(installed, target_is_directory=True)
        except (OSError, NotImplementedError):
            self.skipTest("OS does not permit creating symbolic links")
        self.assert_failed(self.check(installed=alias), "Links and reparse")
        (installed / "README.md").unlink()
        (installed / "README.md").symlink_to(self.root / "README.md")
        self.assert_failed(self.check(installed=installed), "Links and reparse")

    def test_windows_reparse_flag_is_refused_even_for_a_directory_mode(self):
        info = mock.Mock(st_mode=stat.S_IFDIR | 0o755, st_file_attributes=0x400)
        self.assertTrue(audit.is_link(info))

    def test_atomic_receipt_failure_cannot_leave_a_previous_success(self):
        self.assertEqual(self.check()["status"], "passed")
        with mock.patch.object(audit.os, "replace", side_effect=OSError("simulated replace failure")):
            report = self.check()
        self.assertEqual(report["status"], "failed")
        self.assertIn("Cannot publish audit receipt", report["error"])
        self.assertFalse(self.receipt.exists())
        self.assertEqual(list(self.receipt.parent.glob(self.receipt.name + ".*.tmp")), [])

    def test_command_emits_one_summary_and_a_failure_exit_code(self):
        script = Path(__file__).with_name("verify-package.py")
        result = subprocess.run(
            [sys.executable, "-B", str(script), "--receipt", str(self.receipt)],
            cwd=self.root, capture_output=True, text=True, encoding="utf-8", timeout=30,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(result.stdout.splitlines()), 1)
        report = json.loads(result.stdout.split("PACKAGE_AUDIT_SUMMARY ", 1)[1])
        self.assertEqual(report["status"], "passed")
        self.archive.write_bytes(b"invalid")
        failed = subprocess.run(
            [sys.executable, "-B", str(script), "--receipt", str(self.receipt)],
            cwd=self.root, capture_output=True, text=True, encoding="utf-8", timeout=30,
        )
        self.assertEqual(failed.returncode, 1)
        self.assertEqual(len(failed.stdout.splitlines()), 1)
        self.assertEqual(json.loads(failed.stdout.split("PACKAGE_AUDIT_SUMMARY ", 1)[1])["status"], "failed")


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.loadTestsFromModule(sys.modules[__name__])
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    skipped = len(result.skipped)
    passed = result.testsRun - len(result.failures) - len(result.errors) - skipped
    print("PACKAGE_AUDIT_TEST_SUMMARY " + json.dumps({
        "tests": result.testsRun, "passed": passed, "skipped": skipped,
    }, separators=(",", ":")))
    raise SystemExit(0 if result.wasSuccessful() and result.testsRun else 1)
