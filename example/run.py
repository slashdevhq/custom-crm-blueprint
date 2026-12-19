"""Answers five sales questions from a CRM's data. Python 3.10+, nothing to install.

    python3 example/run.py                                 the made-up demo data
    python3 example/run.py --csv my-folder --as-of 2026-12-15   your own CSV files
"""
import argparse
import csv
import re
import sqlite3
import sys
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).parent
DEMO_DATE = "2026-12-15 12:00:00"
TABLES = {  # in loading order. A value of True means the column may be empty.
    "users": {"id": False, "full_name": False},
    "sources": {"id": False, "name": False},
    "pipelines": {"id": False, "name": False},
    "stages": {"id": False, "pipeline_id": False, "name": False, "position": False},
    "companies": {"id": False, "name": False, "deleted_at": True},
    "people": {"id": False, "full_name": False, "deleted_at": True},
    "deals": {"id": False, "name": False, "company_id": True, "pipeline_id": False, "stage_id": False, "owner_id": True,
              "source_id": True, "amount": True, "currency": False, "status": False, "created_at": False,
              "closed_at": True, "deleted_at": True},
    "deal_people": {"deal_id": False, "person_id": False},
    "deal_stage_history": {"id": False, "deal_id": False, "stage_id": False, "entered_at": False, "left_at": True},
    "activities": {"id": False, "kind": False, "occurred_at": False, "deleted_at": True},
    "activity_links": {"activity_id": False, "person_id": True, "deal_id": True},
    "tasks": {"id": False, "title": False, "deal_id": True, "due_on": True, "completed_at": True},
}
REPORTS = [
    ("01_pipeline_value", "1. Pipeline value by stage"),
    ("02_stage_conversion", "2. Conversion between stages"),
    ("03_days_in_stage", "3. Average days in each stage"),
    ("04_no_next_step", "4. Open deals with no next step"),
    ("05_win_rate_by_source", "5. Win rate by source"),
]


class BadData(Exception):
    pass


def connect():
    db = sqlite3.connect(":memory:")
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA foreign_keys = ON")
    db.executescript((HERE / "schema.sql").read_text())
    return db


def clean(table, column, value, optional, line):
    where = f"{table}.csv line {line}, {column}"
    value = (value or "").strip()
    if not value:
        if optional:
            return None
        raise BadData(f"{where}: is empty")
    if column.endswith("_at") or column.endswith("_on"):
        wanted = "%Y-%m-%d" if column.endswith("_on") else "%Y-%m-%d %H:%M:%S"
        try:
            ok = datetime.strptime(value, wanted).strftime(wanted) == value
        except ValueError:
            ok = False
        if not ok:
            raise BadData(f"{where}: {value!r} should look like {datetime(2026, 3, 31, 14, 5).strftime(wanted)}")
    if column == "amount" and not re.fullmatch(r"\d+(\.\d+)?", value):
        raise BadData(f"{where}: {value!r} should be a plain number, without $ or commas")
    return value


def load(folder):
    db = connect()
    try:
        fill(db, Path(folder))
        check_history(db)
    except BadData:
        db.close()
        raise
    return db


def fill(db, folder):
    for table, columns in TABLES.items():
        path = folder / f"{table}.csv"
        if not path.exists():
            raise BadData(f"{path} is missing")
        with open(path, newline="", encoding="utf-8-sig") as f:
            reader = csv.DictReader(f)
            missing = set(columns) - set(reader.fieldnames or [])
            if missing:
                raise BadData(f"{table}.csv has no column {', '.join(sorted(missing))}")
            for line, row in enumerate(reader, 2):
                values = [clean(table, c, row[c], optional, line) for c, optional in columns.items()]
                try:
                    db.execute(f"INSERT INTO {table} ({','.join(columns)}) VALUES ({','.join('?' * len(values))})", values)
                except sqlite3.IntegrityError as error:
                    raise BadData(f"{table}.csv line {line}: {error}") from None


def check_history(db):
    """Time in stage is only right if each deal has a complete history that matches the deal."""
    for deal in db.execute("SELECT * FROM deals").fetchall():
        visits = db.execute("SELECT * FROM deal_stage_history WHERE deal_id = ? ORDER BY entered_at, left_at IS NULL, left_at, id",
                            (deal["id"],)).fetchall()
        problem = None
        if not visits:
            problem = "has no stage history"
        elif visits[0]["entered_at"] != deal["created_at"]:
            problem = "has a history that doesn't start when the deal was created"
        elif any(a["left_at"] is None or a["left_at"] > b["entered_at"] for a, b in zip(visits, visits[1:])):
            problem = "is in two stages at once"  # a gap is fine: closed for a while, then reopened
        elif visits[-1]["stage_id"] != deal["stage_id"]:
            problem = "is in a different stage from its last history row"
        elif visits[-1]["left_at"] != deal["closed_at"]:
            problem = "has a last history row that doesn't end when the deal closed"
        if problem:
            raise BadData(f"Deal {deal['name']} {problem}")


def report(db, name, as_of):
    sql = (HERE / "queries" / f"{name}.sql").read_text()
    return db.execute(sql, {"as_of": as_of} if ":as_of" in sql else {}).fetchall()


def show(rows, limit=None):
    if not rows:
        print("  Nothing to show.")
        return
    heads = [k for k in rows[0].keys()]
    if len({row["pipeline"] for row in rows if "pipeline" in heads}) == 1:
        heads.remove("pipeline")  # only one pipeline, so don't repeat its name

    def text(value, head):
        if value is None:
            return "-"
        return f"{value:,.0f}" if head in ("value", "amount") else str(value)
    table = [[h.replace("_pct", " %").replace("_", " ") for h in heads]]
    table += [[text(row[h], h) for h in heads] for row in rows[:limit]]
    right = [all(isinstance(row[h], (int, float, type(None))) for row in rows) for h in heads]
    widths = [max(len(line[i]) for line in table) for i in range(len(heads))]
    for line in table:
        print("  " + "  ".join(c.rjust(w) if r else c.ljust(w) for c, w, r in zip(line, widths, right)).rstrip())


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--csv", help="folder with your own CSV files")
    parser.add_argument("--as-of", help="count up to the end of this day in UTC, such as 2026-12-15. Without it, up to now")
    args = parser.parse_args()
    if args.as_of:
        try:
            as_of = datetime.strptime(args.as_of, "%Y-%m-%d").strftime("%Y-%m-%d 23:59:59")  # that whole day
        except ValueError:
            parser.error("--as-of should look like 2026-12-15")
    else:
        as_of = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S") if args.csv else DEMO_DATE

    try:
        db = load(args.csv or HERE / "data")
        newest = db.execute("SELECT MAX(entered_at) FROM deal_stage_history").fetchone()[0]
        if newest and newest > as_of:
            raise BadData(f"the data goes up to {newest[:10]}, which is after {as_of[:10]}. Pick a later --as-of date")
    except BadData as error:
        sys.exit(f"Stopped: {error}")
    print(f"{'Your data' if args.csv else 'Made-up demo data, not a benchmark'}. Counted as of {as_of[:10]}.")
    for name, title in REPORTS:
        rows = report(db, name, as_of)
        print(f"\n{title}")
        if name == "04_no_next_step":
            total = db.execute("SELECT COUNT(*) FROM deals WHERE status = 'open' AND deleted_at IS NULL").fetchone()[0]
            print(f"  {len(rows)} of {total} open deals. The 8 largest:")
            show(rows, 8)
        else:
            show(rows)


if __name__ == "__main__":
    main()
