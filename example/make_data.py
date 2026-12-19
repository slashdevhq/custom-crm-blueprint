"""Makes the demo CSV files in example/data. Every company, person and amount is made up.

    python3 example/make_data.py

The same seed always gives the same files. The numbers are not a benchmark.
"""
import csv
import random
from datetime import datetime, timedelta
from pathlib import Path

AS_OF = datetime(2026, 12, 15, 12)
OUT = Path(__file__).parent / "data"
STAGES = ["New", "Qualified", "Demo", "Proposal", "Negotiation"]
# chance of being lost in each stage, and the typical number of days spent there
LOSS = [0.30, 0.22, 0.20, 0.25, 0.12]
DAYS = [6, 8, 10, 16, 12]
# source: share of deals, and how much it changes the chance of losing
SOURCES = {"Referral": (0.22, 0.55), "Website": (0.28, 0.95), "Paid ads": (0.26, 1.25), "Events": (0.12, 0.9), "Cold outreach": (0.12, 1.5)}


def stamp(t):
    return t.strftime("%Y-%m-%d %H:%M:%S") if t else ""


def make(seed=7, deal_count=300):
    r = random.Random(seed)
    rows = {name: [] for name in ("deals", "deal_people", "deal_stage_history", "tasks", "activities", "activity_links")}
    rows["users"] = [(i, f"Demo Rep {i}") for i in range(1, 5)]
    rows["sources"] = [(i, name) for i, name in enumerate(SOURCES, 1)]
    rows["pipelines"] = [(1, "New business")]
    rows["stages"] = [(i, 1, name, i) for i, name in enumerate(STAGES, 1)]
    rows["companies"] = [(i, f"Demo Company {i:03}", "") for i in range(1, 181)]
    rows["people"] = [(i, f"Demo Person {i:03}", "") for i in range(1, 321)]

    for deal in range(1, deal_count + 1):
        created = AS_OF - timedelta(days=r.uniform(1, 345))
        source = r.choices(range(1, 6), [share for share, _ in SOURCES.values()])[0]
        risk = list(SOURCES.values())[source - 1][1]
        here, entered, visits, status, closed = 0, created, [], "open", None
        while True:
            left = entered + timedelta(days=r.lognormvariate(0, 0.7) * DAYS[here])
            if left > AS_OF:
                visits.append((here, entered, None))
                break
            visits.append((here, entered, left))
            if r.random() < LOSS[here] * risk:
                status, closed = "lost", left
                break
            if here == len(STAGES) - 1:
                status, closed = "won", left
                break
            roll = r.random()
            if roll < 0.06 and here > 0:
                here -= 1                              # sent back a step
            elif roll < 0.14 and here < len(STAGES) - 2:
                here += 2                              # skipped a step
            else:
                here += 1
            entered = left

        amount = "" if here <= 1 and r.random() < 0.35 else round(r.lognormvariate(9.2, 0.6) / 100) * 100
        rows["deals"].append((deal, f"DEMO-D{deal:04}", r.randint(1, 180), 1, here + 1, r.randint(1, 4),
                              "" if r.random() < 0.05 else source, amount, "USD", status, stamp(created), stamp(closed), ""))
        for stage, start, end in visits:
            rows["deal_stage_history"].append((len(rows["deal_stage_history"]) + 1, deal, stage + 1, stamp(start), stamp(end)))

        people = r.sample(range(1, 321), r.choice([1, 1, 2, 3]))
        rows["deal_people"] += [(deal, person) for person in people]
        for _ in range(r.randint(1, 7)):
            when = created + (min(closed or AS_OF, AS_OF) - created) * r.random()
            activity = len(rows["activities"]) + 1
            rows["activities"].append((activity, r.choice(["call", "email", "email", "meeting", "note", "sms"]), stamp(when), ""))
            rows["activity_links"].append((activity, "", deal))
            rows["activity_links"] += [(activity, person, "") for person in people]

        def task(title, due, done=None):
            rows["tasks"].append((len(rows["tasks"]) + 1, title, deal, due.strftime("%Y-%m-%d"), stamp(done)))
        done = created + timedelta(hours=20)
        if done < AS_OF:
            task("First call", done, done)
        if status == "open":
            roll = r.random()
            if roll < 0.60:
                task("Follow up", AS_OF + timedelta(days=r.randint(0, 14)))
            if roll < 0.15 or 0.60 <= roll < 0.75:
                task("Send details", AS_OF - timedelta(days=r.randint(1, 20)))
    return rows


COLUMNS = {
    "users": "id,full_name",
    "sources": "id,name",
    "pipelines": "id,name",
    "stages": "id,pipeline_id,name,position",
    "companies": "id,name,deleted_at",
    "people": "id,full_name,deleted_at",
    "deals": "id,name,company_id,pipeline_id,stage_id,owner_id,source_id,amount,currency,status,created_at,closed_at,deleted_at",
    "deal_people": "deal_id,person_id",
    "deal_stage_history": "id,deal_id,stage_id,entered_at,left_at",
    "activities": "id,kind,occurred_at,deleted_at",
    "activity_links": "activity_id,person_id,deal_id",
    "tasks": "id,title,deal_id,due_on,completed_at",
}

if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    for name, rows in make().items():
        with open(OUT / f"{name}.csv", "w", newline="") as f:
            writer = csv.writer(f, lineterminator="\n")
            writer.writerow(COLUMNS[name].split(","))
            writer.writerows(rows)
        print(f"{name}.csv: {len(rows)} rows")
