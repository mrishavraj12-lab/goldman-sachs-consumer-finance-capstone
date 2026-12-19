# Goldman Sachs Consumer Finance: Loan Risk Analytics (Capstone)

End-to-end analysis of **270,299 personal loans (2012-2019)** using SQL, Power BI, Python and generative AI.

**Headline result:** 19.0% of resolved loans go bad (17,863 of 94,224); principal lost is $279.7M. The 6.6% rate on all loans understates risk because 63% of loans are still Current.

## Repository structure

| Folder | Contents |
|---|---|
| `1_SQL/` | `Goldman_Sachs_SQL_Queries.sql` (cleaning + 10 business questions), `Goldman_Sachs_SQL_Analysis.pptx` (12 slides), `csv_to_sql.py` (loader) |
| `2_Dashboard/` | `Goldman_Sachs_Dashboard_Pages.pdf` (6-page Power BI dashboard + drill-through, tooltip and info pages), `Dashboard_Screenshots_and_Insights.docx`. The `.pbix` file is submitted on the course portal. |
| `3_Python_EDA/` | `Goldman_Sachs_EDA.ipynb` (executed), `EDA_One_Page_Summary.docx`, `loans_clean_part1.zip` + `loans_clean_part2.zip` (cleaned data, split because of GitHub's size limit) |
| `4_Generative_AI/` | `GenAI_Prompt_Log_and_Reflection.docx` (prompt log, A1-A3, reflection), `A2_text_to_sql_corrected.sql`, anonymised A1 sample, `automation/` (Python risk watchlist script and its outputs) |
| `5_Summary_Report/` | `Summary_Insights_Report.docx` (2-page recommendations for leadership) |

## Key metric definitions (used in every part)
Bad loan = Charged Off or Default. Resolved loan = Fully Paid, Charged Off or Default. **Bad-loan rate = bad / resolved.** Delinquent = In Grace Period, Late 16-30 or Late 31-120. NPL = Late 31-120, Default or Charged Off. PTI = installment x 12 / annual income. High-risk borrower = grade E-G, or PTI above 15%, or currently delinquent.

## Five strongest risk drivers
1. **Grade:** 5.8% (A) to 48.1% (G)
2. **Term:** 15.0% (36 months) vs 31.4% (60 months)
3. **PTI:** 12.8% (up to 5%) vs 26.1% (above 15%)
4. **Purpose:** 13.2% (car) vs 27.2% (small business)
5. **Income:** 14.8% ($100k+) vs 22.6% (under $45k)

## How to run
- **SQL:** load the CSVs with `1_SQL/csv_to_sql.py` (edit the user/password), then run `Goldman_Sachs_SQL_Queries.sql` in MySQL.
- **Python EDA:** unzip the two `loans_clean_part*.zip` files if you want the cleaned data; the notebook reads the raw `loan.csv`, `customer.csv` and `state_region.csv`.
- **Automation:** `python 4_Generative_AI/automation/risk_alert.py loans_clean.csv output_folder` (Pandas, NumPy, Matplotlib only; rerun on a new file with no code changes).

## Notes
- Data rule for AI: no customer IDs or raw customer rows were sent to any AI tool; only aggregated tables and anonymised samples.
- Estimated net revenue is built from scheduled interest and has no recovery data.
- The regional map on dashboard page 4 is a treemap because filled-map visuals were disabled in the Power BI environment.
