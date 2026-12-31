#!/usr/bin/env python3
"""Build the deterministic TB-9707F board overlay release archive.

This helper is for the maintainer.  It never uploads anything.  It packages
only reviewed, root-relative board files from --root (default: overlay/) plus
an explicitly supplied arm64 kernel/initramfs pair.  Personal/device state is
rejected rather than silently included.

The resulting asset name, lock schema, and release tag match ci/prepare.sh.
Publication is a separate, reviewed maintainer action.
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import io
import json
import os
import posixpath
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path, PurePosixPath


REPOSITORY = "ShioUmiusi/TB-9707F_Armada"
BOARD = "lenovo-tb9707f"
ARCH = "arm64"
KERNEL_RELEASE = "7.3.0"
DEFAULT_TAG = "board-overlay-ota37"
ASSET_NAME = "tb9707f-board-overlay-arm64.tar.gz"
KERNEL_PATHS = (
    f"usr/lib/modules/{KERNEL_RELEASE}/vmlinuz",
    f"usr/lib/modules/{KERNEL_RELEASE}/initramfs.img",
)
MANIFEST_PATH = "usr/share/tb9707f/overlay-manifest.json"

PRIVATE_KEY_MARKERS = (
    b"-----BEGIN PRIVATE KEY-----",
    b"-----BEGIN RSA PRIVATE KEY-----",
    b"-----BEGIN EC PRIVATE KEY-----",
    b"-----BEGIN DSA PRIVATE KEY-----",
    b"-----BEGIN OPENSSH PRIVATE KEY-----",
    b"-----BEGIN ENCRYPTED PRIVATE KEY-----",
)

FORBIDDEN_FILES = {
    "etc/machine-id",
    "etc/passwd",
    "etc/group",
    "etc/shadow",
    "etc/gshadow",
    "etc/subuid",
    "etc/subgid",
    "etc/sudoers",
}
FORBIDDEN_PREFIXES = (
    "etc/ssh/ssh_host_",
    "etc/NetworkManager/system-connections/",
)
FORBIDDEN_BASENAMES = {
    ".DS_Store",
    "Thumbs.db",
}


def fail(message: str) -> "None":
    raise SystemExit(f"assemble-overlay: {message}")


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def reject_private_key_data(path: Path, label: str) -> None:
    tail = b""
    overlap = max(map(len, PRIVATE_KEY_MARKERS)) - 1
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            data = tail + chunk
            if any(marker in data for marker in PRIVATE_KEY_MARKERS):
                fail(f"private key material is forbidden: {label}")
            tail = data[-overlap:] if overlap else b""


def check_relative_path(relative: str, *, source: str, allow_manifest: bool = False) -> None:
    if not relative or "\\" in relative or "\x00" in relative:
        fail(f"invalid path in {source}: {relative!r}")
    parsed = PurePosixPath(relative)
    if parsed.is_absolute() or any(part in ("", ".", "..") for part in parsed.parts):
        fail(f"unsafe path in {source}: {relative!r}")
    if parsed.parts[0] not in ("etc", "usr"):
        fail(f"only etc/ and usr/ overlay paths are accepted: {relative}")
    if relative == "usr/etc" or relative.startswith("usr/etc/"):
        fail(f"bootc forbids explicit /usr/etc content: {relative}")
    if any(part in (".git", ".ssh", "__pycache__", ".cache", ".pytest_cache") for part in parsed.parts):
        fail(f"private or generated path is forbidden: {relative}")
    if relative in FORBIDDEN_FILES:
        fail(f"account or machine identity file is forbidden: {relative}")
    if any(relative.startswith(prefix) for prefix in FORBIDDEN_PREFIXES):
        fail(f"credential or host-specific path is forbidden: {relative}")
    name = parsed.name
    if name in FORBIDDEN_BASENAMES or name.endswith((".bak", ".orig", "~")):
        fail(f"backup or generated file is forbidden: {relative}")
    if name.startswith(("id_rsa", "id_dsa", "id_ecdsa", "id_ed25519")):
        fail(f"key material is forbidden in the board overlay: {relative}")
    if relative == MANIFEST_PATH and not allow_manifest:
        fail(f"reserved manifest path may not be supplied by the overlay: {relative}")


def validate_symlink(relative: str, target: str) -> None:
    if not target or "\x00" in target or "\\" in target:
        fail(f"invalid symlink target for {relative}: {target!r}")
    if target.startswith("/"):
        normalized = posixpath.normpath(target)
        if normalized == "/dev/null":
            return
        if not (normalized.startswith("/etc/") or normalized.startswith("/usr/")):
            fail(f"symlink {relative} points outside the system overlay roots: {target}")
        check_relative_path(normalized.lstrip("/"), source=f"symlink {relative}")
        return
    normalized = posixpath.normpath(posixpath.join(posixpath.dirname(relative), target))
    if normalized in (".", "..") or normalized.startswith("../"):
        fail(f"symlink {relative} escapes the archive root: {target}")
    check_relative_path(normalized, source=f"symlink {relative}")


def walk_entries(root: Path):
    """Yield (relative POSIX path, kind, filesystem path), without following links."""

    pending = [("", root)]
    while pending:
        prefix, directory = pending.pop()
        with os.scandir(directory) as iterator:
            entries = sorted(iterator, key=lambda item: item.name, reverse=True)
        for entry in entries:
            relative = f"{prefix}/{entry.name}" if prefix else entry.name
            if entry.is_symlink():
                yield relative, "symlink", Path(entry.path)
            elif entry.is_dir(follow_symlinks=False):
                yield relative, "dir", Path(entry.path)
                pending.append((relative, Path(entry.path)))
            elif entry.is_file(follow_symlinks=False):
                yield relative, "file", Path(entry.path)
            else:
                fail(f"unsupported file type in source overlay: {relative}")


def normalize_mode(path: Path, kind: str) -> int:
    if kind == "dir":
        return 0o755
    source_mode = stat.S_IMODE(path.lstat().st_mode)
    return 0o755 if source_mode & 0o111 else 0o644


def normalized_file_mode(path: Path) -> int:
    return 0o755 if stat.S_IMODE(path.lstat().st_mode) & 0o111 else 0o644


def copy_reviewed_overlay(source_dir: Path, staging_dir: Path) -> None:
    if not source_dir.is_dir():
        fail(f"overlay root is not a directory: {source_dir}")
    for relative, kind, source_path in walk_entries(source_dir):
        check_relative_path(relative, source="reviewed overlay")
        destination = staging_dir.joinpath(*PurePosixPath(relative).parts)
        if kind == "dir":
            destination.mkdir(parents=True, exist_ok=True)
            continue
        destination.parent.mkdir(parents=True, exist_ok=True)
        if kind == "symlink":
            target = os.readlink(source_path)
            validate_symlink(relative, target)
            os.symlink(target, destination)
            continue
        reject_private_key_data(source_path, f"overlay/{relative}")
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source_path, destination)
        os.chmod(destination, normalize_mode(source_path, kind))


def validate_kernel_images(vmlinuz: Path, initramfs: Path) -> None:
    if not vmlinuz.is_file() or vmlinuz.is_symlink():
        fail(f"vmlinuz must be a regular file: {vmlinuz}")
    if not initramfs.is_file() or initramfs.is_symlink():
        fail(f"initramfs.img must be a regular file: {initramfs}")
    if vmlinuz.stat().st_size < 64 or initramfs.stat().st_size < 4:
        fail("kernel or initramfs payload is empty/truncated")
    with vmlinuz.open("rb") as source:
        header = source.read(64)
    if header[0x38:0x3C] != b"ARMd":
        fail("vmlinuz does not contain the arm64 Linux Image magic at offset 0x38")
    with initramfs.open("rb") as source:
        magic = source.read(6)
    valid_magics = (
        b"\x1f\x8b",  # gzip
        b"\xfd7zXZ\x00",  # xz
        b"\x28\xb5\x2f\xfd",  # zstd
        b"\x04\x22\x4d\x18",  # lz4
        b"BZh",  # bzip2
        b"070701",  # newc cpio
        b"070702",  # crc cpio
    )
    if not any(magic.startswith(prefix) for prefix in valid_magics):
        fail("initramfs.img has no recognized archive/compression magic")
    reject_private_key_data(vmlinuz, "vmlinuz")
    reject_private_key_data(initramfs, "initramfs.img")


def add_kernel_payloads(staging_dir: Path, kernel_dir: Path | None) -> None:
    vmlinuz = staging_dir.joinpath(*PurePosixPath(KERNEL_PATHS[0]).parts)
    initramfs = staging_dir.joinpath(*PurePosixPath(KERNEL_PATHS[1]).parts)
    if kernel_dir is not None:
        source_vmlinuz = kernel_dir / "vmlinuz"
        source_initramfs = kernel_dir / "initramfs.img"
        validate_kernel_images(source_vmlinuz, source_initramfs)
        for source, destination in (
            (source_vmlinuz, vmlinuz),
            (source_initramfs, initramfs),
        ):
            if destination.exists() or destination.is_symlink():
                if destination.is_symlink() or destination.read_bytes() != source.read_bytes():
                    fail(f"conflicting kernel payload already exists in overlay: {destination}")
                continue
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, destination)
            os.chmod(destination, 0o644)
    validate_kernel_images(vmlinuz, initramfs)


def file_manifest_entry(root: Path, relative: str, kind: str) -> dict:
    path = root.joinpath(*PurePosixPath(relative).parts)
    if kind == "symlink":
        return {
            "path": relative,
            "target": os.readlink(path),
            "type": "symlink",
        }
    return {
        "mode": f"{normalized_file_mode(path):04o}",
        "path": relative,
        "sha256": sha256_file(path),
        "size": path.stat().st_size,
        "type": "file",
    }


def write_manifest(staging_dir: Path, source_commit: str) -> None:
    entries = []
    for relative, kind, path in sorted(walk_entries(staging_dir)):
        if kind == "dir":
            continue
        entries.append(file_manifest_entry(staging_dir, relative, kind))
    manifest = {
        "architecture": ARCH,
        "board": BOARD,
        "files": entries,
        "kernelRelease": KERNEL_RELEASE,
        "schemaVersion": 1,
        "sourceCommit": source_commit,
    }
    payload = (json.dumps(manifest, indent=2, sort_keys=True) + "\n").encode("ascii")
    destination = staging_dir.joinpath(*PurePosixPath(MANIFEST_PATH).parts)
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(payload)
    os.chmod(destination, 0o644)


def build_tar_gz(staging_dir: Path, output: Path) -> None:
    members = []
    for relative, kind, path in walk_entries(staging_dir):
        check_relative_path(relative, source="assembled overlay", allow_manifest=True)
        members.append((relative, kind, path))
    members.sort(key=lambda item: item[0])

    for relative, kind, _ in members:
        if kind == "symlink":
            validate_symlink(relative, os.readlink(staging_dir.joinpath(*PurePosixPath(relative).parts)))

    with output.open("wb") as raw:
        with gzip.GzipFile(filename="", mode="wb", fileobj=raw, compresslevel=9, mtime=0) as compressed:
            with tarfile.open(fileobj=compressed, mode="w|", format=tarfile.PAX_FORMAT) as archive:
                for relative, kind, path in members:
                    info = tarfile.TarInfo(relative)
                    info.uid = info.gid = 0
                    info.uname = info.gname = ""
                    info.mtime = 0
                    if kind == "dir":
                        info.type = tarfile.DIRTYPE
                        info.mode = 0o755
                        archive.addfile(info)
                    elif kind == "symlink":
                        info.type = tarfile.SYMTYPE
                        info.mode = 0o777
                        info.linkname = os.readlink(path)
                        archive.addfile(info)
                    else:
                        info.type = tarfile.REGTYPE
                        info.mode = normalized_file_mode(path)
                        info.size = path.stat().st_size
                        with path.open("rb") as source:
                            archive.addfile(info, source)


def git_source_commit(repo_root: Path, overlay_root: Path, requested: str | None) -> str:
    overlay_resolved = overlay_root.resolve()
    repo_overlay = (repo_root / "overlay").resolve()
    in_repo_overlay = overlay_resolved == repo_overlay
    try:
        head = subprocess.check_output(
            ["git", "-C", str(repo_root), "rev-parse", "HEAD"],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
    except (OSError, subprocess.CalledProcessError):
        head = ""

    commit = requested or head
    if not re.fullmatch(r"[0-9a-f]{40}(?:[0-9a-f]{24})?", commit or ""):
        fail("--source-commit must be a full lowercase 40- or 64-hex Git object ID")
    if in_repo_overlay:
        if not head:
            fail("cannot resolve repository HEAD for the reviewed overlay")
        if commit != head:
            fail(f"source commit {commit} does not match repository HEAD {head}")
        dirty = subprocess.check_output(
            ["git", "-C", str(repo_root), "status", "--porcelain", "--", "overlay"],
            text=True,
        )
        if dirty:
            fail("overlay/ has uncommitted changes; only a reviewed commit may be assembled")
    return commit


def atomic_write_json(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(f".{path.name}.tmp-{os.getpid()}")
    temporary.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="ascii")
    os.replace(temporary, path)


def main() -> int:
    repo_root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(
        description="Assemble a deterministic, reviewed TB-9707F board overlay archive (no upload)."
    )
    parser.add_argument(
        "--root",
        type=Path,
        default=repo_root / "overlay",
        help="reviewed root-relative overlay tree (default: repository overlay/)",
    )
    parser.add_argument(
        "--kernel-dir",
        type=Path,
        help="directory containing the reviewed vmlinuz and initramfs.img",
    )
    parser.add_argument("--tag", default=DEFAULT_TAG, help="GitHub release tag recorded in the lock")
    parser.add_argument("--source-commit", help="full Git object ID of the reviewed overlay source")
    parser.add_argument(
        "--output",
        type=Path,
        default=repo_root / "out" / ASSET_NAME,
        help="archive output path (default: out/tb9707f-board-overlay-arm64.tar.gz)",
    )
    parser.add_argument(
        "--lock-output",
        type=Path,
        help="lock JSON output (default: out/board-overlay-release.json)",
    )
    args = parser.parse_args()

    tag = args.tag
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,96}", tag) or ".." in tag:
        fail("--tag is not a safe GitHub release tag")

    overlay_root = args.root.resolve()
    output = args.output.resolve()
    lock_output = (
        args.lock_output.resolve()
        if args.lock_output
        else output.parent / "board-overlay-release.json"
    )
    source_commit = git_source_commit(repo_root, overlay_root, args.source_commit)
    kernel_dir = args.kernel_dir.resolve() if args.kernel_dir else None

    output.parent.mkdir(parents=True, exist_ok=True)
    lock_output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".overlay-assemble-", dir=output.parent) as temporary:
        probe = Path(temporary) / "mode-test"
        probe.touch()
        probe.chmod(0o644)
        if probe.stat().st_mode & 0o111:
            fail("Use a native Linux output directory preserving POSIX file modes")
        staging = Path(temporary) / "root"
        staging.mkdir()
        copy_reviewed_overlay(overlay_root, staging)
        add_kernel_payloads(staging, kernel_dir)
        write_manifest(staging, source_commit)

        temporary_archive = Path(temporary) / ASSET_NAME
        build_tar_gz(staging, temporary_archive)
        digest = sha256_file(temporary_archive)
        size = temporary_archive.stat().st_size
        os.replace(temporary_archive, output)

    checksum_path = output.with_name(output.name + ".sha256")
    temporary_checksum = checksum_path.with_name(f".{checksum_path.name}.tmp-{os.getpid()}")
    temporary_checksum.write_text(f"{digest}  {ASSET_NAME}\n", encoding="ascii")
    os.replace(temporary_checksum, checksum_path)

    lock = {
        "architecture": ARCH,
        "asset": {
            "digest": f"sha256:{digest}",
            "name": ASSET_NAME,
            "size": size,
        },
        "kernelRelease": KERNEL_RELEASE,
        "repository": REPOSITORY,
        "schemaVersion": 1,
        "sourceCommit": source_commit,
        "tag": tag,
    }
    atomic_write_json(lock_output, lock)
    print(f"archive: {output}")
    print(f"sha256:  {digest}")
    print(f"size:    {size}")
    print(f"lock:    {lock_output}")
    print("No network access was performed and nothing was uploaded.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except BrokenPipeError:
        sys.exit(1)
