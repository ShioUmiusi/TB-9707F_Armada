#!/usr/bin/env bash
# Prepare the verified board-overlay input for:
#
#   bash ci/prepare.sh [LOCK_JSON]
#   podman build --platform linux/arm64 -f Containerfile -t <tag> .
#
# ci/overlay-release.json pins the intended asset before publication.
# The GitHub Release must match this lock and ci/overlay-release.sig.
# A missing release fails closed. There is no fallback to latest.
#
# LOCK_JSON REQUIRED FORMAT (UTF-8 JSON, no extra top-level fields):
#
#   {
#     "schemaVersion": 1,
#     "repository": "ShioUmiusi/TB-9707F_Armada",
#     "tag": "board-overlay-ota37",
#     "architecture": "arm64",
#     "kernelRelease": "7.3.0",
#     "sourceCommit": "<40 or 64 lowercase hex Git object id>",
#     "asset": {
#       "name": "tb9707f-board-overlay-arm64.tar.gz",
#       "digest": "sha256:<64 lowercase hex>",
#       "size": <exact byte count>
#     }
#   }
#
# The corresponding GitHub release must be a published, non-draft,
# non-prerelease release in ShioUmiusi/TB-9707F_Armada, with exactly that tag
# and asset.  The GitHub release API must report the same SHA-256 digest, byte
# size, and release download URL.  The downloaded archive is checked again
# locally against the lock before it is accepted.
#
# The archive itself is root-relative and contains at least:
#   usr/lib/modules/7.3.0/vmlinuz
#   usr/lib/modules/7.3.0/initramfs.img
#   usr/share/tb9707f/overlay-manifest.json
# It is produced by ci/assemble-overlay.py.  The embedded manifest records the
# reviewed source commit and hashes every regular file and symlink.
#
# Local inputs expected before a build:
#   ci/configure-ota.py
#   overlay/usr/share/tb9707f/ota.pub
#
# GITHUB_TOKEN (or GH_TOKEN) is optional and is only sent to api.github.com/
# github.com for rate limits; it is never written to out/.

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
lock_path="${1:-${TB9707F_OVERLAY_LOCK:-$repo_root/ci/overlay-release.json}}"
out_dir="$repo_root/out"

if ! command -v python3 >/dev/null 2>&1; then
    echo "prepare.sh: python3 is required" >&2
    exit 1
fi

mkdir -p "$out_dir"

python3 - "$repo_root" "$lock_path" "$out_dir" "${GITHUB_TOKEN:-${GH_TOKEN:-}}" <<'PY'
from __future__ import annotations

import hashlib
import io
import json
import os
import posixpath
import re
import shutil
import stat
import sys
import tarfile
import tempfile
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path, PurePosixPath


REPOSITORY = "ShioUmiusi/TB-9707F_Armada"
BOARD = "lenovo-tb9707f"
ARCH = "arm64"
KERNEL_RELEASE = "7.3.0"
EXPECTED_BASE = (
    "FROM ghcr.io/armada-os/armada@"
    "sha256:ae7f96e1ebc0c161a2b5c28aca894ce367cb3be46d3d1764bf598ae9d53a6587"
)
ASSET_NAME = "tb9707f-board-overlay-arm64.tar.gz"
KERNEL_PATHS = (
    f"usr/lib/modules/{KERNEL_RELEASE}/vmlinuz",
    f"usr/lib/modules/{KERNEL_RELEASE}/initramfs.img",
)
MANIFEST_PATH = "usr/share/tb9707f/overlay-manifest.json"
STAGED_ARCHIVE = "board-overlay.tar.gz"
STAGED_LOCK = "board-overlay-release.json"
STAGED_CHECKSUM = "board-overlay.tar.gz.sha256"
MAX_MEMBERS = 20_000
MAX_UNPACKED = 4 * 1024 * 1024 * 1024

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
FORBIDDEN_BASENAMES = {".DS_Store", "Thumbs.db"}

