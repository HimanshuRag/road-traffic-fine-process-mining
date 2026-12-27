-- =====================================================================
-- 03_sla_and_bottlenecks.sql
-- Engine: SQLite 3.35+
-- Cycle times between milestones and proposed SLA thresholds.
-- Thresholds are PROPOSED design targets for KPI monitoring (see
-- docs/kpi_definitions.md). They are not taken from the source system.
-- Requires 01_load_and_data_quality.sql.
-- =====================================================================

DROP VIEW IF EXISTS case_durations;
CREATE VIEW case_durations AS
SELECT case_id, mature_cohort, outcome_code, fine_amount, n_payments, sent_to_collection,
       CAST(JULIANDAY(send_date) - JULIANDAY(create_date) AS INTEGER)             AS create_to_send_days,
       CAST(JULIANDAY(notification_date) - JULIANDAY(send_date) AS INTEGER)      AS send_to_notification_days,
       CAST(JULIANDAY(penalty_date) - JULIANDAY(notification_date) AS INTEGER)   AS notification_to_penalty_days,
       CAST(JULIANDAY(collection_date) - JULIANDAY(penalty_date) AS INTEGER)     AS penalty_to_collection_days,
       CAST(JULIANDAY(collection_date) - JULIANDAY(create_date) AS INTEGER)      AS create_to_collection_days,
       CAST(JULIANDAY(first_payment_date) - JULIANDAY(create_date) AS INTEGER)   AS create_to_payment_days,
       CAST(JULIANDAY(first_payment_date) - JULIANDAY(send_date) AS INTEGER)     AS send_to_payment_days,
       send_date
FROM case_summary;

-- ---------------------------------------------------------------------
-- SL-01 Milestone durations, full log (percentiles by nearest rank)
-- ---------------------------------------------------------------------
WITH m AS (
    SELECT 'Create Fine -> Send Fine' AS milestone, create_to_send_days AS d FROM case_durations WHERE create_to_send_days IS NOT NULL
    UNION ALL SELECT 'Send Fine -> Insert Fine Notification', send_to_notification_days FROM case_durations WHERE send_to_notification_days IS NOT NULL
    UNION ALL SELECT 'Insert Fine Notification -> Add penalty', notification_to_penalty_days FROM case_durations WHERE notification_to_penalty_days IS NOT NULL
    UNION ALL SELECT 'Add penalty -> Send for Credit Collection', penalty_to_collection_days FROM case_durations WHERE penalty_to_collection_days IS NOT NULL
    UNION ALL SELECT 'Create Fine -> Send for Credit Collection', create_to_collection_days FROM case_durations WHERE create_to_collection_days IS NOT NULL
    UNION ALL SELECT 'Create Fine -> first Payment', create_to_payment_days FROM case_durations WHERE create_to_payment_days IS NOT NULL
), r AS (
    SELECT milestone, d,
           ROW_NUMBER() OVER (PARTITION BY milestone ORDER BY d) AS rn,
           COUNT(*) OVER (PARTITION BY milestone) AS n
    FROM m
)
SELECT 'SL-01' AS query_id, milestone, MAX(n) AS cases,
       ROUND(AVG(d), 1) AS avg_days,
       MAX(CASE WHEN rn = CAST((n * 25 + 99) / 100 AS INTEGER) THEN d END) AS p25_days,
       MAX(CASE WHEN rn = CAST((n * 50 + 99) / 100 AS INTEGER) THEN d END) AS median_days,
       MAX(CASE WHEN rn = CAST((n * 75 + 99) / 100 AS INTEGER) THEN d END) AS p75_days,
       MAX(CASE WHEN rn = CAST((n * 90 + 99) / 100 AS INTEGER) THEN d END) AS p90_days
FROM r GROUP BY milestone
ORDER BY CASE milestone
    WHEN 'Create Fine -> Send Fine' THEN 1
    WHEN 'Send Fine -> Insert Fine Notification' THEN 2
    WHEN 'Insert Fine Notification -> Add penalty' THEN 3
    WHEN 'Add penalty -> Send for Credit Collection' THEN 4
    WHEN 'Create Fine -> Send for Credit Collection' THEN 5
    ELSE 6 END;

