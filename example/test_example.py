"""python3 -m unittest discover -s example

Small cases worked out by hand, plus a second way of counting the demo data.
"""
import csv
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from collections import defaultdict
from datetime import datetime, timedelta, timezone
from pathlib import Path

import make_data
import run

HERE = Path(__file__).parent
AS_OF = "2026-03-31 12:00:00"


def day(n):
    return f"2026-03-{n:02} 12:00:00"


class ByHand(unittest.TestCase):
    """Pipeline with stages A, B and C. Each test adds only the deals it needs."""

    def setUp(self):
        self.db = run.connect()
        self.db.executescript("""
            INSERT INTO users VALUES (1, 'Demo Rep');
            INSERT INTO sources VALUES (1, 'Referral'), (2, 'Ads');
            INSERT INTO pipelines VALUES (1, 'New business'), (2, 'Renewals');
            INSERT INTO stages VALUES (1, 1, 'A', 1), (2, 1, 'B', 2), (3, 1, 'C', 3), (9, 2, 'A', 1);
            INSERT INTO people VALUES (1, 'P1', NULL), (2, 'P2', NULL), (3, 'P3', NULL);
        """)
        self.addCleanup(self.db.close)

    def deal(self, visits, status="open", amount=100, source=1, currency="USD", deleted=None, pipeline=1):
        """visits: (stage, day in, day out or None)"""
        closed = day(visits[-1][2]) if status != "open" else None
        deal = self.db.execute(
            "INSERT INTO deals (name, pipeline_id, stage_id, owner_id, source_id, amount, currency, status, created_at, closed_at, deleted_at)"
            " VALUES ('D', ?, ?, 1, ?, ?, ?, ?, ?, ?, ?)",
            (pipeline, visits[-1][0], source, amount, currency, status, day(visits[0][1]), closed, deleted)).lastrowid
        for stage, start, end in visits:
            self.db.execute("INSERT INTO deal_stage_history (deal_id, stage_id, entered_at, left_at) VALUES (?, ?, ?, ?)",
                            (deal, stage, day(start), day(end) if end else None))
        return deal

    def task(self, deal, due, done=None):
        self.db.execute("INSERT INTO tasks (title, deal_id, due_on, completed_at) VALUES ('T', ?, ?, ?)", (deal, due, done))

    def activity(self, deal, when, people=()):
        a = self.db.execute("INSERT INTO activities (kind, occurred_at) VALUES ('email', ?)", (when,)).lastrowid
        self.db.execute("INSERT INTO activity_links VALUES (?, NULL, ?)", (a, deal))
        for person in people:
            self.db.execute("INSERT INTO activity_links VALUES (?, ?, NULL)", (a, person))

    def rows(self, name, *columns, pipeline="New business"):
        found = run.report(self.db, name, AS_OF)
        return [tuple(r[c] for c in columns) for r in found if "pipeline" not in r.keys() or r["pipeline"] == pipeline]

    # 1. pipeline value
    def test_value_counts_each_open_deal_once(self):
        deal = self.deal([(1, 1, 5), (2, 5, 9), (1, 9, 12), (2, 12, None)], amount=500)  # in B twice
        for person in (1, 2, 3):
            self.db.execute("INSERT INTO deal_people VALUES (?, ?)", (deal, person))
        for n in (1, 2):
            self.task(deal, "2026-04-05")
            self.activity(deal, day(n), people=(1, 2, 3))
        self.assertEqual(self.rows("01_pipeline_value", "stage", "open_deals", "value"), [("A", 0, 0), ("B", 1, 500), ("C", 0, 0)])
        self.assertEqual(len(self.rows("04_no_next_step", "deal")), 0)

    def test_value_leaves_out_closed_and_deleted_deals(self):
        self.deal([(1, 1, None)], amount=100)
        self.deal([(1, 1, 5)], "won", amount=1000)
        self.deal([(1, 1, 5)], "lost", amount=1000)
        self.deal([(1, 1, None)], amount=1000, deleted=day(2))
        self.assertEqual(self.rows("01_pipeline_value", "open_deals", "value")[0], (1, 100))

    def test_value_keeps_currencies_apart_and_flags_missing_amounts(self):
        self.deal([(1, 1, None)], amount=100)
        self.deal([(1, 1, None)], amount=70, currency="EUR")
        self.deal([(1, 1, None)], amount=None)
        self.assertEqual(self.rows("01_pipeline_value", "stage", "currency", "open_deals", "value", "no_amount_yet")[:2],
                         [("A", "EUR", 1, 70, 0), ("A", "USD", 2, 100, 1)])

    # 2. conversion
    def test_conversion(self):
        self.deal([(1, 1, 2), (2, 2, 3), (3, 3, 4)], "won")
        self.deal([(1, 1, 2)], "lost")
        self.deal([(1, 1, 2), (2, 2, 4)], "lost")
        self.deal([(1, 1, 2), (2, 2, None)])
        self.deal([(1, 1, None)])
        self.assertEqual(self.rows("02_stage_conversion", "stage", "reached", "moved_on", "lost_here", "undecided", "moved_on_pct"),
                         [("A", 5, 3, 1, 1, 75.0), ("B", 3, 1, 1, 1, 50.0), ("C", 1, 1, 0, 0, 100.0)])

    def test_conversion_with_a_move_back_counts_the_deal_once(self):
        self.deal([(1, 1, 2), (2, 2, 3), (1, 3, 4), (2, 4, 5), (1, 5, 6)], "lost")  # got to B, lost from A
        self.assertEqual(self.rows("02_stage_conversion", "stage", "reached", "moved_on", "lost_here"),
                         [("A", 1, 1, 0), ("B", 1, 0, 1), ("C", 0, 0, 0)])

    def test_conversion_with_a_skipped_stage(self):
        self.deal([(1, 1, 2), (3, 2, 3)], "won")  # never in B
        self.assertEqual(self.rows("02_stage_conversion", "stage", "reached", "moved_on_pct"), [("A", 1, 100.0), ("B", 1, 100.0), ("C", 1, 100.0)])

    def test_conversion_leaves_out_deleted_deals(self):
        self.deal([(1, 1, 2)], "lost")
        self.deal([(1, 1, 2), (2, 2, 3)], "won", deleted=day(4))
        self.assertEqual(self.rows("02_stage_conversion", "reached", "moved_on_pct")[:2], [(1, 0.0), (0, None)])

    def test_conversion_keeps_pipelines_apart(self):
        self.deal([(1, 1, 2)], "lost")
        self.deal([(9, 1, 2)], "won", pipeline=2)
        self.assertEqual(self.rows("02_stage_conversion", "reached", "moved_on_pct")[0], (1, 0.0))
        self.assertEqual(self.rows("02_stage_conversion", "reached", "moved_on_pct", pipeline="Renewals"), [(1, 100.0)])

    # 3. days in stage
    def test_days_add_up_every_visit_before_averaging(self):
        self.deal([(1, 1, 3), (2, 3, 4), (1, 4, 8), (2, 8, 9)], "lost")  # A: 2 + 4 = 6 days. B: 1 + 1 = 2
        self.deal([(1, 1, 3)], "lost")                                  # A: 2 days
        self.assertEqual(self.rows("03_days_in_stage", "stage", "deals_finished", "avg_days")[:2], [("A", 2, 4.0), ("B", 1, 2.0)])

    def test_days_keep_unfinished_deals_out_of_the_average(self):
        self.deal([(1, 1, 5)], "lost")     # 4 days
        self.deal([(1, 21, None)])         # 10 days so far
        self.deal([(1, 1, 2), (2, 2, 4), (1, 4, None)])  # back in A: 1 + 27 = 28 days so far
        self.assertEqual(self.rows("03_days_in_stage", "deals_finished", "avg_days", "deals_there_now", "avg_days_so_far")[0], (1, 4.0, 2, 19.0))

    def test_days_leave_out_deleted_deals(self):
        self.deal([(1, 1, 3)], "lost")
        self.deal([(1, 1, 21)], "lost", deleted=day(22))
        self.deal([(1, 1, None)], deleted=day(2))
        self.assertEqual(self.rows("03_days_in_stage", "deals_finished", "avg_days", "deals_there_now")[0], (1, 2.0, 0))

    def test_days_stop_when_the_deal_closes(self):
        self.deal([(1, 1, 2)], "won")  # closed on day 2, and today is day 31
        self.assertEqual(self.rows("03_days_in_stage", "avg_days", "deals_there_now")[0], (1.0, 0))

    # 4. no next step
    def test_next_step(self):
        ids = {name: self.deal([(1, 1, None)]) for name in ("none", "today", "overdue", "undated", "done", "both")}
        self.task(ids["today"], "2026-03-31")
        self.task(ids["overdue"], "2026-03-30")
        self.task(ids["undated"], None)
        self.task(ids["done"], "2026-04-05", done=day(20))
        self.task(ids["both"], "2026-03-01")
        self.task(ids["both"], "2026-04-05")
        for name, deal in ids.items():
            self.db.execute("UPDATE deals SET name = ? WHERE id = ?", (name, deal))
        self.deal([(1, 1, 5)], "lost")  # closed deals need no next step
        self.assertEqual(dict(self.rows("04_no_next_step", "deal", "why")), {
            "none": "no task", "done": "no task", "overdue": "overdue or undated task", "undated": "overdue or undated task"})

    def test_next_step_leaves_out_deleted_deals(self):
        self.deal([(1, 1, None)], deleted=day(2))
        self.assertEqual(self.rows("04_no_next_step", "deal"), [])

    def test_last_contact_leaves_out_deleted_activities(self):
        deal = self.deal([(1, 1, None)])
        self.activity(deal, day(11))
        self.activity(deal, day(30))
        self.db.execute("UPDATE activities SET deleted_at = ? WHERE occurred_at = ?", (day(31), day(30)))
        self.assertEqual(self.rows("04_no_next_step", "days_since_contact"), [(20,)])

    def test_last_contact_is_the_latest_one_that_has_happened(self):
        deal = self.deal([(1, 1, None)])
        for when in (day(5), day(21), "2026-04-10 12:00:00"):  # the last is a future meeting
            self.activity(deal, when, people=(1, 2))
        self.assertEqual(self.rows("04_no_next_step", "days_since_contact"), [(10,)])

    # 5. win rate
    def test_win_rate_leaves_out_open_deals(self):
        for status in ("won", "lost", "lost", "lost"):
            deal = self.deal([(1, 1, 2), (2, 2, 3)], status)
            self.db.executemany("INSERT INTO deal_people VALUES (?, ?)", [(deal, 1), (deal, 2)])
        self.deal([(1, 1, None)])
        self.deal([(1, 1, None)], source=2)
        self.deal([(1, 1, 2)], "won", source=None)
        self.deal([(1, 1, 2)], "won", deleted=day(3))
        self.assertEqual(self.rows("05_win_rate_by_source", "source", "won", "lost", "still_open", "win_rate_pct"),
                         [("Not recorded", 1, 0, 0, 100.0), ("Referral", 1, 3, 1, 25.0), ("Ads", 0, 0, 1, None)])