repo_root = Path(sys.argv[1]).resolve()
lock_path = Path(sys.argv[2])
if not lock_path.is_absolute():
    lock_path = (repo_root / lock_path).resolve()
out_dir = Path(sys.argv[3]).resolve()
github_token = sys.argv[4]


def fail(message: str) -> "None":
    raise SystemExit(f"prepare.sh: {message}")


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def normalized_file_mode(path: Path) -> int:
    return 0o755 if stat.S_IMODE(path.lstat().st_mode) & 0o111 else 0o644


def reject_private_key_data(path: Path, label: str) -> None:
    tail = b""
    overlap = max(map(len, PRIVATE_KEY_MARKERS)) - 1
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            data = tail + chunk
            if any(marker in data for marker in PRIVATE_KEY_MARKERS):
                fail(f"private key material is forbidden: {label}")
            tail = data[-overlap:] if overlap else b""


def canonical_json_bytes(payload: object) -> bytes:
    return (json.dumps(payload, indent=2, sort_keys=True) + "\n").encode("ascii")


def safe_remove(path: Path) -> None:
    resolved_parent = path.parent.resolve()
    if resolved_parent != out_dir:
        fail(f"refusing to clean path outside out/: {path}")
    if path.is_symlink() or path.is_file():
        path.unlink()
    elif path.is_dir():
        shutil.rmtree(path)


for stale_name in (STAGED_ARCHIVE, STAGED_LOCK, STAGED_CHECKSUM, "board-overlay"):
    safe_remove(out_dir / stale_name)

if not (repo_root / "Containerfile").is_file():
    fail("Containerfile is missing")
containerfile = (repo_root / "Containerfile").read_text(encoding="utf-8")
if EXPECTED_BASE not in containerfile.splitlines():
    fail("Containerfile does not contain the locked upstream arm64 image digest from ota35")
if 'ostree.linux="7.3.0"' not in containerfile:
    fail('Containerfile must select the board kernel with LABEL ostree.linux="7.3.0"')
if "rm -rf -- /usr/lib/modules" not in containerfile:
    fail("Containerfile must remove the upstream kernel tree before installing the board kernel")

if not lock_path.is_file():
    fail(
        "locked release metadata is missing: "
        f"{lock_path}\n"
        "Publish/review the archive and commit ci/overlay-release.json; "
        "an unpinned release lookup is intentionally refused."
    )
try:
    lock = json.loads(lock_path.read_text(encoding="utf-8"))
except (OSError, UnicodeError, json.JSONDecodeError) as error:
    fail(f"cannot parse lock metadata {lock_path}: {error}")

required_lock_keys = {
    "schemaVersion",
    "repository",
    "tag",
    "architecture",
    "kernelRelease",
    "sourceCommit",
    "asset",
}
if not isinstance(lock, dict) or set(lock) != required_lock_keys:
    fail(f"lock metadata must contain exactly these top-level fields: {sorted(required_lock_keys)}")
if lock["schemaVersion"] != 1:
    fail("lock schemaVersion must be 1")
if lock["repository"] != REPOSITORY:
    fail(f"lock repository must be {REPOSITORY}")
if lock["architecture"] != ARCH:
    fail(f"lock architecture must be {ARCH}")
if lock["kernelRelease"] != KERNEL_RELEASE:
    fail(f"lock kernelRelease must be {KERNEL_RELEASE}")
tag = lock["tag"]
if not isinstance(tag, str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,96}", tag) or ".." in tag:
    fail("lock tag is not a safe GitHub release tag")
source_commit = lock["sourceCommit"]
if not isinstance(source_commit, str) or not re.fullmatch(r"[0-9a-f]{40}(?:[0-9a-f]{24})?", source_commit):
    fail("lock sourceCommit must be a full lowercase 40- or 64-hex Git object ID")
