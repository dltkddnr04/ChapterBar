#!/usr/bin/env python3
import copy
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from release_candidate import ASSET, SUMS, MANIFEST, unpack_outer, verify, matching_tree
from promote_candidate import eligible
from release_order import can_publish

REPO = "owner/ChapterBar"
COMMIT = "a" * 40
TREE = "b" * 40
RUN = 12
ATTEMPT = 2
VERSION = "0.3.5"

class PromotionTest(unittest.TestCase):
    def test_run_trust(self):
        run = dict(event="push", status="completed", conclusion="success", workflow_id=5, run_attempt=ATTEMPT,
                   path=".github/workflows/ci.yml", head_branch="fix/example", head_sha=COMMIT,
                   head_repository={"full_name": REPO}, repository={"full_name": REPO})
        self.assertTrue(eligible(run, REPO, 5))
        self.assertTrue(eligible(dict(run, head_branch="main"), REPO, 5))
        for key, value in [
            ("event", "pull_request"), ("status", "in_progress"), ("conclusion", "failure"),
            ("workflow_id", 6), ("run_attempt", 0), ("path", ".github/workflows/other.yml"), ("head_branch", "unverified/example"),
            ("head_sha", "bad"), ("head_repository", {"full_name": "fork/ChapterBar"}),
            ("repository", {"full_name": "other/ChapterBar"}), ("head_repository", None),
        ]:
            bad = copy.deepcopy(run)
            bad[key] = value
            with self.subTest(key=key):
                self.assertFalse(eligible(bad, REPO, 5))

    def test_release_order(self):
        self.assertTrue(can_publish("0.3.6", ["v0.3.5", "v0.2.9"]))
        self.assertFalse(can_publish("0.3.4", ["v0.3.5"]))
        self.assertFalse(can_publish("0.3.5", ["v0.3.5"]))
        self.assertTrue(can_publish("0.10.0", ["v0.9.9"]))
        self.assertTrue(can_publish("0.3.6", ["v0.4.0-beta"]))

    def test_source_tree(self):
        with patch("release_candidate.subprocess.run") as run, patch("release_candidate.git") as git:
            run.return_value.returncode = 0
            git.return_value = TREE
            self.assertTrue(matching_tree(COMMIT, "c"*40, TREE))
            git.return_value = "d"*40
            self.assertFalse(matching_tree(COMMIT, "c"*40, TREE))
            run.return_value.returncode = 1
            git.return_value = TREE
            self.assertFalse(matching_tree(COMMIT, "c"*40, TREE))

    def fixture(self, d):
        with zipfile.ZipFile(d / ASSET, "w") as z:
            z.writestr("ChapterBar.app/Contents/Info.plist", "fixture")
        h = hashlib.sha256((d / ASSET).read_bytes()).hexdigest()
        (d / SUMS).write_text(f"{h}  {ASSET}\n")
        m = dict(schema=3, repository=REPO, commit=COMMIT, tree=TREE, run_id=RUN, run_attempt=ATTEMPT, version=VERSION, sha256=h)
        (d / MANIFEST).write_text(json.dumps(m))
        return m

    def test_envelope(self):
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp)
            m = self.fixture(d)
            self.assertEqual(verify(d, REPO, COMMIT, TREE, VERSION, RUN, ATTEMPT), m)
            self.assertEqual(verify(d, REPO, COMMIT, TREE, VERSION, RUN, ATTEMPT+1), m)
            for key, bad in [("commit", "c"*40), ("tree", "d"*40), ("run_id", 13), ("run_attempt", 3), ("run_attempt", 0), ("run_attempt", True),
                             ("version", "0.3.6"), ("repository", "fork/repo"), ("sha256", "0"*64)]:
                (d / MANIFEST).write_text(json.dumps({**m, key: bad}))
                with self.subTest(key=key), self.assertRaises(ValueError):
                    verify(d, REPO, COMMIT, TREE, VERSION, RUN, ATTEMPT)
            (d / MANIFEST).write_text(json.dumps(m))
            (d / ASSET).write_bytes(b"tampered")
            with self.assertRaises(ValueError):
                verify(d, REPO, COMMIT, TREE, VERSION, RUN, ATTEMPT)

    def test_outer_archive(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            d = root / "fixture"; d.mkdir()
            out = root / "out"; out.mkdir()
            self.fixture(d)
            archive = root / "outer.zip"
            with zipfile.ZipFile(archive, "w") as z:
                for p in d.iterdir():
                    z.write(p, p.name)
            digest = "sha256:" + hashlib.sha256(archive.read_bytes()).hexdigest()
            unpack_outer(archive, out, digest)
            verify(out, REPO, COMMIT, TREE, VERSION, RUN, ATTEMPT)
            with self.assertRaises(ValueError):
                unpack_outer(archive, out, "sha256:" + "0"*64)
            with self.assertRaises(ValueError):
                unpack_outer(archive, out, None)
            with zipfile.ZipFile(archive, "a") as z:
                z.writestr("../escape", "bad")
            digest = "sha256:" + hashlib.sha256(archive.read_bytes()).hexdigest()
            with self.assertRaises(ValueError):
                unpack_outer(archive, out, digest)

if __name__ == "__main__":
    unittest.main(verbosity=2)
