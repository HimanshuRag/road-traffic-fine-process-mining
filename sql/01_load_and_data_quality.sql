-- =====================================================================
-- 01_load_and_data_quality.sql
-- Engine: SQLite 3.35+ (developed with SQLite 3.46)
-- Loads the flat event log produced by scripts/prepare_events.py and builds
-- one row per fine (case_summary). Then runs the data-quality audit.
-- =====================================================================

DROP TABLE IF EXISTS events;
CREATE TABLE events (
    case_id              TEXT    NOT NULL,
    event_seq            INTEGER NOT NULL,
    activity             TEXT    NOT NULL,
    event_date           TEXT    NOT NULL,   -- ISO date, Europe/Rome calendar day
    resource             TEXT,
    amount               REAL,
    payment_amount       REAL,
    total_payment_amount REAL,
    expense              REAL,
    article              TEXT,
    points               INTEGER,
    vehicle_class        TEXT,
    dismissal            TEXT,
    notification_type    TEXT,
    last_sent            TEXT,
    PRIMARY KEY (case_id, event_seq)
);

-- scripts/run_analysis.py imports data/events.csv into this table (.import).

CREATE INDEX IF NOT EXISTS ix_events_activity ON events (activity);

-- ---------------------------------------------------------------------
-- Case-level summary: one row per fine
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS case_summary;
CREATE TABLE case_summary AS
SELECT
    case_id,
    COUNT(*)                                                          AS n_events,
    MIN(CASE WHEN activity = 'Create Fine' THEN event_date END)       AS create_date,
    MIN(CASE WHEN activity = 'Send Fine' THEN event_date END)         AS send_date,
    MIN(CASE WHEN activity = 'Insert Fine Notification' THEN event_date END) AS notification_date,
    MIN(CASE WHEN activity = 'Add penalty' THEN event_date END)       AS penalty_date,
    MIN(CASE WHEN activity = 'Payment' THEN event_date END)           AS first_payment_date,
    MAX(CASE WHEN activity = 'Payment' THEN event_date END)           AS last_payment_date,
    MIN(CASE WHEN activity = 'Send for Credit Collection' THEN event_date END) AS collection_date,
    MAX(event_date)                                                   AS last_event_date,
    MAX(CASE WHEN activity = 'Create Fine' THEN amount END)           AS fine_amount,
    MAX(CASE WHEN activity = 'Add penalty' THEN amount END)           AS amount_after_penalty,
    MAX(CASE WHEN activity = 'Send Fine' THEN expense END)            AS postal_expense,
    SUM(CASE WHEN activity = 'Payment' THEN payment_amount END)       AS paid_amount,
    SUM(CASE WHEN activity = 'Payment' THEN 1 ELSE 0 END)             AS n_payments,
    MAX(CASE WHEN activity = 'Send for Credit Collection' THEN 1 ELSE 0 END) AS sent_to_collection,
    MAX(CASE WHEN activity LIKE '%Appeal%' THEN 1 ELSE 0 END)         AS has_appeal,
    MAX(CASE WHEN activity = 'Create Fine' THEN dismissal END)        AS dismissal_code,
    MAX(CASE WHEN activity = 'Create Fine' THEN vehicle_class END)    AS vehicle_class
FROM events
GROUP BY case_id;

CREATE UNIQUE INDEX ix_case_summary ON case_summary (case_id);

-- Outcome class and analysis flags
ALTER TABLE case_summary ADD COLUMN outcome_code TEXT;
ALTER TABLE case_summary ADD COLUMN mature_cohort INTEGER;
ALTER TABLE case_summary ADD COLUMN last_activity TEXT;

UPDATE case_summary SET outcome_code = CASE
    WHEN send_date IS NULL AND n_payments > 0 THEN 'A'   -- paid before the fine was sent
    WHEN send_date IS NULL                   THEN 'B'   -- never sent and no payment (does not occur)
    WHEN n_payments > 0 AND sent_to_collection = 0 THEN 'C'  -- sent, paid, not sent to collection
    WHEN sent_to_collection = 1 AND n_payments > 0 THEN 'D'  -- sent to collection, a payment recorded
    WHEN sent_to_collection = 1              THEN 'E'   -- sent to collection, no payment recorded
    ELSE 'F'                                            -- sent, no payment, not sent to collection
END;

-- Mature cohort: fines created on or before 2010-06-18, i.e. with at least
-- 3 years of follow-up before the log ends on 2013-06-18.
UPDATE case_summary SET mature_cohort = CASE WHEN create_date <= '2010-06-18' THEN 1 ELSE 0 END;

UPDATE case_summary SET last_activity = (
    SELECT e.activity FROM events e
    WHERE e.case_id = case_summary.case_id
    ORDER BY e.event_date DESC, e.event_seq DESC LIMIT 1
);

-- ---------------------------------------------------------------------
-- DQ-01 Log profile
-- ---------------------------------------------------------------------
SELECT 'DQ-01' AS check_id, 'Log profile' AS check_name,
       (SELECT COUNT(*) FROM events)                                   AS events,
       (SELECT COUNT(*) FROM case_summary)                             AS cases,
       (SELECT MIN(event_date) FROM events)                            AS first_event_date,
       (SELECT MAX(event_date) FROM events)                            AS last_event_date,
       (SELECT COUNT(DISTINCT activity) FROM events)                   AS distinct_activities,
       ROUND((SELECT COUNT(*) FROM events) * 1.0 / (SELECT COUNT(*) FROM case_summary), 3) AS events_per_case;

