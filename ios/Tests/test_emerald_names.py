"""Include the Emerald package's catalog tests in the standard iOS test run."""
from pathlib import Path
import unittest

EMERALD = Path(__file__).resolve().parents[1] / 'Packages' / 'Emerald'


def load_tests(loader, tests, pattern):
    if EMERALD.is_dir():
        # Keep the package's discovery root separate from the outer iOS suite.
        tests.addTests(unittest.TestLoader().discover(str(EMERALD), pattern='test_names.py'))
    return tests
