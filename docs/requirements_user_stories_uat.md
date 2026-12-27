# Requirements: User Stories and Acceptance Criteria

Project: Road Traffic Fine Process Mining and SLA Design
Author: Himanshu Raghav

Scope: monitoring and worklist support for fine dispatch, delivery exceptions, payment reminders, appeal follow-up and collection handover review. The requirements are proposals based on the event-log findings.

## Stakeholders

| Stakeholder | Interest |
|---|---|
| Fines office manager | Dispatch timeliness, unresolved fines, workload |
| Dispatch team | Daily list of fines that need sending |
| Appeals clerk | Appeals waiting for a prefecture result |
| Finance / collections | Cash collected, collection handovers, postal expense |
| IT / reporting | Reliable event data and KPI definitions |

## User stories

| ID | User story | Priority |
|---|---|---|
| US-01 | As a fines office manager, I want a daily list of fines that have not been sent, ordered by age, so that dispatch happens within the proposed 90-day threshold. | Must |
| US-02 | As a dispatch team member, I want an alert when an unsent fine reaches 60 days, and an urgent flag at 75 days, so that I can act before day 90. | Must |
| US-03 | As a fines office manager, I want a weekly KPI showing the share of sent fines dispatched within 90 days, by creation month, so that delays like those in 2004-2006 are visible early. | Must |
| US-04 | As a dispatch team member, I want a weekly exception list of fines sent more than 45 days ago with no notification recorded, no payment and no appeal, so that delivery problems are checked. | Should |
| US-05 | As a finance analyst, I want notified fines that are still unpaid at day 40 after notification to receive a reminder, so that more fines are paid before the penalty. | Should |
| US-06 | As an appeals clerk, I want a list of appeals sent to the prefecture more than 90 days ago with no result recorded, so that results are followed up and recorded. | Should |
| US-07 | As a collections analyst, I want unpaid penalised fines listed at 180 days after the penalty, so that the handover to collection is reviewed earlier. | Could |
| US-08 | As a reporting analyst, I want data-quality checks on payment totals and appeal status recorded with each KPI refresh, so that KPI users know the limits of the data. | Must |

## Acceptance criteria (Gherkin)

**US-01 / US-02 Dispatch aging worklist**
```gherkin
Scenario: Unsent fine reaches the day-60 alert
  Given a fine was created 60 days ago
  And the fine has no "Send Fine" event and no payment
  When the daily dispatch monitor runs
  Then the fine appears on the dispatch worklist with status "Alert"
  And the worklist is sorted by age in descending order

Scenario: Unsent fine reaches the day-75 urgent flag
  Given a fine was created 75 days ago and has not been sent
  When the daily dispatch monitor runs
  Then the fine is flagged "Urgent"

Scenario: Paid fine is not listed
  Given a fine was created 80 days ago and a payment is recorded
  When the daily dispatch monitor runs
  Then the fine does not appear on the dispatch worklist
```

**US-03 Dispatch SLA KPI**
```gherkin
Scenario: Monthly dispatch SLA compliance
  Given sent fines created in a calendar month
  When the KPI refresh runs
  Then dispatch SLA compliance equals the number of those fines sent within 90 days of creation divided by the number sent
  And the value matches query SL-02 logic for the same period
```

**US-06 Appeal follow-up**
```gherkin
Scenario: Appeal without recorded result is flagged
  Given an appeal was sent to the prefecture 91 days ago
  And no "Receive Result Appeal from Prefecture" event is recorded
  When the weekly appeal follow-up runs
  Then the appeal is assigned to the appeals clerk as overdue
```

**US-08 Data-quality checks**
```gherkin
Scenario: Payment total mismatch is reported
  Given a refresh of the event log
  When the data-quality checks run
  Then the number of cases where the sum of payment amounts differs from the last cumulative total is reported
  And the KPI page shows this count next to cash collected
```

## UAT outline

| UAT ID | Story | Test | Expected result |
|---|---|---|---|
| UAT-01 | US-01 | Load a test set with unsent fines aged 10, 61 and 95 days | Only the 61-day and 95-day fines are listed, oldest first |
| UAT-02 | US-02 | Unsent fine aged 75 days | Status "Urgent" |
| UAT-03 | US-02 | Fine aged 80 days with a payment | Not listed |
| UAT-04 | US-03 | Recompute monthly compliance with SL-02 logic | Dashboard equals SQL result |
| UAT-05 | US-04 | Sent fine with no notification after 46 days, no payment, no appeal | Appears on exception list |
| UAT-06 | US-06 | Appeal sent 91 days ago without result | Flagged overdue |
| UAT-07 | US-08 | Case with payment sum different from cumulative total | Counted in the data-quality report |
