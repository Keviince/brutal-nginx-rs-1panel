import unittest

from discover import FIRST, plan


def entry(name=FIRST, date="2026-11-23", arm="b"):
    return dict(name=name, tag_last_pushed=date, images=[
        dict(os="linux", architecture="amd64", digest="sha256:" + "a" * 64),
        dict(os="linux", architecture="arm64", digest="sha256:" + arm * 64),
    ])


class Discovery(unittest.TestCase):
    def test_first_run(self):
        rows = [entry(), entry("latest"), entry(FIRST + "-arm64"),
                entry("1.31.8.1-2-2-noble")]
        self.assertEqual([s["tag"] for s in plan(rows, set())], [FIRST])

    def test_republish_and_overlap(self):
        built = {plan([entry()], set())[0]["release"]}
        self.assertEqual(plan([entry()], built), [])
        self.assertEqual(len(plan([entry(arm="c")], built)), 1)
        batch = [entry(f"1.31.10.1-2-{v}-noble", "2027-01-01") for v in (1, 2)]
        self.assertEqual(len(plan([entry(), *batch, *batch], built)), 2)

    def test_manual(self):
        tag = "1.31.8.1-2-2-noble"
        self.assertEqual(plan([entry(tag)], set(), tag)[0]["tag"], tag)
        with self.assertRaises(ValueError):
            plan([entry()], set(), "latest")

    def test_incomplete(self):
        row = entry()
        row["images"].pop()
        with self.assertRaises(ValueError):
            plan([row], set(), FIRST)
