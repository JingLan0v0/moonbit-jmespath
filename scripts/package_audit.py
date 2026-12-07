"""Offline integrity checks for MoonJMES source and Mooncakes archives."""

from __future__ import annotations

import hashlib
import json
import lzma
import os
from pathlib import Path
import re
import stat
import subprocess
import tempfile
import uuid
import zipfile
import zlib

MAX_ARCHIVE_BYTES = 32 * 1024 * 1024
MAX_FILES = 4096
MAX_FILE_BYTES = 8 * 1024 * 1024
MAX_TOTAL_BYTES = 64 * 1024 * 1024
BLOCKED_PARTS = {"credentials", "credentials.json", "_build", "target", "__pycache__"}
DEVICE_NAME = re.compile(r"^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$", re.IGNORECASE)
VERSION = re.compile(r"\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?")
MODULE_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9][A-Za-z0-9_.-]*")


class AuditError(Exception):
    """A bounded diagnostic that never includes file contents."""


def absolute_path(root: Path, value: str | Path) -> Path:
    path = Path(value)
    return Path(os.path.abspath(path if path.is_absolute() else root / path))


def is_link(info: os.stat_result) -> bool:
    return stat.S_ISLNK(info.st_mode) or bool(
        getattr(info, "st_file_attributes", 0)
        & getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0x400)
    )


def checked_stat(path: Path) -> os.stat_result:
    try:
        info = path.lstat()
    except OSError as exc:
        raise AuditError(f"Cannot inspect path: {path}") from exc
    if is_link(info):
        raise AuditError(f"Links and reparse points are refused: {path}")
    return info


def ensure_directory(path: Path) -> None:
    """Create directories without accepting a preexisting linked ancestor."""
    for part in reversed([path, *path.parents]):
        if part.exists() or part.is_symlink():
            if not stat.S_ISDIR(checked_stat(part).st_mode):
                raise AuditError(f"Expected a directory: {part}")
        else:
            try:
                part.mkdir()
            except OSError as exc:
                raise AuditError(f"Cannot create directory: {part}") from exc


def require_directory_chain(path: Path) -> None:
    """Inspect existing ancestors without creating or following directories."""
    for part in reversed([path, *path.parents]):
        if not stat.S_ISDIR(checked_stat(part).st_mode):
            raise AuditError(f"Expected a directory: {part}")


def read_regular_file(path: Path, cap: int) -> bytes:
    before = checked_stat(path)
    if not stat.S_ISREG(before.st_mode) or before.st_size > cap:
        raise AuditError(f"File is non-regular or exceeds its size bound: {path}")
    flags = os.O_RDONLY | getattr(os, "O_BINARY", 0) | getattr(os, "O_NOFOLLOW", 0)
    try:
        descriptor = os.open(path, flags)
        with os.fdopen(descriptor, "rb") as stream:
            opened = os.fstat(stream.fileno())
            if (
                not stat.S_ISREG(opened.st_mode)
                or is_link(opened)
                or (before.st_dev, before.st_ino) != (opened.st_dev, opened.st_ino)
            ):
                raise AuditError(f"File changed during inspection: {path}")
            data = stream.read(cap + 1)
    except OSError as exc:
        raise AuditError(f"Cannot read regular file: {path}") from exc
    if len(data) > cap:
        raise AuditError(f"File exceeds its size bound: {path}")
    return data


