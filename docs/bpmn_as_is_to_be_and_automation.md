# BPMN As-Is and To-Be Process, with Automation Opportunities

Project: Road Traffic Fine Process Mining and SLA Design
Author: Himanshu Raghav

Files:
- [process/as_is_process.bpmn](../process/as_is_process.bpmn) and [process/to_be_process.bpmn](../process/to_be_process.bpmn): BPMN 2.0 XML, with diagram layout, readable in Camunda Modeler or bpmn.io.
- Mermaid versions below render directly on GitHub.

The As-Is model is reconstructed from the activities and directly-follows pairs in the event log (PV-02, PV-03). The log has no lane or role information except the resource on `Create Fine`, so lanes are a reasonable reading of the activity names, not a recorded organisation chart.

## 1. As-Is process (from the event log)

```mermaid
flowchart LR
    S([Fine created]) --> P0{Paid before sending?}
    P0 -- "Yes: 29.79% of mature cohort" --> EA([Closed: paid])
    P0 -- No --> SF[Send Fine by post]
    SF --> N{Notification recorded?}
    N -- "No: most of outcome F" --> UF([Sent, no payment, not collected])
    N -- Yes --> W{Paid or appealed within 60 days?}
    W -- Paid --> EA
    W -- "Appeal to prefecture or judge" --> AP[Appeal handling]
    AP --> AR{Result recorded?}
    AR -- "No: 76.9% of sent appeals" --> UF
    AR -- Yes --> EA
    W -- "No: penalty added on day 60" --> PEN[Add penalty]
    PEN --> LP{Paid later?}
    LP -- Yes --> EA
    LP -- "No: median 488 days after penalty" --> CC[Send for Credit Collection]
    CC --> EC([Handed to collection agency])
```

Observed As-Is characteristics:

| Observation | Evidence |
|---|---|
| Two main paths: early payment without sending, and the postal path | Top variants: collection path 37.56%, Create Fine > Payment 30.84% (PV-02) |
| Dispatch is the slowest step controlled by the office | Median 88 days from creation to sending; P90 136 days (SL-01) |
| Dispatch performance changed sharply over time | Share sent after 90 days: 8.3% (2000), 92.4% to 96.6% (2004-2006), 10.1% (2011) (SL-02) |
| Penalty timing is fully systematic | All 79,860 penalties are added exactly 60 days after notification (SL-06) |
| Collection handover is late | Median 488 days after penalty, P90 787 days (SL-01) |
| Appeal results are often not recorded | 3,185 of 4,141 appeals sent to the prefecture have no recorded result (AU-04) |

## 2. To-Be process (proposal)

```mermaid
flowchart LR
    S([Fine created]) --> P0{Paid before sending?}
    P0 -- Yes --> EA([Closed: paid])
    P0 -- No --> M1[/Dispatch aging monitor: alerts at day 60 and day 75/]
    M1 --> SF[Send Fine within proposed 90-day threshold]
    SF --> N{Delivery confirmed?}
    N -- "No: delivery exception queue" --> DQ[Check address and re-send or record reason]
    N -- Yes --> R[/Payment reminder before day 60/]
    R --> W{Paid or appealed within 60 days?}
    W -- Paid --> EA
    W -- Appeal --> AP[Appeal handling with mandatory result status]
    AP --> EA
    W -- No --> PEN[Add penalty on day 60]
    PEN --> H[/Handover review at 180 days after penalty/]
    H --> LP{Paid?}
    LP -- Yes --> EA
    LP -- No --> CC[Send for Credit Collection]
    CC --> EC([Handed to collection agency])
```

To-Be changes:

1. **Dispatch aging monitor.** A daily worklist of unsent fines, sorted by age, with alerts at day 60 and day 75 so that dispatch can happen within the proposed 90-day threshold.
2. **Delivery exception queue.** Fines sent but with no notification recorded are listed for address checks, instead of stopping without a recorded reason.
3. **Payment reminder.** A reminder to the offender before the penalty date, for notified fines still unpaid.
4. **Appeal result status.** Every appeal sent to the prefecture must have a result or closure reason recorded; overdue appeals are flagged.
5. **Collection handover review.** Unpaid penalised fines are reviewed at 180 days after the penalty, rather than waiting a median of 488 days.

## 3. Power Automate design sketch

| Flow | Trigger | Actions | Output |
|---|---|---|---|
| Dispatch aging monitor | Scheduled, daily 07:00 | Read unsent fines from the fines list or SQL view; compute age; filter age >= 60 and not sent; post a digest to the dispatch team channel; flag age >= 75 as urgent | Daily worklist and urgent count |
| Delivery exception queue | Scheduled, weekly | Find fines sent more than 45 days ago with no notification recorded, no payment and no appeal; create review tasks | Exception list |
| Payment reminder | Scheduled, daily | Find notified fines at day 40 after notification with no payment and no appeal; send reminder through the approved channel; log the reminder | Reminder log |
| Appeal follow-up | Scheduled, weekly | Find appeals sent to the prefecture more than 90 days ago with no result recorded; assign to appeals clerk | Overdue appeal list |
| KPI refresh | Scheduled, daily | Refresh the Power BI dataset or export KPI tables | KPI dashboard |

These are design sketches. No flow was built or run in Power Automate for this project.

## 4. Opportunity sizing

Observed volumes (AU-01, AU-02, AU-04):

- 2007-2011 average: 10,964 fines created, 7,321 sent, 5,159 sent more than 60 days after creation, 3,207 sent more than 90 days after creation, 5,588 notified.
- 94.2% of notified fines in the mature cohort were unpaid when the penalty was added (AU-03).
- 3,185 appeals sent to the prefecture have no recorded result, about 237 per year over the log period.

Illustrative scenarios are in `outputs/tables/automation_sizing_scenarios.csv`. Handling-time savings, reminder reach, reminder uplift and hourly cost are planning assumptions, not measurements. See the README for the base-case figures.
