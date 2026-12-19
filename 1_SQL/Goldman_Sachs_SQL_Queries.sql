-- =====================================================================
-- GOLDMAN SACHS CONSUMER FINANCE - CAPSTONE (PART 1: SQL)
-- File 0: Setup + data cleaning   (MySQL 8 / MariaDB 10.6+)
-- Load first with csv_to_sql.py -> tables: loan, customer, state_region, loan_purposes
-- =====================================================================
USE goldman;

-- Indexes so the joins run fast on 270k rows
CREATE INDEX idx_loan_cust  ON loan(customer_id);
CREATE INDEX idx_cust_id    ON customer(customer_id);
CREATE INDEX idx_loan_state ON loan(state);
CREATE INDEX idx_sr_state   ON state_region(state);
CREATE INDEX idx_loan_id    ON loan(loan_id);
CREATE INDEX idx_lwr_id     ON loan_with_region(loan_id);

-- CLEAN 1: issue_d ('Jun-13') -> real DATE (first of month)
ALTER TABLE loan ADD COLUMN issue_dt DATE;
UPDATE loan SET issue_dt = STR_TO_DATE(CONCAT('01-', issue_d), '%d-%b-%y');

-- CLEAN 2: issue_year was stored as decimal (2013.000) -> INT
ALTER TABLE loan MODIFY issue_year INT;

-- CLEAN 3: term (' 36 months') -> number of months (36 / 60)
ALTER TABLE loan ADD COLUMN term_months INT;
UPDATE loan SET term_months = CAST(TRIM(SUBSTRING_INDEX(TRIM(term), ' ', 1)) AS UNSIGNED);

-- CLEAN 4: standardise casing of type (Individual / INDIVIDUAL, Joint App / JOINT, DIRECT_PAY)
UPDATE loan SET type = CASE
        WHEN UPPER(type) = 'INDIVIDUAL'           THEN 'Individual'
        WHEN UPPER(type) IN ('JOINT','JOINT APP') THEN 'Joint'
        WHEN UPPER(type) = 'DIRECT_PAY'           THEN 'Direct Pay'
        ELSE type END;

-- CLEAN 5: trim text keys in the customer table
UPDATE customer SET emp_title = NULLIF(TRIM(emp_title), '');

-- Analysis view: one row per loan, joined to customer + region, with the Key Metric flags
CREATE OR REPLACE VIEW v_loan AS
SELECT  l.loan_id, l.customer_id, l.loan_status, l.loan_amount, l.funded_amount,
        l.term_months, l.int_rate, l.installment, l.grade, l.issue_dt, l.issue_year,
        l.state, l.purpose, l.type,
        c.annual_inc, c.home_ownership, c.verification_status, c.emp_length,
        s.subregion, s.region,
        CASE WHEN l.loan_status IN ('Charged Off','Default') THEN 1 ELSE 0 END                         AS is_bad,
        CASE WHEN l.loan_status IN ('Fully Paid','Charged Off','Default') THEN 1 ELSE 0 END            AS is_resolved,
        CASE WHEN l.loan_status = 'Fully Paid' THEN 1 ELSE 0 END                                       AS is_paid,
        CASE WHEN l.loan_status IN ('In Grace Period','Late (16-30 days)','Late (31-120 days)')
             THEN 1 ELSE 0 END                                                                         AS is_delinquent,
        CASE WHEN l.loan_status IN ('Late (31-120 days)','Default','Charged Off') THEN 1 ELSE 0 END    AS is_npl,
        l.installment * 12 / c.annual_inc                                                              AS pti,
        CASE WHEN c.annual_inc <  45000  THEN '1. <45k'
             WHEN c.annual_inc <  60000  THEN '2. 45k-60k'
             WHEN c.annual_inc <  75000  THEN '3. 60k-75k'
             WHEN c.annual_inc < 100000  THEN '4. 75k-100k'
             ELSE '5. 100k+' END                                                                       AS income_band,
        l.installment * l.term_months - l.funded_amount                                                AS scheduled_interest