def git(root: Path, *args: str, input: bytes | None = None) -> bytes:
    try:
        result = subprocess.run(
            ["git", "-C", str(root), *args],
            input=input,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=False,
            timeout=30,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise AuditError("Could not read Git source metadata") from exc
    if result.returncode:
        raise AuditError(f"Git source lookup failed ({args[0]})")
    return result.stdout


def source_commit(root: Path, requested: str | None) -> str:
    revision = requested if requested is not None else git(root, "rev-parse", "HEAD").decode("ascii").strip()
    if re.fullmatch(r"[0-9a-fA-F]{40}", revision) is None:
        raise AuditError("Source must be a complete 40-character commit SHA")
    revision = revision.lower()
    resolved = git(root, "rev-parse", "--verify", revision + "^{commit}").decode("ascii").strip()
    if resolved != revision:
        raise AuditError("Source must identify a commit")
    return revision


def source_tree(root: Path, revision: str) -> dict[str, str]:
    files = {}
    for record in git(root, "ls-tree", "-r", "-z", "--full-tree", revision).split(b"\0"):
        if not record:
            continue
        try:
            header, raw_name = record.split(b"\t", 1)
            mode, kind, blob = header.decode("ascii").split(" ")
            name = raw_name.decode("utf-8")
        except (ValueError, UnicodeError) as exc:
            raise AuditError("Invalid source tree entry") from exc
        if any(part.startswith(".") for part in name.split("/")):
            continue
        if kind != "blob" or mode not in {"100644", "100755"}:
            raise AuditError(f"Non-regular source entry: {name}")
        validate_member_name(name)
        files[name] = blob
    if not files or len(files) > MAX_FILES:
        raise AuditError("Source tree is empty or exceeds the file-count bound")
    validate_name_set(files)
    return files


def source_blob(root: Path, blob: str) -> bytes:
    size = int(git(root, "cat-file", "-s", blob))
    if size > MAX_FILE_BYTES:
        raise AuditError("Source blob exceeds the per-file bound")
    return git(root, "cat-file", "blob", blob)


def source_blobs(root: Path, blobs: list[str]):
    if any(re.fullmatch(r"[0-9a-f]{40}", blob) is None for blob in blobs):
        raise AuditError("Invalid source blob identifier")
    queries = "".join(blob + "\n" for blob in blobs).encode("ascii")
    args = ("--no-replace-objects", "cat-file")
    headers = git(root, *args, "--batch-check", input=queries)
    lines = headers.splitlines(keepends=True)
    if len(lines) != len(blobs):
        raise AuditError("Incomplete Git blob metadata")
    sizes = []
    for blob, line in zip(blobs, lines):
        match = re.fullmatch(rb"([0-9a-f]{40}) blob ([0-9]{1,20})\n", line)
        if match is None or match[1] != blob.encode("ascii"):
            raise AuditError("Invalid Git blob metadata")
        size = int(match[2])
        if size > MAX_FILE_BYTES:
            raise AuditError("Source blob exceeds the per-file bound")
        sizes.append(size)
    if sum(sizes) > MAX_TOTAL_BYTES:
        raise AuditError("Source blobs exceed the total size bound")

    # The second process reads the same immutable OIDs and cannot apply replace refs.
    data = git(root, *args, "--batch", input=queries)
    if len(data) != len(headers) + sum(sizes) + len(sizes):
        raise AuditError("Invalid Git blob response length")
    offset = 0
    for line, size in zip(lines, sizes):
        start = offset + len(line)
        end = start + size
        if data[offset:start] != line or data[end:end + 1] != b"\n":
            raise AuditError("Invalid Git blob response framing")
        yield data[start:end]
        offset = end + 1


def manifest_identity(data: bytes) -> tuple[str, str]:
    try:
        text = data.decode("utf-8")
    except UnicodeError as exc:
        raise AuditError("moon.mod must be UTF-8 text") from exc
    fields = {}
    for key, allowed in (("name", MODULE_NAME), ("version", VERSION)):
        assignments = [
            line
            for line in text.splitlines()
            if re.match(r"^[ \t]*" + key + r"[ \t]*=", line)
        ]
        if len(assignments) != 1:
            raise AuditError(f"moon.mod needs exactly one {key} assignment")
        match = re.fullmatch(
            r'[ \t]*' + key + r'[ \t]*=[ \t]*"([^"\\]*)"[ \t]*(?://[^\r\n]*)?',
            assignments[0],
        )
        if not match or allowed.fullmatch(match[1]) is None:
            raise AuditError(f"Unsupported moon.mod {key} value")
        fields[key] = match[1]
    return fields["name"], fields["version"]


def validate_member_name(name: str) -> None:
    if (
        not isinstance(name, str) or not name
        or "\\" in name or "\0" in name or ":" in name
        or any(ord(char) < 32 or char in '<>"|?*' for char in name)
        or name.startswith("/")
    ):
        raise AuditError(f"Unsafe package path: {name!r}")
    parts = name.split("/")
    if any(
        not part or part in {".", ".."} or part.startswith(".")
        or part.endswith((" ", "."))
        or part.casefold() in BLOCKED_PARTS
        or DEVICE_NAME.fullmatch(part.split(".", 1)[0])
        for part in parts
    ):
        raise AuditError(f"Unsafe package path: {name!r}")


def validate_name_set(names) -> None:
    seen = {}
    for name in names:
        validate_member_name(name)
        folded = name.casefold()
        if folded in seen:
            raise AuditError(f"Duplicate or case-colliding package path: {name}")
        seen[folded] = name
    for folded, name in seen.items():
        parts = folded.split("/")
        if any("/".join(parts[:i]) in seen for i in range(1, len(parts))):
            raise AuditError(f"File/directory package path collision: {name}")


def zip_members(package: zipfile.ZipFile) -> list[zipfile.ZipInfo]:
    entries = package.infolist()
    if not entries or len(entries) > MAX_FILES:
        raise AuditError("ZIP is empty or exceeds the file-count bound")
    validate_name_set(entry.orig_filename for entry in entries)
    total = 0
    for entry in entries:
        mode = entry.external_attr >> 16
        if (
            entry.orig_filename != entry.filename
            or entry.is_dir()
            or stat.S_IFMT(mode) not in {0, stat.S_IFREG}
            or entry.external_attr & 0x10
            or entry.flag_bits & 1
        ):
            raise AuditError(f"ZIP entry must be a regular unencrypted file: {entry.filename}")
        if entry.file_size < 0 or entry.file_size > MAX_FILE_BYTES:
            raise AuditError(f"ZIP member exceeds the per-file bound: {entry.filename}")
        total += entry.file_size
        if total > MAX_TOTAL_BYTES:
            raise AuditError("ZIP exceeds the total uncompressed size bound")
    return entries


def read_member(package: zipfile.ZipFile, entry: zipfile.ZipInfo) -> bytes:
    try:
        with package.open(entry) as stream:
            data = stream.read(MAX_FILE_BYTES + 1)
    except (OSError, RuntimeError, zipfile.BadZipFile, NotImplementedError, zlib.error, lzma.LZMAError) as exc:
        raise AuditError(f"Cannot decode ZIP member: {entry.filename}") from exc
    if len(data) != entry.file_size or len(data) > MAX_FILE_BYTES:
        raise AuditError(f"ZIP member size differs from its metadata: {entry.filename}")
    return data


def comparable(data: bytes) -> bytes:
    """Permit CRLF for UTF-8 source text; binary content must match exactly."""
    if b"\0" in data:
        return data
    try:
        data.decode("utf-8")
    except UnicodeError:
        return data
    return data.replace(b"\r\n", b"\n")


def inspect_archive(root: Path, revision: str, tree: dict[str, str], archive: Path) -> tuple[dict[str, bytes], str]:
    raw = read_regular_file(archive, MAX_ARCHIVE_BYTES)
    try:
        import io
        with zipfile.ZipFile(io.BytesIO(raw)) as package:
            entries = zip_members(package)
            actual = {entry.filename for entry in entries}
            required = set(tree)
            if actual != required:
                missing = sorted(required - actual)
                extra = sorted(actual - required)
                if missing:
                    raise AuditError(f"ZIP is missing source file: {missing[0]}")
                raise AuditError(f"ZIP has an unexpected file: {extra[0]}")
            contents = {}
            blobs = source_blobs(root, [tree[entry.filename] for entry in entries])
            for entry, source_data in zip(entries, blobs, strict=True):
                data = read_member(package, entry)
                if comparable(data) != comparable(source_data):
                    raise AuditError(f"ZIP differs from source: {entry.filename}")
                contents[entry.filename] = data
    except (zipfile.BadZipFile, OSError, RuntimeError, NotImplementedError, EOFError) as exc:
        raise AuditError("Archive is not a readable supported ZIP") from exc
    return contents, hashlib.sha256(raw).hexdigest()


def verify_installed(installed: Path, contents: dict[str, bytes]) -> None:
    require_directory_chain(installed)
    found = {}
    pending = [installed]
    while pending:
        directory = pending.pop()
        try:
            entries = list(os.scandir(directory))
        except OSError as exc:
            raise AuditError(f"Cannot list installed directory: {directory}") from exc
        for entry in entries:
            path = Path(entry.path)
            relative = path.relative_to(installed).as_posix()
            validate_member_name(relative)
            info = checked_stat(path)
            if stat.S_ISDIR(info.st_mode):
                pending.append(path)
            elif stat.S_ISREG(info.st_mode):
                found[relative] = path
                if len(found) > MAX_FILES:
                    raise AuditError("Installed dependency exceeds the file-count bound")
            else:
                raise AuditError(f"Non-regular installed file: {relative}")
    validate_name_set(found)
    if set(found) != set(contents):
        changed = sorted(set(found) ^ set(contents))
        raise AuditError(f"Installed dependency file set differs: {changed[0]}")
    for name, expected in contents.items():
        if read_regular_file(found[name], MAX_FILE_BYTES) != expected:
            raise AuditError(f"Installed file differs from archive: {name}")


def extract_contents(destination: Path, contents: dict[str, bytes]) -> None:
    ensure_directory(destination)
    for name, data in contents.items():
        target = destination.joinpath(*name.split("/"))
        ensure_directory(target.parent)
        try:
            with target.open("xb") as stream:
                stream.write(data)
        except OSError as exc:
            raise AuditError(f"Cannot extract archive member: {name}") from exc


def retire_receipt(path: Path) -> None:
    ensure_directory(path.parent)
    if path.exists() or path.is_symlink():
        if not stat.S_ISREG(checked_stat(path).st_mode):
            raise AuditError(f"Receipt is not a regular file: {path}")
        try:
            path.unlink()
        except OSError as exc:
            raise AuditError(f"Cannot retire previous receipt: {path}") from exc


def write_receipt(path: Path, report: dict) -> None:
    ensure_directory(path.parent)
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w", encoding="utf-8", newline="\n", prefix=path.name + ".",
            suffix=".tmp", dir=path.parent, delete=False
        ) as stream:
            temporary = Path(stream.name)
            json.dump(report, stream, ensure_ascii=False, indent=2)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
    except OSError as exc:
        raise AuditError(f"Cannot publish audit receipt: {path}") from exc
    finally:
        if temporary is not None:
            try:
                temporary.unlink(missing_ok=True)
            except OSError:
                pass


