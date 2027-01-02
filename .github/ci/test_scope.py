import unittest

from scope import suites


class ScopeTests(unittest.TestCase):
    def test_isolated_changes(self):
        self.assertEqual(suites(["docs/intro.md"]), (False, False))
        self.assertEqual(suites(["app/src/lib/design_system/card.dart"]), (True, False))
        self.assertEqual(suites(["server/src/web-app/src/main.tsx"]), (False, True))

    def test_contract_and_infrastructure(self):
        for path in (
                "app/src/lib/features/events/data/dto.dart",
                "server/src/backend/src/api.py",
                "app/src/test/core/network/mobile_gateway_test.dart",
                ".github/workflows/ci.yml",
                "new-directory/file",
        ):
            with self.subTest(path=path):
                self.assertEqual(suites([path]), (True, True))

    def test_rename_between_components(self):
        self.assertEqual(suites(["app/foo", "server/bar"]), (True, True))