FROM loan l
JOIN customer     c ON c.customer_id = l.customer_id
JOIN state_region s ON s.state       = l.state;

-- =====================================================================
-- PART 1 QUERIES (Q1-Q10) start below
-- =====================================================================
-- (each query below has a comment saying which business question it answers)

-- ===== Q1: Customer demographics by region (customers, avg income, prime vs sub-prime share, ranked)
WITH region_stats AS (
    SELECT region,
           COUNT(DISTINCT customer_id)                                   AS unique_customers,
           ROUND(AVG(annual_inc), 0)                                     AS avg_annual_income,
           ROUND(100 * SUM(grade IN ('A','B')) / COUNT(*), 2)            AS prime_share_pct,
           ROUND(100 * SUM(grade IN ('E','F','G')) / COUNT(*), 2)        AS subprime_share_pct
    FROM v_loan
    GROUP BY region
)
SELECT RANK() OVER (ORDER BY prime_share_pct DESC) AS prime_rank, region_stats.*
FROM region_stats
ORDER BY prime_rank;

-- ===== Q2a: Portfolio health - count and % of loans in each loan_status
SELECT loan_status,
       COUNT(*)                                          AS loans,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)  AS pct_of_loans
FROM loan
GROUP BY loan_status
ORDER BY loans DESC;

-- ===== Q2b: Bad-loan rate on ALL loans vs on RESOLVED loans
-- Why they differ: 63% of loans are still Current (outcome unknown), so the all-loans base
-- dilutes the rate; only resolved loans have finished and can show the true failure rate.
SELECT SUM(is_bad)                                         AS bad_loans,
       SUM(is_resolved)                                    AS resolved_loans,
       COUNT(*)                                            AS all_loans,
       ROUND(100 * SUM(is_bad) / COUNT(*), 2)              AS bad_rate_all_loans_pct,
       ROUND(100 * SUM(is_bad) / SUM(is_resolved), 2)      AS bad_rate_resolved_pct
FROM v_loan;

-- ===== Q3: High-risk loan identification (CASE rule) + does the rule really separate risk?
-- High   = grade E-G AND (income < $45k OR loan > $20,000 OR PTI > 15%)
-- Medium = any other grade E-G loan, OR grade C-D with one of the same stress factors
-- Low    = everything else
WITH flagged AS (
    SELECT v.*,
           CASE WHEN grade IN ('E','F','G')
                     AND (income_band = '1. <45k' OR loan_amount > 20000 OR pti > 0.15) THEN 'High'
                WHEN grade IN ('E','F','G')
                     OR (grade IN ('C','D')
                         AND (income_band = '1. <45k' OR loan_amount > 20000 OR pti > 0.15)) THEN 'Medium'
                ELSE 'Low' END AS risk_flag
    FROM v_loan v
)
SELECT risk_flag,
       COUNT(*)                                          AS loans,
       ROUND(SUM(funded_amount), 0)                      AS total_funded_amount,
       ROUND(100 * SUM(is_bad) / SUM(is_resolved), 2)    AS bad_loan_rate_pct
FROM flagged
GROUP BY risk_flag
ORDER BY FIELD(risk_flag, 'High', 'Medium', 'Low');

-- ===== Q4: Loan performance by state (>= 500 loans): 5 lowest vs 5 highest bad-loan rate
WITH state_stats AS (
    SELECT state,
           COUNT(*)                                          AS loans,
           ROUND(100 * SUM(is_bad) / SUM(is_resolved), 2)    AS bad_loan_rate_pct,
           ROUND(AVG(loan_amount), 0)                        AS avg_loan_amount,
           ROUND(100 * AVG(int_rate), 2)                     AS avg_int_rate_pct
    FROM v_loan
    GROUP BY state
    HAVING COUNT(*) >= 500
),
ranked AS (
    SELECT s.*,
           ROW_NUMBER() OVER (ORDER BY bad_loan_rate_pct ASC)  AS rn_low,
           ROW_NUMBER() OVER (ORDER BY bad_loan_rate_pct DESC) AS rn_high
    FROM state_stats s
)
SELECT CASE WHEN rn_low <= 5 THEN 'Lowest 5' ELSE 'Highest 5' END AS bucket,
       state, loans, bad_loan_rate_pct, avg_loan_amount, avg_int_rate_pct