asset = lock["asset"]
if not isinstance(asset, dict) or set(asset) != {"name", "digest", "size"}:
    fail("lock asset must contain exactly name, digest, and size")
if asset["name"] != ASSET_NAME:
    fail(f"lock asset.name must be {ASSET_NAME}")
digest_value = asset["digest"]
if (
    not isinstance(digest_value, str)
    or not digest_value.startswith("sha256:")
    or not re.fullmatch(r"[0-9a-f]{64}", digest_value.removeprefix("sha256:"))
):
    fail("lock asset.digest must be sha256:<64 lowercase hex>")
expected_sha = digest_value.removeprefix("sha256:")
expected_size = asset["size"]
if not isinstance(expected_size, int) or isinstance(expected_size, bool) or expected_size <= 0:
    fail("lock asset.size must be a positive integer")

configure_script = repo_root / "ci" / "configure-ota.py"
ota_pub = repo_root / "overlay" / "usr" / "share" / "tb9707f" / "ota.pub"
if not configure_script.is_file() or configure_script.is_symlink() or configure_script.stat().st_size == 0:
    fail("ci/configure-ota.py must be supplied as a non-empty regular file before building")
if not ota_pub.is_file() or ota_pub.is_symlink() or ota_pub.stat().st_size == 0:
    fail("overlay/usr/share/tb9707f/ota.pub must be supplied as a non-empty regular file before building")
reject_private_key_data(ota_pub, "overlay/usr/share/tb9707f/ota.pub")