-- ---------------------------------------------------------------------
-- DQ-02 Activity counts (compare with the XES header metadata)
-- ---------------------------------------------------------------------
SELECT 'DQ-02' AS check_id, activity, COUNT(*) AS events, COUNT(DISTINCT case_id) AS cases
FROM events GROUP BY activity ORDER BY events DESC;

-- ---------------------------------------------------------------------
-- DQ-03 Structural checks: every case starts with Create Fine, one Create Fine per case
-- ---------------------------------------------------------------------
SELECT 'DQ-03' AS check_id,
       (SELECT COUNT(*) FROM events WHERE event_seq = 1 AND activity <> 'Create Fine') AS cases_not_starting_with_create,
       (SELECT COUNT(*) FROM (SELECT case_id FROM events WHERE activity = 'Create Fine'
                              GROUP BY case_id HAVING COUNT(*) > 1))                 AS cases_with_multiple_create,
       (SELECT COUNT(*) FROM case_summary WHERE create_date IS NULL)                 AS cases_without_create;

-- ---------------------------------------------------------------------
-- DQ-04 Event order: events recorded before the previous event in the trace
-- ---------------------------------------------------------------------
SELECT 'DQ-04' AS check_id, COUNT(*) AS events_before_previous_event
FROM (
    SELECT event_date, LAG(event_date) OVER (PARTITION BY case_id ORDER BY event_seq) AS prev_date
    FROM events
) WHERE event_date < prev_date;

-- ---------------------------------------------------------------------
-- DQ-05 Same-day events (ordering within a day relies on the trace order)
-- ---------------------------------------------------------------------
SELECT 'DQ-05' AS check_id, COUNT(*) AS case_days_with_multiple_events
FROM (SELECT case_id, event_date FROM events GROUP BY case_id, event_date HAVING COUNT(*) > 1);

-- ---------------------------------------------------------------------
-- DQ-06 Payment amounts: sum of paymentAmount vs the cumulative totalPaymentAmount
-- ---------------------------------------------------------------------
SELECT 'DQ-06' AS check_id,
       COUNT(*) AS cases_with_payment,
       SUM(CASE WHEN ABS(paid_sum - last_total) > 0.01 THEN 1 ELSE 0 END) AS cases_sum_differs_from_total,
       SUM(CASE WHEN n_pay = 1 AND ABS(paid_sum - last_total) > 0.01 THEN 1 ELSE 0 END) AS single_payment_mismatches
FROM (
    SELECT case_id, SUM(payment_amount) AS paid_sum, COUNT(*) AS n_pay,
           (SELECT e2.total_payment_amount FROM events e2
             WHERE e2.case_id = e.case_id AND e2.activity = 'Payment'
             ORDER BY e2.event_seq DESC LIMIT 1) AS last_total
    FROM events e WHERE activity = 'Payment' GROUP BY case_id
);

-- ---------------------------------------------------------------------
-- DQ-07 Zero fine amounts and dismissal codes on Create Fine
-- ---------------------------------------------------------------------
SELECT 'DQ-07' AS check_id,
       SUM(CASE WHEN fine_amount = 0 THEN 1 ELSE 0 END)        AS zero_amount_fines,
       SUM(CASE WHEN fine_amount IS NULL THEN 1 ELSE 0 END)    AS missing_amount_fines,
       SUM(CASE WHEN dismissal_code <> 'NIL' THEN 1 ELSE 0 END) AS fines_with_dismissal_code,
       COUNT(DISTINCT dismissal_code)                          AS distinct_dismissal_codes
FROM case_summary;

-- ---------------------------------------------------------------------
-- DQ-08 Appeal trail completeness (prefecture appeals)
-- ---------------------------------------------------------------------
WITH a AS (
    SELECT case_id,
           MAX(activity = 'Insert Date Appeal to Prefecture')      AS inserted,
           MAX(activity = 'Send Appeal to Prefecture')             AS sent,
           MAX(activity = 'Receive Result Appeal from Prefecture') AS result_received,
           MAX(activity = 'Notify Result Appeal to Offender')      AS result_notified
    FROM events GROUP BY case_id
)
SELECT 'DQ-08' AS check_id,
       SUM(inserted)                                   AS appeal_date_inserted,
       SUM(sent)                                       AS appeal_sent_to_prefecture,
       SUM(result_received)                            AS result_received,
       SUM(result_notified)                            AS result_notified,
       SUM(CASE WHEN sent = 1 AND result_received = 0 THEN 1 ELSE 0 END) AS sent_without_result,
       SUM(CASE WHEN sent = 0 AND result_received = 1 THEN 1 ELSE 0 END) AS result_without_send
FROM a;

-- ---------------------------------------------------------------------
-- DQ-09 Right-censoring: outcome mix by creation year
-- ---------------------------------------------------------------------
SELECT 'DQ-09' AS check_id, SUBSTR(create_date, 1, 4) AS creation_year, COUNT(*) AS fines,
       SUM(outcome_code = 'A') AS paid_before_send,
       SUM(sent_to_collection) AS sent_to_collection,
       SUM(outcome_code = 'F') AS sent_unpaid_not_collected,
       ROUND(100.0 * SUM(outcome_code = 'A') / COUNT(*), 1) AS pct_paid_before_send
FROM case_summary GROUP BY 2 ORDER BY 2;

-- ---------------------------------------------------------------------
-- DQ-10 Repeated payments (instalments) per case
-- ---------------------------------------------------------------------
SELECT 'DQ-10' AS check_id, n_payments, COUNT(*) AS cases
FROM case_summary WHERE n_payments > 0 GROUP BY n_payments ORDER BY n_payments;
