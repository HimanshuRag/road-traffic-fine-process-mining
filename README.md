# Road Traffic Fine Process Mining and SLA Design

Business analyst case study on the real public Road Traffic Fine Management Process event log (2000-2013). It reconstructs how fines move from creation to payment or credit collection, finds where time is lost, and turns the findings into proposed SLA thresholds, user stories, As-Is / To-Be process models and an illustrative automation sizing.

**Author:** Himanshu Raghav ([GitHub: HimanshuRag](https://github.com/HimanshuRag)) · Business Analyst & Operations

## Business question

Where does the road traffic fine process lose time and money, and which monitoring or automation controls would a fines office put in place first?

Sub-questions:

1. How do fines end: paid early, paid after sending, handed to credit collection, or left unresolved?
2. How long does each step take, and which step is the main bottleneck the office controls?
3. Has dispatch performance changed over the years?
4. Is a longer dispatch delay associated with worse outcomes?
5. Which data-quality gaps limit what the log can tell us?
6. What volume would a dispatch monitor, a payment reminder and an appeal follow-up tracker handle?

## Approach

1. **Prepare.** `scripts/prepare_events.py` converts the XES log to `data/events.csv` (one row per event) and checks the file MD5. Timestamps are converted to the Europe/Rome calendar date so day differences are exact.
2. **Model in SQL.** `sql/01_load_and_data_quality.sql` loads the events into SQLite and builds `case_summary`, one row per fine, with milestone dates and an outcome class.
3. **Analyse.** `sql/02` covers variants and outcomes, `sql/03` covers durations and dispatch SLA, and `sql/04` sizes the automation opportunities. Each query writes one CSV to `outputs/tables/`.
4. **Cohort control.** Outcome rates use a **mature cohort**: fines created on or before 2010-06-18, so each has at least 3 years of follow-up before the log ends on 2013-06-18. Collection handover has a median of 638 days from creation, and 95.6% of observed handovers occur within 3 years (SL-09). Fines from 2012-2013 are right-censored (DQ-09).
5. **Design.** KPI definitions, proposed SLA thresholds, user stories with Gherkin acceptance criteria, UAT outline, BPMN As-Is / To-Be models and Power Automate sketches are in `docs/` and `process/`.
6. **Size.** `scripts/run_analysis.py` combines observed volumes with stated planning assumptions to produce low / base / high automation scenarios.

Outcome classes (see [docs/kpi_definitions.md](docs/kpi_definitions.md)):

| Code | Outcome |
|---|---|
| A | Paid before the fine was sent |
| C | Sent, paid, not sent to collection |
| D | Sent to collection after a payment |
| E | Sent to collection, no payment recorded |
| F | Sent, no payment, not sent to collection |

## Data disclosure

| Category | What it covers |
|---|---|
| **Real public data** | Road Traffic Fine Management Process event log from 4TU.ResearchData (de Leoni and Mannhardt, 2015), DOI [10.4121/uuid:270fd440-1057-4fb9-89a9-b699b47990f5](https://doi.org/10.4121/uuid:270fd440-1057-4fb9-89a9-b699b47990f5). All counts, rates, durations, variants and data-quality findings come from this log through SQL. See [data/README.md](data/README.md). |
| **Illustrative assumptions** | Proposed SLA thresholds (for example 90 days for dispatch) are design targets, not service levels recorded in the source system. Automation savings (minutes saved, reminder reach and uplift, hourly cost) are planning assumptions, not measurements. Dispatch-delay differences are associations, not causal effects. |

## Key verified metrics

| Metric | Value | Source |
|---|---:|---|
| Cases (fines) | 150,370 | DQ-01 |
| Events | 561,470 | DQ-01 |
| Distinct activities | 11 | DQ-01 |
| Log period | 2000-01-01 to 2013-06-18 | DQ-01 |
| Mature cohort fines | 129,583 | PV-05, PV-06 |
| Distinct process variants | 231 | PV-01 |
| Share of cases in top 3 variants | 81.96% | PV-01 |
| Mature cohort: paid before sending (A) | 38,600 (29.79%) | PV-05 |
| Mature cohort: sent, paid, not collected (C) | 18,730 (14.45%) | PV-05 |
| Mature cohort: sent to collection (D + E) | 52,368 (40.41%) | PV-05 |
| Mature cohort: sent, no payment, not collected (F) | 19,885 (15.35%) | PV-05 |
| Median days, creation to sending | 88 | SL-01 |
| P90 days, creation to sending | 136 | SL-01 |
| Sent fines dispatched after 90 days, mature cohort | 48,578 of 90,983 (53.39%) | SL-03 |
| Median days, penalty to credit collection | 488 | SL-01 |
| Prefecture appeals with no recorded result | 3,185 of 4,141 (76.9%) | AU-04, DQ-08 |

All values are produced by `scripts/run_analysis.py` and stored in `outputs/tables/`.

## Findings

### 1. Data quality is structurally sound, with a few limits

- Every case starts with `Create Fine`, no case has more than one `Create Fine`, and no event is dated before the previous event in its trace (DQ-03, DQ-04).
- 9,290 case-days contain more than one event, so ordering within a day relies on the trace order (DQ-05).
- In 50 of 69,715 cases with a payment, the sum of payment amounts differs from the last cumulative total (DQ-06).
- 36 fines have a zero amount, and 504 fines carry a dismissal code (24 distinct codes) (DQ-07).
- 43 appeals have a recorded result without a `Send Appeal to Prefecture` event (DQ-08).

### 2. Most fines follow a few paths

The log has 231 variants. The top 3 cover 81.96% of cases and the top 10 cover 98.06% (PV-01). The largest variants are the collection path `Create Fine > Send Fine > Insert Fine Notification > Add penalty > Send for Credit Collection` (56,482 cases, 37.56%), `Create Fine > Payment` (46,371 cases, 30.84%) and `Create Fine > Send Fine` (20,385 cases, 13.56%) (PV-02).

### 3. Outcomes in the mature cohort

![Outcome mix, mature cohort](outputs/charts/01_outcome_mix_mature_cohort.svg)

| Outcome | Fines | Share |
|---|---:|---:|
| A Paid before the fine was sent | 38,600 | 29.79% |
| C Sent, paid, not sent to collection | 18,730 | 14.45% |
| D Sent to collection after a payment | 1,961 | 1.51% |
| E Sent to collection, no payment recorded | 50,407 | 38.90% |
| F Sent, no payment, not sent to collection | 19,885 | 15.35% |

- Of the 19,885 fines in outcome F, 16,782 (84.40%) have no notification recorded, 2,634 (13.25%) have an appeal recorded and 469 (2.36%) have a dismissal code (PV-07).
- Of the 18,730 fines in outcome C, 11,808 (63.04%) paid only after the penalty was added (PV-08).
- Money view, mature cohort: EUR 5,634,188.22 in fine amounts, EUR 3,010,378.07 collected, and EUR 1,039,704.46 in postal expense, of which EUR 803,491.67 was spent on fines with no payment (PV-06). Fines handed to collection with no payment recorded total EUR 2,410,418.63 in fine amounts. The log does not show what the collection agency recovered afterwards.

### 4. Dispatch is the slowest step the office controls, and it changed sharply over time

![Dispatch delay by year](outputs/charts/02_dispatch_delay_by_year.svg)

![Milestone durations](outputs/charts/03_milestone_durations.svg)

| Milestone | Cases | Median days | P90 days |
|---|---:|---:|---:|
| Create Fine -> Send Fine | 103,987 | 88 | 136 |
| Send Fine -> Insert Fine Notification | 79,860 | 15 | 30 |
| Insert Fine Notification -> Add penalty | 79,860 | 60 | 60 |
| Add penalty -> Send for Credit Collection | 59,013 | 488 | 787 |
| Create Fine -> Send for Credit Collection | 59,013 | 638 | 987 |

- All 79,860 penalties are added exactly 60 days after notification (SL-06), so penalty timing is systematic and not a bottleneck.
- Share of sent fines dispatched more than 90 days after creation: 8.3% in 2000, 92.4% in 2004, 96.6% in 2005, 95.0% in 2006, then 10.1% in 2011 (SL-02). Median dispatch time was 129 days in 2004 and 52 days in 2011.
- In the mature cohort, 53.39% of sent fines were dispatched after 90 days and 28.59% after 120 days (SL-03).
- Collection handover is late: median 488 days after the penalty, P90 787 days (SL-01).

### 5. Longer dispatch delay is associated with more unresolved fines

![Outcome by dispatch delay](outputs/charts/04_outcome_by_dispatch_delay.svg)

Among sent fines in the mature cohort, the share that were sent, unpaid and not collected rises from 10.7% when dispatched within 30 days to 21.0% (61-90 days), 27.2% (121-150 days) and 33.6% (151+ days) (SL-04). Within each period the gap is smaller but in the same direction for unresolved fines. For example, in 2000-2003 the unresolved share is 12.3% for fines sent within 90 days and 16.3% for fines sent later; in 2004-2006 it is 17.3% against 27.7% (SL-05). These are associations: offence mix and delivery conditions are not controlled.

### 6. Appeal results are often missing

3,185 of 4,141 appeals sent to the prefecture (76.9%) have no recorded result (AU-04). In the mature cohort, 2,634 fines with an appeal recorded ended with no payment and no collection handover (PV-10).

## Recommendations

1. **Dispatch aging monitor (Must).** Daily worklist of unsent fines with alerts at day 60 and day 75, and a proposed target of at least 95% of sent fines dispatched within 90 days. Dispatch is the slowest office-controlled step, and late dispatch is associated with more unresolved fines.
2. **Delivery exception queue (Should).** Weekly list of fines sent with no notification recorded, no payment and no appeal. Across all years, 19,899 such fines carry EUR 872,896.67 in fine amounts and EUR 251,616.56 in postal expense (AU-05).
3. **Payment reminder before the penalty (Should).** 66,100 of 70,182 notified fines in the mature cohort (94.2%) were unpaid when the penalty was added (AU-03).
4. **Appeal result status (Should).** Require a result or closure reason for every appeal sent to the prefecture, and flag appeals with no result after 90 days.
5. **Collection handover review (Could).** Review unpaid penalised fines 180 days after the penalty, instead of a median wait of 488 days.
6. **Data-quality checks with each KPI refresh (Must).** Report payment-total mismatches and appeal status gaps next to the KPIs.

Details: [requirements, user stories and UAT](docs/requirements_user_stories_uat.md), [BPMN As-Is / To-Be and automation](docs/bpmn_as_is_to_be_and_automation.md), [KPI definitions](docs/kpi_definitions.md).

## Illustrative automation sizing

Observed volumes, 2007-2011 average per year (AU-02): 10,964 fines created, 7,321 sent, 5,159 sent more than 60 days after creation, 3,207 sent more than 90 days after creation, 5,588 notified. Appeals without a recorded result average about 236.6 per year over the log period.

| Assumption | Low | Base | High |
|---|---:|---:|---:|
| Dispatch monitor: minutes saved per flagged fine | 2 | 4 | 6 |
| Reminder reach (share of unpaid notified fines) | 0.50 | 0.70 | 0.90 |
| Reminder: extra share paying before penalty | 0.02 | 0.05 | 0.08 |
| Appeal review minutes per appeal | 5 | 10 | 15 |
| Hourly cost (EUR) | 20 | 25 | 30 |

| Scenario | Dispatch hours saved / year | Dispatch value (EUR / year) | Reminder: extra payers / year | Appeal review hours / year | Appeal review value (EUR / year) |
|---|---:|---:|---:|---:|---:|
| Low | 172.0 | 3,439 | 52.6 | 19.7 | 394 |
| Base | 343.9 | 8,598 | 184.2 | 39.4 | 986 |
| High | 515.9 | 15,477 | 379.0 | 59.2 | 1,775 |

These savings are **illustrative assumptions** applied to observed volumes. They are not measured savings, and the reminder figures are extra payers, not euros, because the penalty uplift is not in the log. Source: `outputs/tables/automation_sizing_scenarios.csv` and `outputs/tables/automation_assumptions.csv`.

## Repository structure

```text
road-traffic-fine-process-mining/
  data/
    README.md                                   source, DOI, licence, download instructions
    Road_Traffic_Fine_Management_Process.xes.gz original 4TU event log (not stored on GitHub; download it)
    DATA.xml                                    4TU dataset metadata
  scripts/
    download_data.py                            downloads and verifies the 4TU files
    prepare_events.py                           XES -> data/events.csv (gitignored)
    run_analysis.py                             SQLite load, SQL execution, sizing, charts
  sql/
    01_load_and_data_quality.sql
    02_variants_and_outcomes.sql
    03_sla_and_bottlenecks.sql
    04_automation_opportunity.sql
  process/
    as_is_process.bpmn                          BPMN 2.0 As-Is model
    to_be_process.bpmn                          BPMN 2.0 To-Be model
  docs/
    kpi_definitions.md
    requirements_user_stories_uat.md
    bpmn_as_is_to_be_and_automation.md
  outputs/
    tables/                                     one CSV per query, sizing tables, pipeline_summary.json
    charts/                                     SVG and PNG charts
  tests/test_outputs.py                         output and README consistency checks
  requirements.txt
```

## How to reproduce

```bash
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
python scripts/download_data.py
python scripts/run_analysis.py
python -m pytest tests -v
```

The original log `data/Road_Traffic_Fine_Management_Process.xes.gz` is not stored in this GitHub repository because it is a binary file. Download it from 4TU.ResearchData before running the analysis: `python scripts/download_data.py`. That script fetches the public dataset (DOI [10.4121/uuid:270fd440-1057-4fb9-89a9-b699b47990f5](https://doi.org/10.4121/uuid:270fd440-1057-4fb9-89a9-b699b47990f5)) and checks the MD5. `data/DATA.xml` is included. `run_analysis.py` rebuilds `data/events.csv` and `outputs/traffic_fines.db`; both are gitignored because of their size. Result tables and charts are committed so the findings can be reviewed without running anything. SVG charts carry a generation timestamp, so their file hash changes between runs even when the chart is identical.

## BA skills demonstrated

Process mining with SQL (variants, directly-follows, milestone durations) · cohort design for right-censored data · data-quality auditing · KPI and SLA design · BPMN 2.0 As-Is / To-Be modelling · user stories, Gherkin acceptance criteria and UAT · Power Automate workflow design · scenario sizing with explicit assumptions.