FROM ranked
WHERE rn_low <= 5 OR rn_high <= 5
ORDER BY bad_loan_rate_pct;

-- ===== Q5a: Yearly loan growth with LAG()
WITH yearly AS (
    SELECT issue_year, COUNT(*) AS total_loans, ROUND(SUM(funded_amount), 0) AS total_funded
    FROM loan
    GROUP BY issue_year
)
SELECT issue_year, total_loans, total_funded,
       ROUND(100 * (total_funded - LAG(total_funded) OVER (ORDER BY issue_year))
                  / LAG(total_funded) OVER (ORDER BY issue_year), 1) AS funded_yoy_growth_pct,
       ROUND(100 * (total_loans - LAG(total_loans) OVER (ORDER BY issue_year))
                  / LAG(total_loans) OVER (ORDER BY issue_year), 1)  AS loans_yoy_growth_pct
FROM yearly
ORDER BY issue_year;

-- ===== Q5b: Purposes with the fastest growth in funded amount, 2015 -> 2019
WITH p AS (
    SELECT purpose,
           SUM(CASE WHEN issue_year = 2015 THEN funded_amount END) AS funded_2015,
           SUM(CASE WHEN issue_year = 2019 THEN funded_amount END) AS funded_2019
    FROM loan
    GROUP BY purpose
)
SELECT purpose, ROUND(funded_2015, 0) AS funded_2015, ROUND(funded_2019, 0) AS funded_2019,
       ROUND(100 * (funded_2019 - funded_2015) / funded_2015, 1)                AS growth_pct,
       RANK() OVER (ORDER BY (funded_2019 - funded_2015) / funded_2015 DESC)    AS growth_rank
FROM p
WHERE funded_2015 > 0
ORDER BY growth_rank;

-- ===== Q6: Borrower profile and repayment by home_ownership and by verification_status
SELECT 'home_ownership' AS dimension, home_ownership AS segment,
       COUNT(*) AS loans, ROUND(AVG(loan_amount), 0) AS avg_loan_amount,
       ROUND(100 * AVG(int_rate), 2) AS avg_int_rate_pct,
       ROUND(100 * SUM(is_paid) / SUM(is_resolved), 2) AS repayment_rate_pct,
       ROUND(100 * SUM(is_bad)  / SUM(is_resolved), 2) AS bad_loan_rate_pct
FROM v_loan GROUP BY home_ownership
UNION ALL
SELECT 'verification_status', verification_status,
       COUNT(*), ROUND(AVG(loan_amount), 0), ROUND(100 * AVG(int_rate), 2),
       ROUND(100 * SUM(is_paid) / SUM(is_resolved), 2),
       ROUND(100 * SUM(is_bad)  / SUM(is_resolved), 2)
FROM v_loan GROUP BY verification_status
ORDER BY dimension, bad_loan_rate_pct DESC;

-- ===== Q7: Interest rate analysis - average rate next to bad-loan rate, by grade / purpose / region
SELECT 'grade' AS dimension, grade AS segment,
       ROUND(100 * AVG(int_rate), 2) AS avg_int_rate_pct,
       ROUND(100 * SUM(is_bad) / SUM(is_resolved), 2) AS bad_loan_rate_pct
FROM v_loan GROUP BY grade
UNION ALL
SELECT 'purpose', purpose, ROUND(100 * AVG(int_rate), 2), ROUND(100 * SUM(is_bad) / SUM(is_resolved), 2)
FROM v_loan GROUP BY purpose
UNION ALL
SELECT 'region', region, ROUND(100 * AVG(int_rate), 2), ROUND(100 * SUM(is_bad) / SUM(is_resolved), 2)
FROM v_loan GROUP BY region
ORDER BY dimension, avg_int_rate_pct;