class DemoData(unittest.TestCase):
    """Count the demo files again in plain Python, without SQL, and compare."""

    @classmethod
    def setUpClass(cls):
        cls.db = run.load(HERE / "data")
        cls.csv = {}
        for path in (HERE / "data").glob("*.csv"):
            with open(path, newline="") as f:
                cls.csv[path.stem] = list(csv.DictReader(f))

    @classmethod
    def tearDownClass(cls):
        cls.db.close()

    def report(self, name):
        return run.report(self.db, name, run.DEMO_DATE)

    def test_pipeline_value(self):
        value = sum(float(d["amount"] or 0) for d in self.csv["deals"] if d["status"] == "open")
        self.assertEqual(sum(r["value"] for r in self.report("01_pipeline_value")), value)

    def test_every_deal_is_in_the_conversion_report_once(self):
        rows = self.report("02_stage_conversion")
        won = sum(d["status"] == "won" for d in self.csv["deals"])
        self.assertEqual(rows[0]["reached"], len(self.csv["deals"]))
        self.assertEqual(rows[-1]["moved_on"], won)
        self.assertEqual(sum(r["lost_here"] + r["undecided"] for r in rows) + won, len(self.csv["deals"]))

    def test_days_in_stage_add_up_to_the_life_of_every_deal(self):
        def days(a, b):
            return (datetime.fromisoformat(b or run.DEMO_DATE) - datetime.fromisoformat(a)).total_seconds() / 86400
        totals, still = defaultdict(float), set()
        for h in self.csv["deal_stage_history"]:
            totals[h["stage_id"], h["deal_id"]] += days(h["entered_at"], h["left_at"])
            if not h["left_at"]:
                still.add((h["stage_id"], h["deal_id"]))
        self.assertAlmostEqual(sum(totals.values()), sum(days(d["created_at"], d["closed_at"]) for d in self.csv["deals"]), places=3)
        for row, stage in zip(self.report("03_days_in_stage"), self.csv["stages"]):
            finished = [v for k, v in totals.items() if k[0] == stage["id"] and k not in still]
            self.assertEqual(row["deals_finished"], len(finished))
            self.assertAlmostEqual(row["avg_days"], sum(finished) / len(finished), delta=0.051)

    def test_win_rate_covers_every_deal_once(self):
        rows = self.report("05_win_rate_by_source")
        self.assertEqual(sum(r["won"] + r["lost"] + r["still_open"] for r in rows), len(self.csv["deals"]))

    def test_the_files_match_the_generator(self):
        for table, rows in make_data.make().items():
            self.assertEqual([list(r.values()) for r in self.csv[table]], [[str(v) for v in r] for r in rows], table)