-- ---------------------------------------------------------------------
-- SL-02 Dispatch SLA: share of sent fines dispatched more than 90 days after creation, by year
-- ---------------------------------------------------------------------
SELECT 'SL-02' AS query_id, SUBSTR(c.create_date, 1, 4) AS creation_year,
       COUNT(*) AS fines_created,
       COUNT(d.create_to_send_days) AS fines_sent,
       SUM(CASE WHEN d.create_to_send_days > 90 THEN 1 ELSE 0 END) AS sent_after_90_days,
       ROUND(100.0 * SUM(CASE WHEN d.create_to_send_days > 90 THEN 1 ELSE 0 END) / COUNT(d.create_to_send_days), 1) AS pct_sent_after_90_days,
       SUM(CASE WHEN d.create_to_send_days > 60 THEN 1 ELSE 0 END) AS sent_after_60_days,
       (SELECT x.create_to_send_days FROM (
            SELECT create_to_send_days, ROW_NUMBER() OVER (ORDER BY create_to_send_days) rn, COUNT(*) OVER () n
            FROM case_durations d2 JOIN case_summary c2 USING (case_id)
            WHERE create_to_send_days IS NOT NULL AND SUBSTR(c2.create_date, 1, 4) = SUBSTR(c.create_date, 1, 4)
        ) x WHERE x.rn = CAST((x.n * 50 + 99) / 100 AS INTEGER)) AS median_create_to_send_days
FROM case_summary c JOIN case_durations d USING (case_id)
GROUP BY 2 ORDER BY 2;

-- ---------------------------------------------------------------------
-- SL-03 Dispatch SLA overall and in the mature cohort
-- ---------------------------------------------------------------------
SELECT 'SL-03' AS query_id,
       CASE WHEN mature_cohort = 1 THEN 'Mature cohort' ELSE 'Created after 2010-06-18' END AS cohort,
       COUNT(create_to_send_days) AS fines_sent,
       SUM(create_to_send_days > 90) AS sent_after_90_days,
       ROUND(100.0 * SUM(create_to_send_days > 90) / COUNT(create_to_send_days), 2) AS pct_sent_after_90_days,
       SUM(create_to_send_days > 120) AS sent_after_120_days,
       ROUND(100.0 * SUM(create_to_send_days > 120) / COUNT(create_to_send_days), 2) AS pct_sent_after_120_days
FROM case_durations GROUP BY 2
UNION ALL
SELECT 'SL-03', 'Full log', COUNT(create_to_send_days),
       SUM(create_to_send_days > 90),
       ROUND(100.0 * SUM(create_to_send_days > 90) / COUNT(create_to_send_days), 2),
       SUM(create_to_send_days > 120),
       ROUND(100.0 * SUM(create_to_send_days > 120) / COUNT(create_to_send_days), 2)
FROM case_durations;

-- ---------------------------------------------------------------------
-- SL-04 Dispatch delay band vs outcome, mature cohort, sent fines only
-- ---------------------------------------------------------------------
SELECT 'SL-04' AS query_id,
       CASE WHEN create_to_send_days <= 30 THEN '1. 0-30 days'
            WHEN create_to_send_days <= 60 THEN '2. 31-60 days'
            WHEN create_to_send_days <= 90 THEN '3. 61-90 days'
            WHEN create_to_send_days <= 120 THEN '4. 91-120 days'
            WHEN create_to_send_days <= 150 THEN '5. 121-150 days'
            ELSE '6. 151+ days' END AS dispatch_band,
       COUNT(*) AS fines_sent,
       ROUND(100.0 * SUM(outcome_code = 'C') / COUNT(*), 1) AS pct_sent_paid,
       ROUND(100.0 * SUM(outcome_code IN ('D', 'E')) / COUNT(*), 1) AS pct_sent_to_collection,
       ROUND(100.0 * SUM(outcome_code = 'F') / COUNT(*), 1) AS pct_unpaid_not_collected
FROM case_durations
WHERE mature_cohort = 1 AND create_to_send_days IS NOT NULL
GROUP BY 2 ORDER BY 2;