def explicit_receipt_path(
    root: Path, receipt: str | Path, archive: str | Path | None,
    installed: str | Path | None,
) -> Path:
    """Reject destructive output aliases before retiring any existing receipt."""
    output = absolute_path(root, receipt)
    if output.suffix.casefold() != ".json" or not output.is_relative_to(root / "_build"):
        raise AuditError("Receipt must be a .json file inside the repository _build directory")
    if archive is not None and output == absolute_path(root, archive):
        raise AuditError("Receipt must not overwrite the archive")
    if installed is not None and output.is_relative_to(absolute_path(root, installed)):
        raise AuditError("Receipt must not be inside the installed dependency")
    return output


def audit_package(
    root: str | Path,
    *,
    archive: str | Path | None = None,
    source: str | None = None,
    installed: str | Path | None = None,
    receipt: str | Path | None = None,
) -> dict:
    root = Path(os.path.abspath(root))
    report = {
        "schemaVersion": 1, "status": "failed", "source": None,
        "name": None, "version": None, "archive": None, "sha256": None,
        "files": 0, "extracted": None, "installed": None, "receipt": None,
    }
    output = None
    if receipt is not None:
        try:
            output = explicit_receipt_path(root, receipt, archive, installed)
        except AuditError as exc:
            report["error"] = str(exc)
            return report
    job = None
    try:
        if output is not None:
            retire_receipt(output)
        revision = source_commit(root, source)
        report["source"] = revision
        tree = source_tree(root, revision)
        if "moon.mod" not in tree:
            raise AuditError("Source is missing moon.mod")
        name, version = manifest_identity(source_blob(root, tree["moon.mod"]))
        report.update(name=name, version=version)
        archive_path = absolute_path(
            root, archive if archive is not None else
            f"_build/publish/{name.replace('/', '-')}-{version}.zip"
        )
        report["archive"] = str(archive_path)
        ensure_directory(root / "_build" / "package-audits")
        job = root / "_build" / "package-audits" / (version + "-" + uuid.uuid4().hex)
        job.mkdir()
        if output is None:
            output = job / "summary.json"
        report["receipt"] = str(output)
        contents, digest = inspect_archive(root, revision, tree, archive_path)
        report.update(sha256=digest, files=len(contents))
        if installed is not None:
            installed_path = absolute_path(root, installed)
            report["installed"] = str(installed_path)
            verify_installed(installed_path, contents)
        else:
            extracted = job / "extracted"
            extract_contents(extracted, contents)
            report["extracted"] = str(extracted)
        report["status"] = "passed"
    except (AuditError, OSError, UnicodeError, ValueError) as exc:
        report["error"] = str(exc) if isinstance(exc, AuditError) else "Package audit could not complete"
    if output is None:
        try:
            ensure_directory(root / "_build" / "package-audits")
            job = root / "_build" / "package-audits" / ("unknown-" + uuid.uuid4().hex)
            job.mkdir()
            output = job / "summary.json"
        except (AuditError, OSError):
            report["error"] = "Could not create audit receipt directory"
    if output is not None:
        report["receipt"] = str(output)
        try:
            write_receipt(output, report)
        except AuditError as exc:
            report["status"] = "failed"
            report["error"] = str(exc)
    return report
