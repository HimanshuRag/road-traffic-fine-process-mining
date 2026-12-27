-- =====================================================================
-- 04_automation_opportunity.sql
-- Engine: SQLite 3.35+
-- Sizes three candidate automation / monitoring interventions from the
-- event log. Volumes are observed counts. Any hours or euro figures that
-- depend on assumed handling times or uplift are computed in
-- scripts/run_analysis.py and labelled as illustrative assumptions.
-- Requires 01_load_and_data_quality.sql.
-- =====================================================================

-- ---------------------------------------------------------------------
-- AU-01 Annual volumes, 2007-2011 (five complete creation years before censoring)
-- ---------------------------------------------------------------------
SELECT 'AU-01' AS query_id, SUBSTR(create_date, 1, 4) AS creation_year,
       COUNT(*) AS fines_created,
       SUM(send_date IS NOT NULL) AS fines_sent,
       SUM(CASE WHEN send_date IS NOT NULL AND JULIANDAY(send_date) - JULIANDAY(create_date) > 60 THEN 1 ELSE 0 END) AS sent_after_60_days,
       SUM(CASE WHEN send_date IS NOT NULL AND JULIANDAY(send_date) - JULIANDAY(create_date) > 90 THEN 1 ELSE 0 END) AS sent_after_90_days,
       SUM(notification_date IS NOT NULL) AS fines_notified,
       SUM(outcome_code = 'F' AND has_appeal = 0 AND dismissal_code = 'NIL' AND notification_date IS NULL) AS unresolved_no_notification
FROM case_summary
WHERE SUBSTR(create_date, 1, 4) BETWEEN '2007' AND '2011'
GROUP BY 2 ORDER BY 2;

-- ---------------------------------------------------------------------
-- AU-02 Average annual volumes, 2007-2011
-- ---------------------------------------------------------------------
WITH y AS (
    SELECT SUBSTR(create_date, 1, 4) AS yr,
           COUNT(*) AS fines_created,
           SUM(send_date IS NOT NULL) AS fines_sent,
           SUM(CASE WHEN send_date IS NOT NULL AND JULIANDAY(send_date) - JULIANDAY(create_date) > 60 THEN 1 ELSE 0 END) AS sent_after_60_days,
           SUM(CASE WHEN send_date IS NOT NULL AND JULIANDAY(send_date) - JULIANDAY(create_date) > 90 THEN 1 ELSE 0 END) AS sent_after_90_days,
           SUM(notification_date IS NOT NULL) AS fines_notified
    FROM case_summary
    WHERE SUBSTR(create_date, 1, 4) BETWEEN '2007' AND '2011'
    GROUP BY 1
)
SELECT 'AU-02' AS query_id, COUNT(*) AS years,
       ROUND(AVG(fines_created), 0) AS avg_fines_created,
       ROUND(AVG(fines_sent), 0) AS avg_fines_sent,
       ROUND(AVG(sent_after_60_days), 0) AS avg_sent_after_60_days,
       ROUND(AVG(sent_after_90_days), 0) AS avg_sent_after_90_days,
       ROUND(AVG(fines_notified), 0) AS avg_fines_notified
FROM y;

-- ---------------------------------------------------------------------
-- AU-03 Payment reminder window: notified fines in the mature cohort and
--       whether a payment arrived before the penalty was added (day 60)
-- ---------------------------------------------------------------------
SELECT 'AU-03' AS query_id, COUNT(*) AS notified_fines,
       SUM(CASE WHEN first_payment_date >= notification_date AND first_payment_date < penalty_date THEN 1 ELSE 0 END) AS paid_between_notification_and_penalty,
       SUM(CASE WHEN first_payment_date IS NULL OR first_payment_date >= penalty_date THEN 1 ELSE 0 END) AS unpaid_when_penalty_added,
       ROUND(100.0 * SUM(CASE WHEN first_payment_date IS NULL OR first_payment_date >= penalty_date THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_unpaid_when_penalty_added
FROM case_summary
WHERE mature_cohort = 1 AND notification_date IS NOT NULL;

-- ---------------------------------------------------------------------
-- AU-04 Appeal follow-up: prefecture appeals without a recorded result (full log)
-- ---------------------------------------------------------------------
WITH a AS (
    SELECT case_id,
           MAX(activity = 'Send Appeal to Prefecture') AS sent,
           MAX(activity = 'Receive Result Appeal from Prefecture') AS result_received,
           MIN(CASE WHEN activity = 'Send Appeal to Prefecture' THEN event_date END) AS sent_date,
           MIN(CASE WHEN activity = 'Receive Result Appeal from Prefecture' THEN event_date END) AS result_date
    FROM events GROUP BY case_id
)
SELECT 'AU-04' AS query_id,
       SUM(sent) AS appeals_sent,
       SUM(CASE WHEN sent = 1 AND result_received = 1 THEN 1 ELSE 0 END) AS appeals_with_result,
       SUM(CASE WHEN sent = 1 AND result_received = 0 THEN 1 ELSE 0 END) AS appeals_without_result,
       ROUND(100.0 * SUM(CASE WHEN sent = 1 AND result_received = 0 THEN 1 ELSE 0 END) / SUM(sent), 1) AS pct_without_result
FROM a;

-- ---------------------------------------------------------------------
-- AU-05 Unresolved sent fines without notification, appeal or dismissal code,
--       by creation year (candidate work queue for delivery checks)
-- ---------------------------------------------------------------------
SELECT 'AU-05' AS query_id, SUBSTR(create_date, 1, 4) AS creation_year,
       COUNT(*) AS unresolved_no_notification,
       ROUND(SUM(fine_amount), 2) AS fine_amount_eur,
       ROUND(SUM(COALESCE(postal_expense, 0)), 2) AS postal_expense_eur
FROM case_summary
WHERE outcome_code = 'F' AND has_appeal = 0 AND dismissal_code = 'NIL' AND notification_date IS NULL
GROUP BY 2 ORDER BY 2;
