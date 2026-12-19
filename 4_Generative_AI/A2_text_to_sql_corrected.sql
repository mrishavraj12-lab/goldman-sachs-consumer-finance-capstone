-- =====================================================================
-- PART 4 / TASK A2 - TEXT-TO-SQL: attempt 1 (schema-only prompt) vs corrected SQL
-- Questions tested: Part 1 Q2 (bad-loan rate), Q4 (states), Q9 (income bands)
-- =====================================================================
USE goldman;

-- ---------- ATTEMPT 1 (prompt gave only the table schema, no metric definitions) ----------
-- Q2 attempt 1   -> ERROR: base is ALL loans, so the rate is 6.61% instead of 18.96%
SELECT COUNT(*) AS total_loans,
       SUM(loan_status IN ('Charged Off','Default')) AS bad_loans,
       ROUND(100*SUM(loan_status IN ('Charged Off','Default'))/COUNT(*),2) AS bad_loan_rate
FROM loan;

-- Q4 attempt 1   -> ERROR: rate on all loans; lowest-5 = ID 1.14%, ME, VT, DC, OR; highest-5 includes HI and misses MS
SELECT state, COUNT(*) AS loans,
       ROUND(100*SUM(loan_status IN ('Charged Off','Default'))/COUNT(*),2) AS bad_rate,
       ROUND(AVG(loan_amount),0) AS avg_amt, ROUND(AVG(int_rate)*100,2) AS avg_rate
FROM loan GROUP BY state HAVING COUNT(*) >= 500 ORDER BY bad_rate ASC LIMIT 5;

-- Q9 attempt 1   -> ERRORS: (a) all-loans base, (b) PTI = installment/income (missing x12), (c) band edges use <= so
--                   borrowers earning exactly $60,000 / $75,000 / $100,000 fall in the wrong band
SELECT CASE WHEN c.annual_inc<45000 THEN 'under 45k' WHEN c.annual_inc<=60000 THEN '45-60k'
            WHEN c.annual_inc<=75000 THEN '60-75k' WHEN c.annual_inc<=100000 THEN '75-100k' ELSE '100k+' END AS band,
       COUNT(*) AS loans,
       ROUND(100*SUM(l.loan_status IN ('Charged Off','Default'))/COUNT(*),2) AS bad_rate,
       ROUND(AVG(l.installment/c.annual_inc)*100,2) AS avg_pti
FROM loan l JOIN customer c ON c.customer_id=l.customer_id GROUP BY band ORDER BY MIN(c.annual_inc);

-- ---------- CORRECTED (prompt v2/v3: schema + metric definitions + 'use the resolved base' + band edges) ----------
-- Q2 corrected: 18.96% on the resolved base
SELECT SUM(is_bad) AS bad_loans, SUM(is_resolved) AS resolved_loans,
       ROUND(100*SUM(is_bad)/SUM(is_resolved),2) AS bad_loan_rate_resolved_pct
FROM v_loan;

-- Q4 corrected: lowest-5 = ID 8.54, ME 9.63, DC 11.44, VT 11.45, OR 12.83; highest-5 = AL, LA, SD, WY, MS 25.44
WITH s AS (SELECT state, COUNT(*) loans, ROUND(100*SUM(is_bad)/SUM(is_resolved),2) bad_rate,
                  ROUND(AVG(loan_amount),0) avg_amt, ROUND(100*AVG(int_rate),2) avg_rate
           FROM v_loan GROUP BY state HAVING COUNT(*) >= 500),
     r AS (SELECT s.*, ROW_NUMBER() OVER (ORDER BY bad_rate) lo, ROW_NUMBER() OVER (ORDER BY bad_rate DESC) hi FROM s)
SELECT state, loans, bad_rate, avg_amt, avg_rate FROM r WHERE lo <= 5 OR hi <= 5 ORDER BY bad_rate;

-- Q9 corrected: bands are [lower, upper), PTI = installment*12/annual_inc, resolved base
SELECT income_band, COUNT(*) AS loans,
       ROUND(100*SUM(is_bad)/SUM(is_resolved),2) AS bad_rate,
       ROUND(100*AVG(pti),2) AS avg_pti
FROM v_loan GROUP BY income_band ORDER BY income_band;
