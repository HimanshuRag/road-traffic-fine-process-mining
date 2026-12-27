"""Consistency checks for the committed outputs and the README.

Run from the repository root: python -m pytest tests -v
The tests read outputs/tables/, so they work without rebuilding the database.
"""
import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path

import pandas as pd
import pytest

ROOT = Path(__file__).resolve().parents[1]
TABLES = ROOT / "outputs" / "tables"
README = ROOT / "README.md"


def table(name):
    return pd.read_csv(TABLES / f"{name}.csv")


def test_log_profile_matches_source_metadata():
    dq1 = table("DQ-01").iloc[0]
    assert dq1["cases"] == 150370
    assert dq1["events"] == 561470
    assert table("DQ-02")["events"].sum() == dq1["events"]
    assert (table("DQ-03").iloc[0][["cases_not_starting_with_create", "cases_with_multiple_create", "cases_without_create"]] == 0).all()


def test_outcome_classes_add_up():
    full = table("PV-04")
    mature = table("PV-05")
    assert full["fines"].sum() == 150370
    assert mature["fines"].sum() == table("PV-06").iloc[0]["fines"]
    assert mature["pct_of_fines"].sum() == pytest.approx(100, abs=0.05)
    assert "B" not in set(full["outcome_code"])


def test_appeal_counts_consistent():
    au4 = table("AU-04").iloc[0]
    dq8 = table("DQ-08").iloc[0]
    assert au4["appeals_with_result"] + au4["appeals_without_result"] == au4["appeals_sent"]
    assert au4["appeals_without_result"] == dq8["sent_without_result"]


def test_penalty_rule_is_exactly_60_days():
    sl6 = table("SL-06")
    assert list(sl6["notification_to_penalty_days"]) == [60]


def test_pipeline_summary_matches_csv_outputs():
    summary = json.loads((TABLES / "pipeline_summary.json").read_text())
    for qid in ["DQ-01", "PV-05", "SL-01", "SL-03", "AU-04"]:
        assert summary[qid] == json.loads(table(qid).to_json(orient="records"))


def test_automation_sizing_uses_stated_assumptions():
    s = table("automation_sizing_scenarios").set_index("scenario")
    base = s.loc["base"]
    assert base["dispatch_hours_saved_per_year"] == pytest.approx(
        base["dispatch_fines_flagged_per_year"] * base["dispatch_minutes_saved_per_fine"] / 60, abs=0.1)
    assert base["dispatch_value_eur_per_year"] == pytest.approx(
        base["dispatch_hours_saved_per_year"] * base["hourly_cost_eur"], abs=1)


def test_bpmn_files_are_well_formed():
    ns = {"b": "http://www.omg.org/spec/BPMN/20100524/MODEL"}
    for name in ["as_is_process.bpmn", "to_be_process.bpmn"]:
        root = ET.parse(ROOT / "process" / name).getroot()
        ids = {e.get("id") for e in root.iter()}
        flows = root.findall(".//b:sequenceFlow", ns)
        assert flows
        for f in flows:
            assert f.get("sourceRef") in ids and f.get("targetRef") in ids


def _allowed_numbers():
    allowed = set()
    frames = [pd.read_csv(p) for p in TABLES.glob("*.csv")]
    values = []
    for df in frames:
        for col in df.columns:
            for v in df[col]:
                if isinstance(v, (int, float)) and pd.notna(v):
                    values.append(float(v))
    # derived totals quoted in the README
    pv5 = table("PV-05").set_index("outcome_code")
    values.append(float(pv5.loc["D", "fines"] + pv5.loc["E", "fines"]))
    values.append(float(pv5.loc["D", "pct_of_fines"] + pv5.loc["E", "pct_of_fines"]))
    au5 = table("AU-05")
    for col in ["unresolved_no_notification", "fine_amount_eur", "postal_expense_eur"]:
        values.append(float(au5[col].sum()))
    for v in values:
        for fmt in ["{:.0f}", "{:.1f}", "{:.2f}", "{:,.0f}", "{:,.1f}", "{:,.2f}"]:
            allowed.add(fmt.format(v))
        if float(v).is_integer():
            allowed.add(str(int(v)))
    return allowed


def test_readme_numbers_exist_in_outputs():
    text = README.read_text(encoding="utf-8")
    # ignore DOI, file names, dates, query ids and code blocks' paths
    text = re.sub(r"10\.4121/\S+", " ", text)
    text = re.sub(r"\b\d{4}-\d{2}-\d{2}\b", " ", text)
    text = re.sub(r"\b(DQ|PV|SL|AU|US|UAT)-\d+\b", " ", text)
    text = re.sub(r"\b\d{2}_[\w]+", " ", text)
    text = re.sub(r"sql/\d{2}", " ", text)
    allowed = _allowed_numbers()
    # documented design thresholds, band labels and the dataset citation year
    allowed |= {"60", "75", "90", "120", "150", "151", "180", "2015"}
    tokens = re.findall(r"\d[\d,]*(?:\.\d+)?", text)
    missing = sorted({t.rstrip(",") for t in tokens if t.rstrip(",") not in allowed and t.rstrip(",").replace(",", "") not in allowed})
    assert not missing, f"README numbers not found in outputs: {missing}"


def test_readme_disclosures_and_links():
    text = README.read_text(encoding="utf-8")
    assert "Real public data" in text
    assert "Illustrative assumptions" in text or "illustrative assumptions" in text
    for chart in ["01_outcome_mix_mature_cohort.svg", "02_dispatch_delay_by_year.svg",
                  "03_milestone_durations.svg", "04_outcome_by_dispatch_delay.svg"]:
        assert f"outputs/charts/{chart}" in text
        assert (ROOT / "outputs" / "charts" / chart).exists()
    for link in re.findall(r"\]\((?!http)([^)#]+)\)", text):
        assert (ROOT / link).exists(), link
