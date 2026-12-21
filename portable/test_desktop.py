import unittest
import json
from desktop import eligible, finish, select, EITHER
from providers import collect, parse_codex, read_cache


class Cases(unittest.TestCase):
    def setUp(self):
        self.week = {"windowDurationMins": 10080, "usedPercent": 10, "resetsAt": 216000}
        self.short = {"windowDurationMins": 300, "usedPercent": 20, "resetsAt": 2500}
        self.raw = {
            "primary": self.week,
            "secondary": self.short,
            "limitId": "codex",
            "credits": {"balance": "0", "unlimited": False, "hasCredits": False},
        }
        self.cc = {
            "rate_limits": {
                "five_hour": {"used_percentage": 5, "resets_at": 1500},
                "seven_day": {"used_percentage": 10, "resets_at": 220000},
            },
            "workspace": "must not persist",
        }

    def test_limits(self):
        rows = parse_codex(self.raw, "plus", 0)
        self.assertTrue(eligible(rows, 0, 15))
        self.assertFalse(eligible(rows, 2000, 15))
        for w in (self.week, self.short):
            old = w["usedPercent"]
            w["usedPercent"] = 99
            self.assertFalse(eligible(parse_codex(self.raw, "plus", 0), 0, 15))
            w["usedPercent"] = old
        self.raw["secondary"] = None
        with self.assertRaises(ValueError):
            parse_codex(self.raw, "plus", 0)
        self.assertFalse(eligible(parse_codex(self.raw, "pro", 0), 0, 15))
        self.raw["credits"]["balance"] = "2"
        with self.assertRaises(ValueError):
            parse_codex(self.raw, "pro", 0)

    def test_claude(self):
        data = collect(self.cc, 0)
        self.assertNotIn("workspace", json.dumps(data))
        self.assertTrue(eligible(read_cache(data, 10), 10, 15))
        with self.assertRaises(ValueError):
            read_cache(data, 301)
        del self.cc["rate_limits"]["five_hour"]
        with self.assertRaises(ValueError):
            collect(self.cc, 0)

    def test_routing(self):
        ready = {"Claude": [(300, 90, 2000)], "Codex": [(300, 90, 2800)]}
        one = dict(route=EITHER, state="Queued", priority=3)
        two = dict(route="Codex", state="Queued", priority=1)
        self.assertEqual(select([two, one], ready), [("Claude", one), ("Codex", two)])
        self.assertEqual(select([two], {"Claude": ready["Claude"]}), [])
        job = dict(route="Claude → Codex", state="Queued", priority=1)
        self.assertEqual(select([job], ready), [("Claude", job)])
        finish(job, "Claude", "First")
        self.assertEqual(select([job], ready), [("Codex", job)])
        finish(job, "Codex", "Revision")
        self.assertEqual(select([job], ready), [])
        self.assertEqual((job["first"], job["result"]), ("First", "Revision"))


if __name__ == "__main__":
    unittest.main()
