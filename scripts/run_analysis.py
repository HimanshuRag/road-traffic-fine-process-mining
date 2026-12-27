"""Run the road traffic fine process-mining analysis end to end.

Steps
1. Convert the XES log to data/events.csv (scripts/prepare_events.py).
2. Load it into outputs/traffic_fines.db (SQLite) and build case_summary (sql/01).
3. Run every query in sql/01..04 and export each result to outputs/tables/.
4. Compute the illustrative automation sizing from the SQL outputs.
5. Draw the charts in outputs/charts/ (SVG and PNG).
6. Write outputs/tables/pipeline_summary.json with the headline numbers.

Usage: python scripts/run_analysis.py
"""
import csv
import json
import sqlite3
import subprocess
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import pandas as pd  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
SQL = ROOT / "sql"
OUT = ROOT / "outputs"
TABLES = OUT / "tables"
CHARTS = OUT / "charts"
DB = OUT / "traffic_fines.db"

# Illustrative planning assumptions for the automation business case.
# They are NOT observed in the event log.
ASSUMPTIONS = {
    "dispatch_monitor": {
        "description": "Daily aging worklist for fines not yet sent, with alerts at day 60 and day 75 after creation.",
        "minutes_saved_per_flagged_fine": {"low": 2, "base": 4, "high": 6},
    },
    "payment_reminder": {
        "description": "Reminder before the penalty date for notified fines that are still unpaid.",
        "share_of_unpaid_notified_fines_reached": {"low": 0.50, "base": 0.70, "high": 0.90},
        "extra_share_paying_before_penalty": {"low": 0.02, "base": 0.05, "high": 0.08},
    },
    "appeal_follow_up": {
        "description": "Tracker that flags prefecture appeals with no recorded result after a set number of days.",
        "minutes_per_appeal_review": {"low": 5, "base": 10, "high": 15},
    },
    "hourly_cost_eur": {"low": 20, "base": 25, "high": 30},
}


def split_statements(text: str):
    """Split a script into (leading_comment, statement) pairs."""
    stmts, buf = [], []
    for line in text.splitlines():
        buf.append(line)
        if line.rstrip().endswith(";"):
            block = "\n".join(buf)
            stmts.append(block)
            buf = []
    return stmts


def query_id(stmt: str):
    for line in stmt.splitlines():
        s = line.strip()
        if s.startswith("-- ") and len(s) > 8 and s[3:5] in {"DQ", "PV", "SL", "AU"} and s[5] == "-":
            return s[3:8], s[9:].strip()
    return None, None


def run_sql_file(con, path: Path, results: dict):
    for stmt in split_statements(path.read_text()):
        body = "\n".join(l for l in stmt.splitlines() if not l.strip().startswith("--")).strip()
        if not body:
            continue
        qid, title = query_id(stmt)
        if body.upper().startswith(("SELECT", "WITH")):
            df = pd.read_sql_query(stmt, con)
            if qid:
                df.to_csv(TABLES / f"{qid}.csv", index=False)
                results[qid] = df
        else:
            con.executescript(stmt)
    con.commit()


def load_events(con):
    con.execute("DROP TABLE IF EXISTS events")
    con.executescript((SQL / "01_load_and_data_quality.sql").read_text().split("-- Case-level summary")[0])
    with open(DATA / "events.csv", newline="") as fh:
        reader = csv.reader(fh)
        header = next(reader)
        rows = ([v if v != "" else None for v in r] for r in reader)
        con.executemany(f"INSERT INTO events ({', '.join(header)}) VALUES ({', '.join('?' * len(header))})", rows)
    con.commit()


def build_case_summary(con, results):
    text = (SQL / "01_load_and_data_quality.sql").read_text()
    rest = "-- Case-level summary" + text.split("-- Case-level summary", 1)[1]
    for stmt in split_statements(rest):
        body = "\n".join(l for l in stmt.splitlines() if not l.strip().startswith("--")).strip()
        if not body:
            continue
        qid, _ = query_id(stmt)
        if body.upper().startswith(("SELECT", "WITH")):
            df = pd.read_sql_query(stmt, con)
            df.to_csv(TABLES / f"{qid}.csv", index=False)
            results[qid] = df
        else:
            con.executescript(stmt)
    con.commit()


