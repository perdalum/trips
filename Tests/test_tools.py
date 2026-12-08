import os
from pathlib import Path
import runpy
import sys
import tempfile
import unittest

TOOLS = Path(__file__).resolve().parents[1] / "Tools"
sys.path.insert(0, str(TOOLS))
from migrate import migrate, RECOVERY
from org_markdown import convert
total = runpy.run_path(str(TOOLS / "expenses"))["total"]


class TripsTests(unittest.TestCase):
    def test_expenses(self):
        with tempfile.TemporaryDirectory() as name:
            path = Path(name) / "expenses.csv"
            path.write_text('date, text, amount\n2031-04-28, "Sample fare, outbound", -18,75\n2031-04-28, Sample refund, return, 6.20\n')
            self.assertEqual(str(total(path)), "-12.55")
            path.write_text("date,text,amount\n2031-04-04,coffee,unknown\n")
            with self.assertRaisesRegex(ValueError, "line 2"):
                total(path)

    def test_conversion(self):
        data = (b"#+title: Trip\n#+end-date:[2031-05-02 Fri]\n\n* Tasks\n- [X] Done\n"
                b"#+begin_src sh\necho '```'\n#+end_src\n#+begin_quote\nText\n#+end_quote\n"
                b"| a | b |\n|---+---|\n| 2 | 4 |\n#+TBLFM: unchanged\n")
        md = convert(data).decode()
        for fragment in ('end-date: "2031-05-02"', "## Tasks", "[X] Done", "````sh\necho '```'\n````",
                         "> Text", "|---|---|", "#+TBLFM: unchanged"):
            self.assertIn(fragment, md)

    def test_conflict_retry_and_backup(self):
        with tempfile.TemporaryDirectory() as directory:
            p = Path(directory)
            src = p / "diary.org"
            data = b"#+title: Diary\n* Tasks\n"
            src.write_bytes(data)
            dst = src.with_suffix(".md")
            dst.write_text("Someone's notes")
            with self.assertRaisesRegex(ValueError, "different contents"):
                migrate(p, True)
            self.assertEqual(src.read_bytes(), data)
            self.assertFalse((p / "expenses").exists())
            dst.unlink()
            migrate(p, False)
            self.assertTrue(src.exists())
            migrate(p, True)
            self.assertFalse(src.exists())
            self.assertEqual((p / RECOVERY / src.name).read_bytes(), data)
            self.assertEqual(dst.read_bytes(), convert(data))
            self.assertTrue(os.access(p / "expenses", os.X_OK))
            dst.write_text("Edited after migration")
            migrate(p, True)
            self.assertEqual(dst.read_text(), "Edited after migration")


if __name__ == "__main__":
    unittest.main()