class NoRedirectToForeignHost(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        host = urllib.parse.urlparse(newurl).hostname or ""
        if newurl.startswith("https://") and (
            host in ("github.com", "api.github.com")
            or host.endswith(".githubusercontent.com")
        ):
            redirected = super().redirect_request(req, fp, code, msg, headers, newurl)
            if redirected is not None and host not in ("github.com", "api.github.com"):
                redirected.remove_header("Authorization")
            return redirected
        raise urllib.error.HTTPError(req.full_url, code, "refusing redirect to a non-GitHub host", headers, fp)


opener = urllib.request.build_opener(NoRedirectToForeignHost())
api_url = f"https://api.github.com/repos/{REPOSITORY}/releases/tags/{urllib.parse.quote(tag, safe='')}"
api_headers = {
    "Accept": "application/vnd.github+json",
    "User-Agent": "tb9707f-armada-prepare/1",
    "X-GitHub-Api-Version": "2022-11-28",
}
if github_token:
    api_headers["Authorization"] = f"Bearer {github_token}"
try:
    with opener.open(urllib.request.Request(api_url, headers=api_headers), timeout=30) as response:
        release = json.load(response)
except urllib.error.HTTPError as error:
    fail(f"GitHub release lookup failed ({error.code}) for tag {tag}; the release must exist and be public")
except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as error:
    fail(f"GitHub release lookup failed for tag {tag}: {error}")

if release.get("tag_name") != tag:
    fail("GitHub release tag does not match the locked tag")
if release.get("draft") is not False or release.get("prerelease") is not False:
    fail("locked GitHub release must be published and non-prerelease")
expected_download_url = (
    f"https://github.com/{REPOSITORY}/releases/download/"
    f"{urllib.parse.quote(tag, safe='')}/{urllib.parse.quote(ASSET_NAME, safe='')}"
)
matches = [
    item
    for item in release.get("assets", [])
    if isinstance(item, dict) and item.get("name") == ASSET_NAME
]
if len(matches) != 1:
    fail(f"GitHub release {tag} must contain exactly one {ASSET_NAME} asset")
remote_asset = matches[0]
if remote_asset.get("digest") != digest_value:
    fail("GitHub release asset digest does not match the locked SHA-256")
if remote_asset.get("size") != expected_size:
    fail("GitHub release asset size does not match the lock")
if remote_asset.get("browser_download_url") != expected_download_url:
    fail("GitHub release asset URL is not the locked repository release download URL")

download_headers = {"User-Agent": "tb9707f-armada-prepare/1", "Accept": "application/octet-stream"}
if github_token:
    download_headers["Authorization"] = f"Bearer {github_token}"


def normalize_archive_name(name: str, is_dir: bool) -> str | None:
    if not name or "\x00" in name or "\\" in name:
        fail(f"invalid archive member name: {name!r}")
    if name.startswith("./"):
        name = name[2:]
    if is_dir:
        name = name.rstrip("/")
    if name in ("", "."):
        return None
    parsed = PurePosixPath(name)
    if parsed.is_absolute() or any(part in ("", ".", "..") for part in parsed.parts):
        fail(f"unsafe archive path: {name!r}")
    return parsed.as_posix()


def check_relative_path(relative: str, *, source: str) -> None:
    parsed = PurePosixPath(relative)
    if parsed.parts[0] not in ("etc", "usr"):
        fail(f"only etc/ and usr/ are accepted in {source}: {relative}")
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
        fail(f"key material is forbidden: {relative}")


def validate_symlink(relative: str, target: str) -> None:
    if not target or "\x00" in target or "\\" in target:
        fail(f"invalid symlink target for {relative}: {target!r}")
    if target.startswith("/"):
        normalized = posixpath.normpath(target)
        if normalized == "/dev/null":
            return
        if not (normalized.startswith("/etc/") or normalized.startswith("/usr/")):
            fail(f"symlink {relative} points outside /etc or /usr: {target}")
        check_relative_path(normalized.lstrip("/"), source=f"symlink {relative}")
        return
    normalized = posixpath.normpath(posixpath.join(posixpath.dirname(relative), target))
    if normalized in (".", "..") or normalized.startswith("../"):
        fail(f"symlink {relative} escapes the archive root: {target}")
    check_relative_path(normalized, source=f"symlink {relative}")


def validate_kernel_images(vmlinuz: Path, initramfs: Path) -> None:
    if not vmlinuz.is_file() or vmlinuz.is_symlink():
        fail("usr/lib/modules/7.3.0/vmlinuz is missing or not a regular file")
    if not initramfs.is_file() or initramfs.is_symlink():
        fail("usr/lib/modules/7.3.0/initramfs.img is missing or not a regular file")
    if vmlinuz.stat().st_size < 64 or initramfs.stat().st_size < 4:
        fail("kernel or initramfs payload is empty/truncated")
    with vmlinuz.open("rb") as source:
        header = source.read(64)
    if header[0x38:0x3C] != b"ARMd":
        fail("vmlinuz does not contain the arm64 Linux Image magic at offset 0x38")
    with initramfs.open("rb") as source:
        magic = source.read(6)
    valid_magics = (
        b"\x1f\x8b",
        b"\xfd7zXZ\x00",
        b"\x28\xb5\x2f\xfd",
        b"\x04\x22\x4d\x18",
        b"BZh",
        b"070701",
        b"070702",
    )
    if not any(magic.startswith(prefix) for prefix in valid_magics):
        fail("initramfs.img has no recognized archive/compression magic")


def walk_entries(root: Path):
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
                fail(f"unsupported file type in extracted archive: {relative}")


def safe_extract_and_validate(archive_path: Path, extraction_root: Path) -> None:
    entries: list[tuple[str, tarfile.TarInfo]] = []
    seen: set[str] = set()
    symlinks: set[str] = set()
    total_size = 0
    try:
        with tarfile.open(archive_path, mode="r:gz") as archive:
            for member in archive:
                normalized = normalize_archive_name(member.name, member.isdir())
                if normalized is None:
                    if member.isreg() or member.issym():
                        fail("archive root entry must be a directory")
                    continue
                if not (member.isreg() or member.isdir() or member.issym()):
                    fail(f"archive member type is forbidden: {member.name}")
                if normalized in seen:
                    fail(f"duplicate archive member: {normalized}")
                seen.add(normalized)
                check_relative_path(normalized, source="release archive")
                mode = stat.S_IMODE(member.mode)
                if member.isdir():
                    if mode != 0o755:
                        fail(f"directory mode must be 0755: {normalized} ({mode:04o})")
                elif member.isreg():
                    if mode not in (0o644, 0o755):
                        fail(f"file mode must be 0644 or 0755: {normalized} ({mode:04o})")
                    if member.size < 0:
                        fail(f"negative file size: {normalized}")
                    total_size += member.size
                else:
                    if normalized in KERNEL_PATHS:
                        fail(f"kernel payload may not be a symlink: {normalized}")
                    validate_symlink(normalized, member.linkname)
                    symlinks.add(normalized)
                entries.append((normalized, member))
                if len(entries) > MAX_MEMBERS or total_size > MAX_UNPACKED:
                    fail("archive exceeds the permitted member/size limit")
    except (tarfile.TarError, OSError) as error:
        fail(f"cannot read overlay archive: {error}")

    for normalized, _ in entries:
        parts = PurePosixPath(normalized).parts
        for index in range(1, len(parts)):
            if "/".join(parts[:index]) in symlinks:
                fail(f"archive path traverses a symlink: {normalized}")
    kinds: dict[str, str] = {}
    for normalized, member in entries:
        kinds[normalized] = "dir" if member.isdir() else "symlink" if member.issym() else "file"
    for normalized in kinds:
        parts = PurePosixPath(normalized).parts
        for index in range(1, len(parts)):
            parent = "/".join(parts[:index])
            if parent in kinds and kinds[parent] != "dir":
                fail(f"non-directory archive path is used as a parent: {parent}")

    extraction_root.mkdir(parents=True, exist_ok=True)
    try:
        with tarfile.open(archive_path, mode="r:gz") as archive:
            members_by_name = {}
            for member in archive:
                normalized = normalize_archive_name(member.name, member.isdir())
                if normalized is not None:
                    members_by_name[normalized] = member
            for normalized, _ in sorted(entries, key=lambda item: item[0]):
                source_member = members_by_name[normalized]
                destination = extraction_root.joinpath(*PurePosixPath(normalized).parts)
                if source_member.isdir():
                    destination.mkdir(parents=True, exist_ok=True)
                    os.chmod(destination, 0o755)
                    os.utime(destination, (0, 0))
                    continue
                destination.parent.mkdir(parents=True, exist_ok=True)
                if destination.exists() or destination.is_symlink():
                    fail(f"duplicate extraction target: {normalized}")
                if source_member.issym():
                    os.symlink(source_member.linkname, destination)
                    continue
                fileobj = archive.extractfile(source_member)
                if fileobj is None:
                    fail(f"cannot extract regular file: {normalized}")
                with fileobj, destination.open("xb") as target:
                    shutil.copyfileobj(fileobj, target, length=1024 * 1024)
                os.chmod(destination, stat.S_IMODE(source_member.mode))
                os.utime(destination, (0, 0))
    except (tarfile.TarError, OSError) as error:
        fail(f"cannot extract verified overlay archive: {error}")

    for normalized in sorted((item[0] for item in entries if item[1].isdir()), reverse=True):
        path = extraction_root.joinpath(*PurePosixPath(normalized).parts)
        os.utime(path, (0, 0))

    validate_kernel_images(
        extraction_root.joinpath(*PurePosixPath(KERNEL_PATHS[0]).parts),
        extraction_root.joinpath(*PurePosixPath(KERNEL_PATHS[1]).parts),
    )
    manifest_path = extraction_root.joinpath(*PurePosixPath(MANIFEST_PATH).parts)
    if not manifest_path.is_file() or manifest_path.is_symlink():
        fail(f"archive is missing {MANIFEST_PATH}")
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, json.JSONDecodeError) as error:
        fail(f"invalid embedded overlay manifest: {error}")
    required_manifest_keys = {
        "schemaVersion",
        "board",
        "architecture",
        "kernelRelease",
        "sourceCommit",
        "files",
    }
    if not isinstance(manifest, dict) or set(manifest) != required_manifest_keys:
        fail("embedded overlay manifest has unexpected top-level fields")
    if manifest["schemaVersion"] != 1:
        fail("embedded overlay manifest schemaVersion must be 1")
    if manifest["board"] != BOARD or manifest["architecture"] != ARCH:
        fail("embedded overlay manifest board/architecture mismatch")
    if manifest["kernelRelease"] != KERNEL_RELEASE:
        fail("embedded overlay manifest kernelRelease mismatch")
    if manifest["sourceCommit"] != source_commit:
        fail("embedded overlay manifest sourceCommit does not match the release lock")
    manifest_files = manifest["files"]
    if not isinstance(manifest_files, list):
        fail("embedded overlay manifest files must be a list")
    listed: dict[str, dict] = {}
    for item in manifest_files:
        if not isinstance(item, dict) or not isinstance(item.get("path"), str):
            fail("invalid embedded overlay manifest file entry")
        relative = item["path"]
        if relative in listed:
            fail(f"duplicate embedded manifest entry: {relative}")
        check_relative_path(relative, source="embedded manifest")
        listed[relative] = item

    actual_members = {
        normalized
        for normalized, member in entries
        if member.isreg() or member.issym()
    }
    actual_members.discard(MANIFEST_PATH)
    if set(listed) != actual_members:
        missing = sorted(actual_members - set(listed))
        extra = sorted(set(listed) - actual_members)
        fail(f"embedded manifest does not match archive files (missing={missing[:3]}, extra={extra[:3]})")
    for relative, item in listed.items():
        path = extraction_root.joinpath(*PurePosixPath(relative).parts)
        if path.is_symlink():
            if set(item) != {"path", "target", "type"} or item.get("type") != "symlink":
                fail(f"invalid embedded manifest symlink entry: {relative}")
            if os.readlink(path) != item["target"]:
                fail(f"embedded manifest symlink target mismatch: {relative}")
        else:
            if set(item) != {"path", "type", "mode", "size", "sha256"} or item.get("type") != "file":
                fail(f"invalid embedded manifest file entry: {relative}")
            if item["mode"] != f"{normalized_file_mode(path):04o}":
                fail(f"embedded manifest mode mismatch: {relative}")
            if item["size"] != path.stat().st_size:
                fail(f"embedded manifest size mismatch: {relative}")
            if item["sha256"] != sha256_file(path):
                fail(f"embedded manifest SHA-256 mismatch: {relative}")
            reject_private_key_data(path, relative)


