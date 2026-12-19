"""Load the Goldman Sachs CSVs into MySQL (edit USER / PASSWORD / HOST / DB)."""
import pandas as pd
from sqlalchemy import create_engine, types as T

USER, PASSWORD, HOST, DB = "root", "your_password", "localhost", "goldman"
DATA_DIR = "."   # folder holding the CSV files
engine = create_engine(f"mysql+pymysql://{USER}:{PASSWORD}@{HOST}/{DB}?charset=utf8mb4")

tables = {
    "loan": ("loan.csv", {"customer_id": T.VARCHAR(255), "loan_status": T.VARCHAR(30),
                          "state": T.VARCHAR(2), "term": T.VARCHAR(15), "grade": T.VARCHAR(1),
                          "issue_d": T.VARCHAR(10), "issue_date": T.VARCHAR(20),
                          "type": T.VARCHAR(20), "purpose": T.VARCHAR(30),
                          "description": T.VARCHAR(200), "notes": T.VARCHAR(10)}),
    "customer": ("customer.csv", {"customer_id": T.VARCHAR(255), "emp_title": T.VARCHAR(200),
                                  "emp_length": T.VARCHAR(15), "home_ownership": T.VARCHAR(15),
                                  "verification_status": T.VARCHAR(20), "zip_code": T.VARCHAR(5),
                                  "addr_state": T.VARCHAR(2)}),
    "state_region": ("state_region.csv", {}),
    "loan_purposes": ("loan_purposes.csv", {}),
    "loan_with_region": ("loan_with_region.csv", {}),
    "loan_count_by_year": ("loan_count_by_year.csv", {}),
}
for name, (f, dtype) in tables.items():
    df = pd.read_csv(f"{DATA_DIR}/{f}")
    df.to_sql(name, engine, if_exists="replace", index=False, dtype=dtype, chunksize=20000)
    print(f"loaded {name}: {len(df):,} rows")
