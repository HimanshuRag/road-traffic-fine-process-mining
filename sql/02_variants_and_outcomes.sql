-- =====================================================================
-- 02_variants_and_outcomes.sql
-- Engine: SQLite 3.35+
-- Process discovery inputs: trace variants, directly-follows pairs, and
-- end-to-end outcome classes. Requires 01_load_and_data_quality.sql.
-- =====================================================================

DROP VIEW IF EXISTS trace_variant;
CREATE VIEW trace_variant AS
SELECT case_id,
       GROUP_CONCAT(activity, ' > ' ORDER BY event_seq) AS variant,
       COUNT(*) AS n_events
FROM events
GROUP BY case_id;

-- ---------------------------------------------------------------------
-- PV-01 Variant overview (full log)
-- ---------------------------------------------------------------------
WITH v AS (
    SELECT variant, COUNT(*) AS cases FROM trace_variant GROUP BY variant
), r AS (
    SELECT variant, cases, ROW_NUMBER() OVER (ORDER BY cases DESC, variant) AS variant_rank,
           SUM(cases) OVER () AS total_cases
    FROM v
)
SELECT 'PV-01' AS query_id,
       (SELECT COUNT(*) FROM v) AS distinct_variants,
       SUM(CASE WHEN variant_rank <= 3 THEN cases ELSE 0 END) AS cases_in_top_3,
       ROUND(100.0 * SUM(CASE WHEN variant_rank <= 3 THEN cases ELSE 0 END) / MAX(total_cases), 2) AS pct_in_top_3,
       SUM(CASE WHEN variant_rank <= 10 THEN cases ELSE 0 END) AS cases_in_top_10,
       ROUND(100.0 * SUM(CASE WHEN variant_rank <= 10 THEN cases ELSE 0 END) / MAX(total_cases), 2) AS pct_in_top_10,
       SUM(CASE WHEN cases = 1 THEN 1 ELSE 0 END) AS variants_seen_once
FROM r;

-- ---------------------------------------------------------------------
-- PV-02 Top 10 variants
-- ---------------------------------------------------------------------
SELECT 'PV-02' AS query_id,
       ROW_NUMBER() OVER (ORDER BY COUNT(*) DESC, variant) AS variant_rank,
       variant, COUNT(*) AS cases,
       ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM case_summary), 2) AS pct_of_cases
FROM trace_variant
GROUP BY variant
ORDER BY cases DESC, variant
LIMIT 10;

-- ---------------------------------------------------------------------
-- PV-03 Directly-follows pairs with waiting time (days), full log
-- ---------------------------------------------------------------------
WITH df AS (
    SELECT activity AS from_activity,
           LEAD(activity) OVER (PARTITION BY case_id ORDER BY event_seq) AS to_activity,
           JULIANDAY(LEAD(event_date) OVER (PARTITION BY case_id ORDER BY event_seq)) - JULIANDAY(event_date) AS wait_days
    FROM events
)
SELECT 'PV-03' AS query_id, from_activity, to_activity, COUNT(*) AS transitions,
       ROUND(AVG(wait_days), 1) AS avg_wait_days
FROM df WHERE to_activity IS NOT NULL
GROUP BY from_activity, to_activity
HAVING COUNT(*) >= 100
ORDER BY transitions DESC;

-- ---------------------------------------------------------------------
-- PV-04 Outcome classes, full log
-- ---------------------------------------------------------------------
SELECT 'PV-04' AS query_id, outcome_code,
       CASE outcome_code
            WHEN 'A' THEN 'Paid before the fine was sent'
            WHEN 'B' THEN 'Never sent, no payment'
            WHEN 'C' THEN 'Sent, paid, not sent to collection'
            WHEN 'D' THEN 'Sent to collection after a payment'
            WHEN 'E' THEN 'Sent to collection, no payment recorded'
            WHEN 'F' THEN 'Sent, no payment, not sent to collection' END AS outcome,
       COUNT(*) AS fines,
       ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM case_summary), 2) AS pct_of_fines,
       ROUND(SUM(fine_amount), 2) AS fine_amount_eur,
       ROUND(COALESCE(SUM(paid_amount), 0), 2) AS paid_amount_eur
FROM case_summary GROUP BY outcome_code ORDER BY outcome_code;