class Loading(unittest.TestCase):
    def broken(self, table, change):
        with tempfile.TemporaryDirectory() as folder:
            shutil.copytree(HERE / "data", folder, dirs_exist_ok=True)
            path = Path(folder) / f"{table}.csv"
            path.write_text(change(path.read_text()))
            with self.assertRaises(run.BadData) as caught:
                run.load(folder).close()
            return str(caught.exception)

    def test_bad_files_are_refused(self):
        self.assertIn("plain number", self.broken("deals", lambda t: re.sub(r",\d+,USD", ",$500,USD", t, count=1)))
        self.assertIn("FOREIGN KEY", self.broken("tasks", lambda t: t + "99999,Call,88888,2026-12-20,\n"))
        self.assertIn("should look like", self.broken("tasks", lambda t: t + "99999,Call,1,12/20/2026,\n"))
        self.assertIn("no column", self.broken("deals", lambda t: t.replace("closed_at", "closed", 1)))

    def run_with_a_deal_from(self, when, *extra):
        with tempfile.TemporaryDirectory() as folder:
            shutil.copytree(HERE / "data", folder, dirs_exist_ok=True)
            with open(Path(folder) / "deals.csv", "a") as f:
                f.write(f"99999,DEMO-NEW,1,1,1,1,1,100,USD,open,{when},,\n")
            with open(Path(folder) / "deal_stage_history.csv", "a") as f:
                f.write(f"99999,99999,1,{when},\n")
            return subprocess.run([sys.executable, HERE / "run.py", "--csv", folder, *extra], capture_output=True, text=True,
                                  env={**os.environ, "TZ": "XXX+11"})  # a computer 11 hours behind UTC

    def test_now_is_utc_like_the_data(self):
        hour_ago = datetime.now(timezone.utc) - timedelta(hours=1)
        result = self.run_with_a_deal_from(f"{hour_ago:%Y-%m-%d %H:%M:%S}")
        self.assertEqual((result.returncode, result.stderr), (0, ""))

    def test_as_of_includes_that_whole_day(self):
        self.assertEqual(self.run_with_a_deal_from("2026-12-20 18:00:00", "--as-of", "2026-12-20").returncode, 0)
        self.assertIn("after 2026-12-19", self.run_with_a_deal_from("2026-12-20 18:00:00", "--as-of", "2026-12-19").stderr)

    def test_broken_stage_history_is_refused(self):
        self.assertIn("no stage history", self.broken("deal_stage_history", lambda t: re.sub(r"\n\d+,1,[^\n]*", "", t)))
        self.assertIn("two stages at once", self.broken("deal_stage_history",
                      lambda t: t + "99999,1,1,2026-12-14 00:00:00,2026-12-14 06:00:00\n99998,1,1,2026-12-14 01:00:00,2026-12-14 02:00:00\n"))


class SameModel(unittest.TestCase):
    def test_every_example_column_exists_in_the_postgresql_schema(self):
        sql = (HERE.parent / "schema" / "01_tables.sql").read_text()
        tables = {m[1]: m[2] for m in re.finditer(r"CREATE TABLE (\w+) \((.*?)\n\);", sql, re.S)}
        for table, columns in run.TABLES.items():
            found = set(re.findall(r"^  (\w+)", tables[table], re.M))
            self.assertLessEqual(set(columns), found, table)


if __name__ == "__main__":
    unittest.main()