def automation_sizing(results: dict) -> pd.DataFrame:
    au02 = results["AU-02"].iloc[0]
    au03 = results["AU-03"].iloc[0]
    au04 = results["AU-04"].iloc[0]
    years_span = 13.46  # 2000-01-01 to 2013-06-18, used only to annualise appeal volume
    appeals_without_result_per_year = au04["appeals_without_result"] / years_span
    notified_per_year = au02["avg_fines_notified"]
    unpaid_share = au03["pct_unpaid_when_penalty_added"] / 100
    rows = []
    for scen in ["low", "base", "high"]:
        rate = ASSUMPTIONS["hourly_cost_eur"][scen]
        # 1. Dispatch monitor: volume of fines sent after day 60 is the population a day-60 alert would flag.
        flagged = au02["avg_sent_after_60_days"]
        mins = ASSUMPTIONS["dispatch_monitor"]["minutes_saved_per_flagged_fine"][scen]
        dispatch_hours = flagged * mins / 60
        # 2. Payment reminder: notified fines unpaid at penalty x reach x extra payment share.
        unpaid_notified = notified_per_year * unpaid_share
        reach = ASSUMPTIONS["payment_reminder"]["share_of_unpaid_notified_fines_reached"][scen]
        uplift = ASSUMPTIONS["payment_reminder"]["extra_share_paying_before_penalty"][scen]
        extra_payers = unpaid_notified * reach * uplift
        # 3. Appeal follow-up review effort.
        review_mins = ASSUMPTIONS["appeal_follow_up"]["minutes_per_appeal_review"][scen]
        appeal_hours = appeals_without_result_per_year * review_mins / 60
        rows.append({
            "scenario": scen,
            "hourly_cost_eur": rate,
            "dispatch_fines_flagged_per_year": round(flagged),
            "dispatch_minutes_saved_per_fine": mins,
            "dispatch_hours_saved_per_year": round(dispatch_hours, 1),
            "dispatch_value_eur_per_year": round(dispatch_hours * rate),
            "notified_fines_per_year": round(notified_per_year),
            "unpaid_notified_fines_per_year": round(unpaid_notified),
            "reminder_reach": reach,
            "reminder_extra_payment_share": uplift,
            "reminder_extra_payers_per_year": round(extra_payers, 1),
            "appeals_without_result_per_year": round(appeals_without_result_per_year, 1),
            "appeal_review_minutes": review_mins,
            "appeal_review_hours_per_year": round(appeal_hours, 1),
            "appeal_review_value_eur_per_year": round(appeal_hours * rate),
        })
    df = pd.DataFrame(rows)
    df.to_csv(TABLES / "automation_sizing_scenarios.csv", index=False)
    pd.DataFrame([
        {"assumption": "dispatch monitor minutes saved per flagged fine", **ASSUMPTIONS["dispatch_monitor"]["minutes_saved_per_flagged_fine"]},
        {"assumption": "reminder reach (share of unpaid notified fines)", **ASSUMPTIONS["payment_reminder"]["share_of_unpaid_notified_fines_reached"]},
        {"assumption": "reminder extra share paying before penalty", **ASSUMPTIONS["payment_reminder"]["extra_share_paying_before_penalty"]},
        {"assumption": "appeal review minutes per appeal", **ASSUMPTIONS["appeal_follow_up"]["minutes_per_appeal_review"]},
        {"assumption": "hourly cost (EUR)", **ASSUMPTIONS["hourly_cost_eur"]},
    ]).to_csv(TABLES / "automation_assumptions.csv", index=False)
    return df


def save(fig, name):
    fig.tight_layout()
    fig.savefig(CHARTS / f"{name}.svg")
    fig.savefig(CHARTS / f"{name}.png", dpi=130)
    plt.close(fig)


