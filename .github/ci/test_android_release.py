import unittest

from android_release import metadata


class ReleaseTest(unittest.TestCase):
    def test_build_numbers_increase_across_minor_and_major_changes(self):
        tags = ["0.1.0", "0.1.999", "0.2.0", "0.999.999", "1.0.0"]
        builds = [
            metadata(f"app-v{version}", "", "1")["latest_build"] for version in tags
        ]
        self.assertEqual(builds, [1000, 1999, 2000, 999999, 1000000])

    def test_optional_and_forced(self):
        self.assertNotIn("minimum_build", metadata("app-v1.2.3", "", "2"))
        release = metadata(
            "app-v1.2.3",
            "Карта\n\nForce-Update: true\n-----BEGIN PGP SIGNATURE-----\nabc",
            "2",
        )
        self.assertEqual(release["minimum_build"], 1002003)
        self.assertEqual(release["api_version"], 2)
        self.assertEqual(release["release_notes"], ["Карта"])

    def test_invalid_inputs(self):
        for tag in (
                "v1.2.3",
                "app-v0.0.0",
                "app-v1.00.1",
                "app-v1.2.1000",
                "app-v1.2.3-rc",
                "app-v2101.0.0",
        ):
            with self.assertRaises(ValueError):
                metadata(tag, "", "1")
        for message in ("x" * 257, "x\n" * 13, "Force-update: yes"):
            with self.assertRaises(ValueError):
                metadata("app-v1.0.0", message, "1")
        with self.assertRaises(ValueError):
            metadata("app-v1.0.0", "", "0")