def validate_local_overlay(local_overlay: Path, extracted_overlay: Path) -> None:
    if not local_overlay.is_dir():
        fail("repository overlay/ directory is missing")
    for relative, kind, path in walk_entries(local_overlay):
        check_relative_path(relative, source="local overlay")
        if relative in (MANIFEST_PATH, "usr/share/tb9707f/overlay-release.json"):
            fail(f"local overlay may not replace release provenance metadata: {relative}")
        if relative.startswith("usr/lib/modules/") and relative not in KERNEL_PATHS:
            fail(f"local overlay may not add another kernel path: {relative}")
        if kind == "symlink":
            target = os.readlink(path)
            validate_symlink(relative, target)
        elif kind == "file":
            reject_private_key_data(path, f"overlay/{relative}")
        counterpart = extracted_overlay.joinpath(*PurePosixPath(relative).parts)
        if not counterpart.exists() and not counterpart.is_symlink():
            continue
        if kind == "dir":
            if not counterpart.is_dir() or counterpart.is_symlink():
                fail(f"local overlay conflicts with release archive at {relative}")
        elif kind == "symlink":
            if not counterpart.is_symlink() or os.readlink(counterpart) != os.readlink(path):
                fail(f"local overlay symlink differs from the reviewed release: {relative}")
        else:
            if not counterpart.is_file() or counterpart.is_symlink() or sha256_file(counterpart) != sha256_file(path):
                fail(f"local overlay file differs from the reviewed release: {relative}")