def charts(results, sizing):
    plt.rcParams.update({"font.size": 10, "axes.spines.top": False, "axes.spines.right": False})

    # 1. Outcome mix, mature cohort
    o = results["PV-05"].sort_values("outcome_code")
    labels = [f"{r.outcome_code}  {r.outcome}" for r in o.itertuples()]
    fig, ax = plt.subplots(figsize=(9, 4.2))
    colors = ["#2a7f62", "#4c78a8", "#f2b134", "#c44536", "#8c6bb1"]
    bars = ax.barh(labels[::-1], o["pct_of_fines"][::-1], color=colors[::-1])
    for b, (pct, n) in zip(bars, zip(o["pct_of_fines"][::-1], o["fines"][::-1])):
        ax.text(b.get_width() + 0.4, b.get_y() + b.get_height() / 2, f"{pct:.2f}%  ({n:,})", va="center")
    ax.set_xlim(0, max(o["pct_of_fines"]) * 1.3)
    ax.set_xlabel("Share of mature-cohort fines (%)")
    ax.set_title("How fines end: outcome classes, mature cohort")
    save(fig, "01_outcome_mix_mature_cohort")

    # 2. Dispatch delay by creation year
    s = results["SL-02"]
    fig, ax = plt.subplots(figsize=(9, 4.4))
    x = s["creation_year"].astype(int)
    ax.bar(x, s["pct_sent_after_90_days"], color="#4c78a8", label="Sent more than 90 days after creation (%)")
    ax.set_ylabel("Share of sent fines (%)")
    ax.set_xlabel("Creation year")
    ax2 = ax.twinx()
    ax2.plot(x, s["median_create_to_send_days"], color="#c44536", marker="o", label="Median days from creation to sending")
    ax2.axhline(90, color="#c44536", linestyle="--", linewidth=1, label="Proposed 90-day dispatch threshold")
    ax2.set_ylabel("Days")
    ax2.spines.top.set_visible(False)
    h1, l1 = ax.get_legend_handles_labels()
    h2, l2 = ax2.get_legend_handles_labels()
    ax.legend(h1 + h2, l1 + l2, loc="upper right", frameon=False, fontsize=8)
    ax.set_title("Dispatch delay by creation year (2012-2013 are partly censored)")
    save(fig, "02_dispatch_delay_by_year")

    # 3. Milestone durations
    m = results["SL-01"]
    fig, ax = plt.subplots(figsize=(9, 4.2))
    y = range(len(m))
    ax.hlines(y, m["p25_days"], m["p90_days"], color="#9ecae1", linewidth=6, label="P25 to P90")
    ax.plot(m["median_days"], y, "o", color="#08519c", label="Median")
    ax.set_yticks(list(y), m["milestone"])
    ax.invert_yaxis()
    ax.set_xlabel("Days")
    ax.set_title("Time between milestones (full log)")
    ax.legend(frameon=False)
    save(fig, "03_milestone_durations")

    # 4. Dispatch band vs unpaid not collected
    b = results["SL-04"]
    fig, ax = plt.subplots(figsize=(9, 4.2))
    labels = [v.split(". ", 1)[1] for v in b["dispatch_band"]]
    ax.plot(labels, b["pct_unpaid_not_collected"], marker="o", color="#8c6bb1", label="Sent, no payment, not sent to collection")
    ax.plot(labels, b["pct_sent_to_collection"], marker="s", color="#c44536", label="Sent to collection")
    ax.plot(labels, b["pct_sent_paid"], marker="^", color="#2a7f62", label="Sent and paid")
    for xi, yi in zip(labels, b["pct_unpaid_not_collected"]):
        ax.text(xi, yi + 1.5, f"{yi:.1f}%", ha="center", fontsize=8, color="#8c6bb1")
    ax.set_xlabel("Days from Create Fine to Send Fine")
    ax.set_ylabel("Share of sent fines (%)")
    ax.set_title("Outcome by dispatch delay, mature cohort (association, not causation)")
    ax.legend(frameon=False, fontsize=8)
    save(fig, "04_outcome_by_dispatch_delay")


def main():
    TABLES.mkdir(parents=True, exist_ok=True)
    CHARTS.mkdir(parents=True, exist_ok=True)
    subprocess.run([sys.executable, str(ROOT / "scripts" / "prepare_events.py")], check=True)
    if DB.exists():
        DB.unlink()
    con = sqlite3.connect(DB)
    results = {}
    load_events(con)
    build_case_summary(con, results)
    for f in ["02_variants_and_outcomes.sql", "03_sla_and_bottlenecks.sql", "04_automation_opportunity.sql"]:
        run_sql_file(con, SQL / f, results)
    sizing = automation_sizing(results)
    charts(results, sizing)

    # Headline numbers for README verification
    summary = {qid: df.to_dict(orient="records") for qid, df in sorted(results.items())}
    summary["automation_sizing_scenarios"] = sizing.to_dict(orient="records")
    (TABLES / "pipeline_summary.json").write_text(json.dumps(summary, indent=2, default=str))
    con.close()
    print(f"Done. {len(results)} query outputs in {TABLES.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
