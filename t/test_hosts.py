import datetime as dt
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from deploy import hosts_update as h


class Hosts(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(tmp.name)
        self.old = "925 MMDVM pin.example 41009 0\n100 P25NX old.example 41000 7\n"
        h.TARGET.write_text(self.old)
        self.stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC")
        self.feed = f"# Generated: {self.stamp}\n# https://dvref.com/aup/\n" + "".join(
            f"{i}\tp25.example.org\t41000\n" for i in range(100, 500))

    def test_merge(self):
        h.update(self.feed, 925, self.old, dry=True)
        self.assertFalse(h.LOCAL.exists())
        h.update(self.feed, 925, self.old)
        self.assertIn("100\tP25NX\told.example\t41000\t7", h.TARGET.read_text())
        self.assertIn("925\tMMDVM\tpin.example", h.TARGET.read_text())
        self.assertEqual(Path("hosts.txt.previous").read_text(), self.old)
        first = h.TARGET.stat().st_ino
        h.update(self.feed, 925)
        self.assertEqual(first, h.TARGET.stat().st_ino)
        h.BLOCK.write_text("101\n")
        h.update(self.feed, 925)
        self.assertNotIn("\n101\t", h.TARGET.read_text())

    def test_reject(self):
        h.update(self.feed, 925, self.old)
        ok = h.TARGET.read_bytes()
        for bad in ["<html>", self.feed+"100\tother.example\t123\n",
                    self.feed.replace("41000","99999"), self.feed.replace("p25.example.org","127.0.0.1"),
                    self.feed.replace(self.stamp,"2020-01-01 01:00:00 UTC"),
                    "\n".join(self.feed.splitlines()[:305])]:
            with self.assertRaises(ValueError):
                h.update(bad, 925)
            self.assertEqual(h.TARGET.read_bytes(), ok)
        h.BLOCK.write_text("925\n")
        with self.assertRaises(ValueError):
            h.update(self.feed, 925)
        self.assertEqual(h.TARGET.read_bytes(), ok)

    def test_priority_and_fallback(self):
        old = self.old+"101 MMDVM custom.example 41001 0\n999 MMDVM fallback.example 41009 0\n"
        h.TARGET.write_text(old)
        h.update(self.feed, 925, old.replace("custom.example","original.example"))
        self.assertIn("fallback\t999", h.LOCAL.read_text())
        self.assertIn("custom.example", h.TARGET.read_text())
        h.update(self.feed+"999\tnew.example\t41000\n", 925)
        self.assertIn("999\tMMDVM\tnew.example", h.TARGET.read_text())

    def test_write_failure(self):
        with patch.object(os, "replace", side_effect=OSError):
            with self.assertRaises(OSError):
                h.update(self.feed, 925, self.old)
        self.assertEqual(h.TARGET.read_text(), self.old)
