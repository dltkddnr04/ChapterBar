#!/usr/bin/env python3
"""Release candidate envelope and source identity checks."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import zipfile

ASSET = "ChapterBar-macOS-universal.zip"
SUMS = "SHA256SUMS.txt"
MANIFEST = "BUILD-MANIFEST.json"
ARTIFACT = "chapterbar-verified-v3"
FILES = {ASSET, SUMS, MANIFEST}
MAX_ARCHIVE = 100 * 1024 * 1024

def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()

def digest(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()

def source_version():
    s = Path("build.sh").read_text()
    versions = re.findall(r"<key>CFBundleShortVersionString</key><string>([^<]+)</string>", s)
    if len(versions) != 1 or not re.fullmatch(r"(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})", versions[0]):
        raise ValueError("invalid source version")
    return versions[0]

def write_manifest(directory, version):
    d = Path(directory)
    if version != source_version():
        raise ValueError("built bundle version differs from source")
    h = digest(d / ASSET)
    (d / SUMS).write_text(f"{h}  {ASSET}\n")
    m = dict(schema=3, repository=os.environ["GITHUB_REPOSITORY"],
             commit=git("rev-parse", "HEAD"), tree=git("rev-parse", "HEAD^{tree}"),
             run_id=int(os.environ["GITHUB_RUN_ID"]), run_attempt=int(os.environ["GITHUB_RUN_ATTEMPT"]), version=version, sha256=h)
    (d / MANIFEST).write_text(json.dumps(m, sort_keys=True) + "\n")

def verify(directory, repository, commit, tree, version, run_id, max_attempt):
    d = Path(directory)
    if not d.is_dir() or {p.name for p in d.iterdir()} != FILES:
        raise ValueError("unexpected artifact files")
    for name in FILES:
        p = d / name
        if p.is_symlink() or not p.is_file() or p.stat().st_size > MAX_ARCHIVE:
            raise ValueError("invalid artifact file")
    if (d / MANIFEST).stat().st_size > 4096 or (d / SUMS).stat().st_size > 1024:
        raise ValueError("oversized metadata")
    m = json.loads((d / MANIFEST).read_text())
    if not isinstance(m, dict) or type(m.get("run_attempt")) is not int or not 1 <= m["run_attempt"] <= int(max_attempt):
        raise ValueError("invalid origin run attempt")
    actual = digest(d / ASSET)
    expected = dict(schema=3, repository=repository, commit=commit, tree=tree,
                    run_id=int(run_id), run_attempt=m['run_attempt'], version=version, sha256=actual)
    if m != expected:
        raise ValueError("candidate provenance or digest mismatch")
    if (d / SUMS).read_text() != f"{actual}  {ASSET}\n":
        raise ValueError("checksum manifest mismatch")
    if not zipfile.is_zipfile(d / ASSET):
        raise ValueError("invalid app ZIP")
    return m

def unpack_outer(archive, directory, expected_digest):
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", expected_digest or ""):
        raise ValueError("artifact digest unavailable")
    if archive.stat().st_size > MAX_ARCHIVE or "sha256:" + digest(archive) != expected_digest:
        raise ValueError("GitHub artifact archive digest mismatch")
    with zipfile.ZipFile(archive) as z:
        entries = z.infolist()
        if len(entries) != len(FILES) or {e.filename for e in entries} != FILES:
            raise ValueError("unexpected archive entries")
        if sum(e.file_size for e in entries) > MAX_ARCHIVE:
            raise ValueError("oversized archive contents")
        for e in entries:
            (directory / e.filename).write_bytes(z.read(e))

def matching_tree(commit, current, tree):
    return (subprocess.run(["git", "merge-base", "--is-ancestor", commit, current],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
            and git("rev-parse", commit + "^{tree}") == tree)

def verify_current(directory, origin_commit, origin_run, max_attempt):
    if not re.fullmatch(r"[0-9a-f]{40}", origin_commit):
        raise ValueError("invalid source commit")
    current = git("rev-parse", "HEAD")
    tree = git("rev-parse", "HEAD^{tree}")
    if not matching_tree(origin_commit, current, tree):
        raise ValueError("candidate must be an ancestor with an identical source tree")
    return verify(directory, os.environ["GITHUB_REPOSITORY"], origin_commit, tree, source_version(), origin_run, max_attempt)

if __name__ == "__main__":
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="mode", required=True)
    w = sub.add_parser("write")
    w.add_argument("directory")
    w.add_argument("version")
    v = sub.add_parser("verify-current")
    v.add_argument("directory")
    v.add_argument("commit")
    v.add_argument("run_id", type=int)
    v.add_argument("max_attempt", type=int)
    a = p.parse_args()
    if a.mode == "write":
        write_manifest(a.directory, a.version)
    else:
        print(verify_current(a.directory, a.commit, a.run_id, a.max_attempt)["version"])