-- ---------------------------------------------------------------------
-- PV-05 Outcome classes, mature cohort (created on or before 2010-06-18)
-- ---------------------------------------------------------------------
SELECT 'PV-05' AS query_id, outcome_code,
       CASE outcome_code
            WHEN 'A' THEN 'Paid before the fine was sent'
            WHEN 'B' THEN 'Never sent, no payment'
            WHEN 'C' THEN 'Sent, paid, not sent to collection'
            WHEN 'D' THEN 'Sent to collection after a payment'
            WHEN 'E' THEN 'Sent to collection, no payment recorded'
            WHEN 'F' THEN 'Sent, no payment, not sent to collection' END AS outcome,
       COUNT(*) AS fines,
       ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM case_summary WHERE mature_cohort = 1), 2) AS pct_of_fines,
       ROUND(SUM(fine_amount), 2) AS fine_amount_eur,
       ROUND(COALESCE(SUM(paid_amount), 0), 2) AS paid_amount_eur,
       ROUND(COALESCE(SUM(postal_expense), 0), 2) AS postal_expense_eur
FROM case_summary WHERE mature_cohort = 1
GROUP BY outcome_code ORDER BY outcome_code;

-- ---------------------------------------------------------------------
-- PV-06 Money view, mature cohort
-- ---------------------------------------------------------------------
SELECT 'PV-06' AS query_id,
       COUNT(*) AS fines,
       ROUND(SUM(fine_amount), 2) AS fine_amount_eur,
       ROUND(SUM(COALESCE(paid_amount, 0)), 2) AS paid_amount_eur,
       ROUND(SUM(COALESCE(postal_expense, 0)), 2) AS postal_expense_eur,
       ROUND(SUM(CASE WHEN n_payments = 0 THEN COALESCE(postal_expense, 0) ELSE 0 END), 2) AS postal_expense_on_unpaid_eur,
       ROUND(SUM(CASE WHEN outcome_code = 'E' THEN fine_amount ELSE 0 END), 2) AS fine_amount_collected_no_payment_eur,
       ROUND(SUM(CASE WHEN outcome_code = 'F' THEN fine_amount ELSE 0 END), 2) AS fine_amount_unpaid_not_collected_eur
FROM case_summary WHERE mature_cohort = 1;

-- ---------------------------------------------------------------------
-- PV-07 Breakdown of outcome F (mature cohort): appeal, dismissal code, notification recorded
-- ---------------------------------------------------------------------
SELECT 'PV-07' AS query_id,
       CASE WHEN has_appeal = 1 THEN 'Appeal recorded'
            WHEN dismissal_code <> 'NIL' THEN 'Dismissal code on Create Fine'
            WHEN notification_date IS NULL THEN 'No notification recorded'
            ELSE 'Notified and penalty added, no payment' END AS f_group,
       COUNT(*) AS fines,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct_of_f,
       ROUND(SUM(fine_amount), 2) AS fine_amount_eur
FROM case_summary
WHERE mature_cohort = 1 AND outcome_code = 'F'
GROUP BY 2 ORDER BY fines DESC;

-- ---------------------------------------------------------------------
-- PV-08 Where payment happens for outcome C (sent and paid), mature cohort
-- ---------------------------------------------------------------------
SELECT 'PV-08' AS query_id,
       CASE WHEN first_payment_date < send_date THEN 'Before sending'
            WHEN notification_date IS NULL OR first_payment_date < notification_date THEN 'After sending, before notification'
            WHEN first_payment_date < penalty_date THEN 'After notification, before penalty'
            ELSE 'After penalty' END AS payment_stage,
       COUNT(*) AS fines,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct_of_c
FROM case_summary
WHERE mature_cohort = 1 AND outcome_code = 'C'
GROUP BY 2 ORDER BY fines DESC;

-- ---------------------------------------------------------------------
-- PV-09 Outcome mix by creation year (all years)
-- ---------------------------------------------------------------------
SELECT 'PV-09' AS query_id, SUBSTR(create_date, 1, 4) AS creation_year, COUNT(*) AS fines,
       ROUND(100.0 * SUM(outcome_code = 'A') / COUNT(*), 1) AS pct_a_paid_before_send,
       ROUND(100.0 * SUM(outcome_code = 'C') / COUNT(*), 1) AS pct_c_sent_paid,
       ROUND(100.0 * SUM(outcome_code IN ('D', 'E')) / COUNT(*), 1) AS pct_sent_to_collection,
       ROUND(100.0 * SUM(outcome_code = 'F') / COUNT(*), 1) AS pct_f_unpaid_not_collected
FROM case_summary GROUP BY 2 ORDER BY 2;

-- ---------------------------------------------------------------------
-- PV-10 Appeal cases by outcome (mature cohort)
-- ---------------------------------------------------------------------
SELECT 'PV-10' AS query_id,
       CASE WHEN outcome_code IN ('A', 'C') THEN 'Paid, not sent to collection'
            WHEN outcome_code IN ('D', 'E') THEN 'Sent to collection'
            ELSE 'No payment, not sent to collection' END AS appeal_outcome,
       COUNT(*) AS fines
FROM case_summary WHERE mature_cohort = 1 AND has_appeal = 1
GROUP BY 2 ORDER BY fines DESC;
