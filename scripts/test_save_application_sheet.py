"""Guard the SwiftUI presentation boundary that failed on build 44."""
from pathlib import Path
import re
import unittest


class SaveApplicationSheetTests(unittest.TestCase):
    def test_first_presentation_uses_the_supplied_model(self):
        view = (Path(__file__).resolve().parents[1] /
                "ResumeBuilder IOS APP/Features/V2/Improve/OptimizedResumeView.swift").read_text()
        # The model passed by SwiftUI must be the one used to build the sheet.
        # A second read of optional @State can be nil on the first tap.
        presentation = re.compile(
            r"\.sheet\(item:\s*\$submitVM\)\s*\{\s*(\w+)\s+in\s*"
            r"SubmitApplicationSheet\(\s*vm:\s*\1\s*,"
        )
        self.assertIsNotNone(presentation.search(view), "Save sheet can open without its form model")