-- ---------------------------------------------------------------------
-- SL-05 Dispatch delay (<= 90 vs > 90) vs outcome within period, sent fines, mature cohort
--     Controls partly for the period effect seen in SL-02.
-- ---------------------------------------------------------------------
SELECT 'SL-05' AS query_id,
       CASE WHEN SUBSTR(c.create_date, 1, 4) <= '2003' THEN '2000-2003'
            WHEN SUBSTR(c.create_date, 1, 4) <= '2006' THEN '2004-2006'
            ELSE '2007-2010 (to 18 Jun)' END AS period,
       CASE WHEN d.create_to_send_days <= 90 THEN 'Sent within 90 days' ELSE 'Sent after 90 days' END AS dispatch_sla,
       COUNT(*) AS fines_sent,
       ROUND(100.0 * SUM(d.outcome_code = 'C') / COUNT(*), 1) AS pct_sent_paid,
       ROUND(100.0 * SUM(d.outcome_code IN ('D', 'E')) / COUNT(*), 1) AS pct_sent_to_collection,
       ROUND(100.0 * SUM(d.outcome_code = 'F') / COUNT(*), 1) AS pct_unpaid_not_collected
FROM case_durations d JOIN case_summary c USING (case_id)
WHERE d.mature_cohort = 1 AND d.create_to_send_days IS NOT NULL
GROUP BY 2, 3 ORDER BY 2, 3 DESC;

-- ---------------------------------------------------------------------
-- SL-06 Penalty timing rule check: days from notification to penalty
-- ---------------------------------------------------------------------
SELECT 'SL-06' AS query_id, notification_to_penalty_days, COUNT(*) AS cases
FROM case_durations WHERE notification_to_penalty_days IS NOT NULL
GROUP BY 2 ORDER BY cases DESC LIMIT 5;

-- ---------------------------------------------------------------------
-- SL-07 Early payment: how quickly fines paid before sending are paid
-- ---------------------------------------------------------------------
SELECT 'SL-07' AS query_id, COUNT(*) AS fines_paid_before_send,
       ROUND(100.0 * SUM(create_to_payment_days <= 30) / COUNT(*), 1) AS pct_paid_within_30_days,
       ROUND(100.0 * SUM(create_to_payment_days <= 60) / COUNT(*), 1) AS pct_paid_within_60_days
FROM case_durations d JOIN case_summary c USING (case_id)
WHERE c.outcome_code = 'A';

-- ---------------------------------------------------------------------
-- SL-08 Collection handover delay by creation year (mature cohort)
-- ---------------------------------------------------------------------
SELECT 'SL-08' AS query_id, SUBSTR(c.create_date, 1, 4) AS creation_year,
       COUNT(*) AS fines_sent_to_collection,
       ROUND(AVG(d.penalty_to_collection_days), 0) AS avg_penalty_to_collection_days,
       ROUND(AVG(d.create_to_collection_days), 0) AS avg_create_to_collection_days
FROM case_durations d JOIN case_summary c USING (case_id)
WHERE d.penalty_to_collection_days IS NOT NULL AND d.mature_cohort = 1
GROUP BY 2 ORDER BY 2;

-- ---------------------------------------------------------------------
-- SL-09 Follow-up completeness: share of collections and payments observed within
--       2, 3 and 4 years, for fines with at least 4 years of follow-up
-- ---------------------------------------------------------------------
SELECT 'SL-09' AS query_id, 'Send for Credit Collection' AS milestone,
       COUNT(*) AS cases,
       ROUND(100.0 * SUM(create_to_collection_days <= 730) / COUNT(*), 1) AS pct_within_2_years,
       ROUND(100.0 * SUM(create_to_collection_days <= 1095) / COUNT(*), 1) AS pct_within_3_years,
       ROUND(100.0 * SUM(create_to_collection_days <= 1460) / COUNT(*), 1) AS pct_within_4_years
FROM case_durations d JOIN case_summary c USING (case_id)
WHERE create_to_collection_days IS NOT NULL AND c.create_date <= '2009-06-18'
UNION ALL
SELECT 'SL-09', 'First Payment', COUNT(*),
       ROUND(100.0 * SUM(create_to_payment_days <= 730) / COUNT(*), 1),
       ROUND(100.0 * SUM(create_to_payment_days <= 1095) / COUNT(*), 1),
       ROUND(100.0 * SUM(create_to_payment_days <= 1460) / COUNT(*), 1)
FROM case_durations d JOIN case_summary c USING (case_id)
WHERE create_to_payment_days IS NOT NULL AND c.create_date <= '2009-06-18';
