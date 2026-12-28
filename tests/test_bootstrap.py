"""File-only regression checks. No Docker or running node is needed."""
from pathlib import Path
import os
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import bootstrap as kit

RAW = f"""version: '2.4'
services:
    node:
        image: '{kit.OFFICIAL}' # preserve
        environment:
            MODE: demo
    broker:
        image: {kit.OFFICIAL}
""".encode()


class BootstrapTest(unittest.TestCase):
    def setUp(self):
        self.work = tempfile.TemporaryDirectory()
        self.addCleanup(self.work.cleanup)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(self.work.name)
        kit.FILE.parent.mkdir(parents=True)
        kit.FILE.write_bytes(RAW)
        for name, value in (("running", lambda _: None), ("image_id", lambda _: "test"), ("config", self.config)):
            mock = patch.object(kit, name, value)
            mock.start()
            self.addCleanup(mock.stop)
        env = patch.dict(os.environ, {}, clear=True)
        env.start()
        self.addCleanup(env.stop)

    @staticmethod
    def config(path):
        node = {"image": kit.OFFICIAL}
        if kit.IMAGE.encode() in path.read_bytes():
            node.update(image=kit.IMAGE, pull_policy="never")
        return {"services": {"node": node, "broker": {"image": kit.OFFICIAL}}}

    def test_round_trip(self):
        kit.run('plan')
        self.assertFalse(kit.BACKUP.exists())
        kit.run('apply')
        self.assertEqual(RAW, kit.BACKUP.read_bytes())
        self.assertEqual(kit.FILE.read_bytes().count(kit.OFFICIAL.encode()), 1)
        self.assertIn(b"# preserve", kit.FILE.read_bytes())
        kit.run('rollback')
        self.assertEqual(kit.FILE.read_bytes(), RAW)

    def test_drift(self):
        kit.run('apply')
        changed = kit.FILE.read_bytes() + b"# another change\n"
        kit.FILE.write_bytes(changed)
        with self.assertRaises(ValueError):
            kit.run('rollback')
        self.assertEqual(kit.FILE.read_bytes(), changed)

    def test_unsafe_input(self):
        for bad in (RAW.replace(b"1.0.3.11", b"1.0.3.10"), RAW.replace(b"    node:", b"    custom:"),
                    RAW.replace(kit.OFFICIAL.encode(), b"${SERVER_IMAGE}")):
            with self.assertRaises(ValueError):
                kit.edit(bad)

    def test_backup_collision(self):
        kit.BACKUP.write_bytes(b"other file")
        with self.assertRaises(ValueError):
            kit.run('apply')
        self.assertEqual(kit.BACKUP.read_bytes(), b"other file")
        self.assertEqual(kit.FILE.read_bytes(), RAW)

    def test_symlink(self):
        kit.FILE.rename("other")
        kit.FILE.symlink_to(Path("other").absolute())
        with self.assertRaises(ValueError):
            kit.run('apply')
        self.assertEqual(Path("other").read_bytes(), RAW)

    def test_compose_diff(self):
        def altered(path):
            model = self.config(path)
            if path != kit.FILE:
                model["services"]["broker"]["image"] = kit.IMAGE
            return model
        with patch.object(kit, 'config', altered), self.assertRaises(ValueError):
            kit.run('apply')
        self.assertEqual(kit.FILE.read_bytes(), RAW)
        self.assertFalse(kit.BACKUP.exists())


if __name__ == "__main__":
    unittest.main()