-- ===== Q8: Loan purpose trends - rank by count and by funded amount, bad rate, share of principal lost
SELECT purpose,
       COUNT(*)                                                                  AS loans,
       RANK() OVER (ORDER BY COUNT(*) DESC)                                      AS rank_by_loans,
       ROUND(SUM(funded_amount), 0)                                              AS funded_amount,
       RANK() OVER (ORDER BY SUM(funded_amount) DESC)                            AS rank_by_funded,
       ROUND(100 * SUM(is_bad) / SUM(is_resolved), 2)                            AS bad_loan_rate_pct,
       ROUND(100 * SUM(CASE WHEN is_bad = 1 THEN funded_amount END)
                 / SUM(SUM(CASE WHEN is_bad = 1 THEN funded_amount END)) OVER (), 2) AS share_of_principal_lost_pct
FROM v_loan
GROUP BY purpose
ORDER BY funded_amount DESC;

-- ===== Q9a: Income vs default - five income bands
SELECT income_band,
       COUNT(*)                                          AS loans,
       ROUND(AVG(loan_amount), 0)                        AS avg_loan_amount,
       ROUND(100 * AVG(int_rate), 2)                     AS avg_int_rate_pct,
       ROUND(100 * AVG(pti), 2)                          AS avg_pti_pct,
       ROUND(100 * SUM(is_bad) / SUM(is_resolved), 2)    AS bad_loan_rate_pct
FROM v_loan
GROUP BY income_band
ORDER BY income_band;

-- ===== Q9b: Same question with NTILE (income quintiles) to confirm the banding result
WITH q AS (SELECT v.*, NTILE(5) OVER (ORDER BY annual_inc) AS income_quintile FROM v_loan v)
SELECT income_quintile, ROUND(MIN(annual_inc), 0) AS min_income, ROUND(MAX(annual_inc), 0) AS max_income,
       ROUND(100 * SUM(is_bad) / SUM(is_resolved), 2) AS bad_loan_rate_pct
FROM q
GROUP BY income_quintile
ORDER BY income_quintile;

-- ===== Q10a: Delinquent loan monitoring - top 10 per state by severity then funded amount (DENSE_RANK)
WITH delinquent AS (
    SELECT customer_id, state, grade, loan_amount, installment, ROUND(pti, 4) AS pti,
           loan_status, funded_amount,
           CASE loan_status WHEN 'Late (31-120 days)' THEN 3
                            WHEN 'Late (16-30 days)'  THEN 2
                            ELSE 1 END AS severity
    FROM v_loan
    WHERE is_delinquent = 1
),
ranked AS (
    SELECT d.*, DENSE_RANK() OVER (PARTITION BY state ORDER BY severity DESC, funded_amount DESC) AS state_rank
    FROM delinquent d
)
SELECT state, state_rank, customer_id, grade, loan_amount, installment, pti, loan_status
FROM ranked
WHERE state_rank <= 10
ORDER BY state, state_rank;

-- ===== Q10b: Total amount at risk by delinquency status
SELECT loan_status, COUNT(*) AS delinquent_loans, ROUND(SUM(funded_amount), 0) AS amount_at_risk
FROM v_loan
WHERE is_delinquent = 1
GROUP BY loan_status
ORDER BY FIELD(loan_status, 'Late (31-120 days)', 'Late (16-30 days)', 'In Grace Period');

-- ===== BONUS: prove the two helper files can be rebuilt from the main tables
-- loan_count_by_year  (all rows returned should match -> mismatches = 0)
SELECT COUNT(*) AS mismatches FROM (
    SELECT issue_year, COUNT(*) c FROM loan GROUP BY issue_year) a
LEFT JOIN loan_count_by_year h ON h.issue_year = a.issue_year AND h.loan_count = a.c
WHERE h.issue_year IS NULL;
-- loan_with_region
SELECT COUNT(*) AS mismatches
FROM loan l JOIN state_region s ON s.state = l.state
LEFT JOIN loan_with_region h ON h.loan_id = l.loan_id AND h.region = s.region AND h.loan_amount = l.loan_amount
WHERE h.loan_id IS NULL;
