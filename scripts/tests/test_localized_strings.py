import re
import unittest
from pathlib import Path


class LocalizedStringsTests(unittest.TestCase):
    def test_each_translation_has_one_definition_per_locale(self):
        # A compiled strings table has already discarded the shadowed entries.
        root = Path(__file__).resolve().parents[2]
        tables = sorted((root / "Assets").glob("*.lproj/Localizable.strings"))
        self.assertTrue(tables)
        tables.extend(sorted((root / "App").glob("*.lproj/InfoPlist.strings")))
        assignment = re.compile(r'^\s*"((?:[^"\\]|\\.)*)"\s*=')
        for table in tables:
            with self.subTest(table=table.relative_to(root)):
                first_line = {}
                duplicates = []
                for line, text in enumerate(table.read_text(encoding="utf-8").splitlines(), 1):
                    if match := assignment.match(text):
                        key = match[1]
                        previous = first_line.setdefault(key, line)
                        if previous != line:
                            duplicates.append(f"{key!r} on lines {previous} and {line}")
                self.assertTrue(first_line)
                self.assertFalse(duplicates, "\n".join(duplicates))