with tempfile.TemporaryDirectory(prefix=".prepare-overlay-", dir=out_dir) as temporary:
    temporary_root = Path(temporary)
    downloaded = temporary_root / ASSET_NAME
    extraction = temporary_root / "extracted"
    request = urllib.request.Request(expected_download_url, headers=download_headers)
    try:
        with opener.open(request, timeout=60) as response, downloaded.open("xb") as target:
            digest = hashlib.sha256()
            total = 0
            while True:
                chunk = response.read(1024 * 1024)
                if not chunk:
                    break
                total += len(chunk)
                if total > expected_size:
                    fail("downloaded overlay is larger than the locked byte count")
                digest.update(chunk)
                target.write(chunk)
    except urllib.error.HTTPError as error:
        fail(f"overlay archive download failed ({error.code}) from the locked GitHub release")
    except (urllib.error.URLError, TimeoutError, OSError) as error:
        fail(f"overlay archive download failed from the locked GitHub release: {error}")
    if total != expected_size:
        fail(f"downloaded overlay size {total} does not match locked size {expected_size}")
    if digest.hexdigest() != expected_sha:
        fail("downloaded overlay SHA-256 does not match the lock")

    import base64
    import subprocess
    sig = repo_root / "ci/overlay-release.sig"
    raw_sig = temporary_root / "overlay.der"
    raw_sig.write_bytes(base64.b64decode(sig.read_bytes().strip(), validate=True))
    subprocess.run(["openssl", "dgst", "-sha256", "-verify", ota_pub, "-signature",
                    raw_sig, downloaded], check=True)
    safe_extract_and_validate(downloaded, extraction)
    inventory = []
    links = []
    for relative, kind, path in walk_entries(extraction):
        if relative in KERNEL_PATHS or relative == MANIFEST_PATH:
            continue
        if kind == "file":
            inventory.append(f"{sha256_file(path)}  ./{relative}")
        elif kind == "symlink":
            links.append(f"./{relative} -> {os.readlink(path)}")
    for name, rows in (("board-inputs.sha256", inventory), ("board-symlinks.txt", links)):
        if sorted(rows) != sorted((repo_root / "ci" / name).read_text().splitlines()):
            fail(f"Board payload differs from {name}")
    validate_local_overlay(repo_root / "overlay", extraction)

    atomic_download = out_dir / STAGED_ARCHIVE
    temporary_download = out_dir / f".{STAGED_ARCHIVE}.tmp-{os.getpid()}"
    try:
        shutil.copyfile(downloaded, temporary_download)
        if sha256_file(temporary_download) != expected_sha or temporary_download.stat().st_size != expected_size:
            fail("staged overlay changed while copying")
        os.replace(temporary_download, atomic_download)
        os.utime(atomic_download, (0, 0))
    finally:
        if temporary_download.exists():
            temporary_download.unlink()

staged_lock = out_dir / STAGED_LOCK
staged_lock.write_bytes(canonical_json_bytes(lock))
os.utime(staged_lock, (0, 0))
checksum = out_dir / STAGED_CHECKSUM
checksum.write_text(f"{expected_sha}  {ASSET_NAME}\n", encoding="ascii")
os.utime(checksum, (0, 0))
print(f"verified release: {REPOSITORY} tag={tag}")
print(f"asset:           {ASSET_NAME}")
print(f"sha256:          {expected_sha}")
print(f"size:            {expected_size}")
print(f"staged archive:  {out_dir / STAGED_ARCHIVE}")
print(f"staged lock:     {staged_lock}")
PY
bash "$repo_root/ci/shared-firmware.sh"
