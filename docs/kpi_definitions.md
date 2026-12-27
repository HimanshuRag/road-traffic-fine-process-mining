# KPI Definitions and SLA Design

Project: Road Traffic Fine Process Mining and SLA Design
Author: Himanshu Raghav

All KPIs are computed from the event log by the SQL files in `sql/`. Thresholds marked **proposed** are design targets for monitoring. They are not service levels recorded in the source system, and this project does not claim that any legal deadline was breached.

## Population rules

| Term | Definition |
|---|---|
| Case (fine) | One trace in the event log, identified by `case_id`. |
| Full log | All 150,370 fines created from 2000-01-01 to 2013-06-18. |
| Mature cohort | Fines created on or before 2010-06-18, so each has at least 3 years of follow-up before the log ends on 2013-06-18. Used for outcome rates, because collection handover has a median of 638 days from creation and 95.6% of observed handovers occur within 3 years (SL-09). |
| Sent fine | A fine with a `Send Fine` event. |
| Payment recorded | At least one `Payment` event. The amount collected is the sum of `paymentAmount`. |

## Outcome classes

| Code | Outcome | Rule |
|---|---|---|
| A | Paid before the fine was sent | No `Send Fine` event and at least one payment |
| C | Sent, paid, not sent to collection | `Send Fine`, at least one payment, no `Send for Credit Collection` |
| D | Sent to collection after a payment | `Send for Credit Collection` and at least one payment |
| E | Sent to collection, no payment recorded | `Send for Credit Collection` and no payment |
| F | Sent, no payment, not sent to collection | `Send Fine`, no payment, no `Send for Credit Collection` |

Class B (never sent, no payment) is defined for completeness and does not occur in this log.

## KPI catalogue

| KPI | Definition | Formula | Grain | Source query | Proposed target |
|---|---|---|---|---|---|
| Early payment rate | Share of fines paid before they were sent | Fines in class A / fines | Creation year, cohort | PV-04, PV-05, PV-09 | Monitor; no target proposed |
| Dispatch time | Days from `Create Fine` to `Send Fine` | send_date - create_date | Sent fine | SL-01, SL-02 | Median proposed at or below 60 days |
| Dispatch SLA compliance | Share of sent fines dispatched within 90 days of creation | Sent fines with dispatch time <= 90 / sent fines | Creation year, cohort | SL-02, SL-03 | Proposed: at least 95% within 90 days |
| Dispatch backlog over 60 days | Sent fines dispatched more than 60 days after creation; proxy for the volume a day-60 alert would flag | Count | Creation year | SL-02, AU-01 | Proposed alert at day 60 and day 75 |
| Notification lag | Days from `Send Fine` to `Insert Fine Notification` | notification_date - send_date | Notified fine | SL-01 | Monitor |
| Penalty timing | Days from `Insert Fine Notification` to `Add penalty` | penalty_date - notification_date | Notified fine | SL-06 | Control check: expected exactly 60 days |
| Payment before penalty | Share of notified fines with a payment after notification and before the penalty | Count / notified fines | Mature cohort | AU-03 | Proposed: increase through reminders, target set after a pilot |
| Collection handover time | Days from `Add penalty` to `Send for Credit Collection` | collection_date - penalty_date | Collected fine | SL-01, SL-08 | Proposed review: flag unpaid penalised fines at 180 days after penalty |
| Collection rate | Share of fines sent to credit collection (classes D and E) | Fines in D or E / fines | Mature cohort | PV-05 | Monitor |
| Unresolved rate | Share of sent fines with no payment and no collection (class F) | Fines in F / fines | Mature cohort | PV-05, PV-07 | Proposed: reduce the "no notification recorded" group |
| Appeal result recording rate | Share of appeals sent to the prefecture that have a recorded result | Appeals sent with `Receive Result Appeal from Prefecture` / appeals sent | Full log | DQ-08, AU-04 | Proposed: at least 95% of sent appeals have a result recorded or a closure reason |
| Postal expense on unpaid fines | Sum of `expense` on `Send Fine` for fines with no payment | Sum | Mature cohort | PV-06 | Monitor |
| Cash collected | Sum of `paymentAmount` | Sum | Cohort | PV-06 | Monitor |

## Notes on interpretation

- Outcome rates for 2012 and 2013 are right-censored: many of those fines had not yet reached collection when the log ended.
- Differences between dispatch-delay bands are associations. Period, offence mix and delivery conditions are not controlled beyond the period split in SL-05.
- `Send for Credit Collection` records a handover. The log does not record what the collection agency recovered afterwards, so class E is "no payment recorded in this log", not "never paid".
