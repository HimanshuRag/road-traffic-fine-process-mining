"""Convert the Road Traffic Fine Management Process XES log to a flat CSV event log.

Input : data/Road_Traffic_Fine_Management_Process.xes.gz (4TU.ResearchData, see data/README.md)
Output: data/events.csv (gitignored, rebuilt on every run)

Timestamps in the XES file are local Italian time (midnight, +01:00 or +02:00).
They are converted to the Europe/Rome calendar date so that day differences are exact.
Only the Python standard library is required.
"""
import csv
import gzip
import hashlib
import sys
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
XES = ROOT / "data" / "Road_Traffic_Fine_Management_Process.xes.gz"
OUT = ROOT / "data" / "events.csv"
EXPECTED_MD5 = "dc4cae9a592938af92932ca6c043baeb"

COLS = ["case_id", "event_seq", "activity", "event_date", "resource", "amount",
        "payment_amount", "total_payment_amount", "expense", "article", "points",
        "vehicle_class", "dismissal", "notification_type", "last_sent"]
SRC = {"resource": "org:resource", "amount": "amount", "payment_amount": "paymentAmount",
       "total_payment_amount": "totalPaymentAmount", "expense": "expense", "article": "article",
       "points": "points", "vehicle_class": "vehicleClass", "dismissal": "dismissal",
       "notification_type": "notificationType", "last_sent": "lastSent"}


def rome_offset(naive_utc: datetime) -> timedelta:
    """EU summer time: last Sunday of March 01:00 UTC to last Sunday of October 01:00 UTC."""
    y = naive_utc.year
    def last_sunday(month):
        d = datetime(y, month, 31)
        return d - timedelta(days=(d.weekday() + 1) % 7)
    start = last_sunday(3) + timedelta(hours=1)
    end = last_sunday(10) + timedelta(hours=1)
    return timedelta(hours=2 if start <= naive_utc < end else 1)


def local_date(value: str) -> str:
    dt = datetime.fromisoformat(value)
    if dt.tzinfo is None:
        return dt.date().isoformat()
    utc = dt.astimezone(timezone.utc).replace(tzinfo=None)
    return (utc + rome_offset(utc)).date().isoformat()


def main() -> None:
    if not XES.exists():
        sys.exit(f"Missing {XES}. Run: python scripts/download_data.py")
    md5 = hashlib.md5(XES.read_bytes()).hexdigest()
    if md5 != EXPECTED_MD5:
        sys.exit(f"MD5 mismatch for {XES.name}: {md5} (expected {EXPECTED_MD5})")
    cases = events = 0
    with gzip.open(XES, "rb") as fh, open(OUT, "w", newline="") as out:
        w = csv.writer(out)
        w.writerow(COLS)
        for _, el in ET.iterparse(fh, events=("end",)):
            if el.tag != "trace":
                continue
            cases += 1
            case_id = next(c.get("value") for c in el if c.get("key") == "concept:name")
            seq = 0
            for ev in el:
                if ev.tag != "event":
                    continue
                seq += 1
                a = {c.get("key"): c.get("value") for c in ev}
                row = [case_id, seq, a["concept:name"], local_date(a["time:timestamp"])]
                row += [a.get(SRC[c], "") for c in COLS[4:]]
                w.writerow(row)
                events += 1
            el.clear()
    print(f"Wrote {OUT.relative_to(ROOT)}: {cases:,} cases, {events:,} events (MD5 verified)")


if __name__ == "__main__":
    main()
