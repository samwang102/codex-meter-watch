import importlib.util
from pathlib import Path
import unittest


MODULE_PATH = Path(__file__).with_name("codex_meter_relay.py")
SPEC = importlib.util.spec_from_file_location("codex_meter_relay", MODULE_PATH)
assert SPEC and SPEC.loader
relay = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(relay)


class NormalizeTests(unittest.TestCase):
    def test_normalizes_remaining_percent(self):
        result = relay.normalize_snapshot(
            {
                "primary": {
                    "usedPercent": 28,
                    "windowDurationMins": 300,
                    "resetsAt": 1_800_000_000,
                },
                "secondary": {
                    "usedPercent": 41,
                    "windowDurationMins": 10_080,
                    "resetsAt": 1_800_100_000,
                },
                "planType": "plus",
                "limitName": None,
                "rateLimitReachedType": None,
            }
        )
        self.assertEqual(result["primary"]["remainingPercent"], 72)
        self.assertEqual(result["secondary"]["remainingPercent"], 59)
        self.assertEqual(result["limitName"], "Codex")
        self.assertFalse(result["reached"])

    def test_clamps_backend_percent(self):
        self.assertEqual(
            relay.normalize_window({"usedPercent": 140})["remainingPercent"],
            0,
        )
        self.assertEqual(
            relay.normalize_window({"usedPercent": -4})["remainingPercent"],
            100,
        )


if __name__ == "__main__":
    unittest.main()
