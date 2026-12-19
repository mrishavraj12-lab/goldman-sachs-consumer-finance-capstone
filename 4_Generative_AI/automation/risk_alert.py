#!/usr/bin/env python3
"""
risk_alert.py - weekly delinquency / high-risk watchlist (Goldman Sachs Consumer Finance, Part 4 Option 2)

Usage:   python risk_alert.py [input_csv] [output_dir]
         python risk_alert.py loans_clean.csv outputs
Run it again on a newer file with the same columns and every output refreshes - no code changes.

High-risk rule (open loans only):
    Late (31-120 days)                         OR
    grade E, F or G  AND  PTI > 15%
Outputs (written to output_dir):
    high_risk_watchlist.csv   loans sorted by severity, then amount at risk
    risk_summary.txt          totals by state / grade / status + a ready-to-paste LLM prompt
    risk_by_state.png         states with the most amount at risk
Only pandas, numpy, matplotlib and Python's built-in modules are used.
"""
import sys, os
from datetime import date
import numpy as np
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

OPEN_STATUSES = ["Current", "In Grace Period", "Late (16-30 days)", "Late (31-120 days)"]
SEVERITY_LABEL = {3: "Critical - Late 31-120", 2: "High - delinquent, E-G, PTI>15%", 1: "Watch - current, E-G, PTI>15%"}
REQUIRED = ["loan_id", "loan_status", "grade", "state", "funded_amount", "installment", "annual_inc"]


def load(path):
    df = pd.read_csv(path)
    missing = [c for c in REQUIRED if c not in df.columns]
    if missing:
        sys.exit(f"Input file is missing required columns: {missing}")
    df["loan_status"] = df["loan_status"].astype(str).str.strip()
    df["grade"] = df["grade"].astype(str).str.strip().str.upper()
    if "pti" not in df.columns:                      # works on raw files too
        df["pti"] = df["installment"] * 12 / df["annual_inc"]
    return df


def build_watchlist(df):
    open_loans = df[df["loan_status"].isin(OPEN_STATUSES)].copy()
    late_31_120 = open_loans["loan_status"].eq("Late (31-120 days)")
    eg_high_pti = open_loans["grade"].isin(["E", "F", "G"]) & (open_loans["pti"] > 0.15)
    delinquent = open_loans["loan_status"].isin(["In Grace Period", "Late (16-30 days)", "Late (31-120 days)"])
    open_loans["severity"] = np.select([late_31_120, eg_high_pti & delinquent, eg_high_pti], [3, 2, 1], default=0)
    wl = open_loans[open_loans["severity"] > 0].copy()
    wl["risk_reason"] = wl["severity"].map(SEVERITY_LABEL)
    wl["amount_at_risk"] = wl["funded_amount"]
    wl = wl.sort_values(["severity", "amount_at_risk"], ascending=[False, False])
    cols = ["loan_id", "state", "grade", "loan_status", "funded_amount", "installment", "pti",
            "severity", "risk_reason", "amount_at_risk"]
    return open_loans, wl[cols].round({"pti": 4})


def money(x):
    return f"${x:,.0f}"


def table(g, label):
    t = g.groupby(label).agg(loans=("loan_id", "count"), amount_at_risk=("amount_at_risk", "sum"))
    return t.sort_values("amount_at_risk", ascending=False)


def write_summary(path, open_loans, wl):
    by_state, by_grade, by_status = table(wl, "state"), table(wl, "grade").sort_index(), table(wl, "loan_status")
    n_open, amt_open = len(open_loans), open_loans["funded_amount"].sum()
    lines = [f"RISK SUMMARY - generated {date.today():%d %b %Y}", "=" * 60,
             f"Open loans reviewed        : {n_open:,} ({money(amt_open)} funded)",
             f"Loans on high-risk list    : {len(wl):,} ({len(wl)/n_open:.1%} of open loans)",
             f"Total amount at risk       : {money(wl['amount_at_risk'].sum())} ({wl['amount_at_risk'].sum()/amt_open:.1%} of open funded amount)",
             "", "By status:"]
    lines += [f"  {i:<22}{int(r.loans):>7,} loans  {money(r.amount_at_risk):>16}" for i, r in by_status.iterrows()]
    lines += ["", "By grade:"] + [f"  Grade {i:<16}{int(r.loans):>7,} loans  {money(r.amount_at_risk):>16}" for i, r in by_grade.iterrows()]
    lines += ["", "Top 10 states by amount at risk:"]
    lines += [f"  {i:<22}{int(r.loans):>7,} loans  {money(r.amount_at_risk):>16}" for i, r in by_state.head(10).iterrows()]
    prompt = (
        "You are a senior loan-operations analyst at Goldman Sachs Consumer Finance. Using ONLY the aggregated figures below "
        "(no borrower-level data), write a short weekly alert for loan officers: (1) the headline risk, (2) the two states and the "
        "grade needing most attention, (3) three concrete actions for this week. Do not invent numbers; if a figure is not "
        "given, say so.\n\n"
        f"High-risk rule: Late (31-120 days), or grade E-G with PTI above 15%, on open loans.\n"
        f"Open loans: {n_open:,}. High-risk loans: {len(wl):,}. Amount at risk: {money(wl['amount_at_risk'].sum())}.\n"
        "By status: " + "; ".join(f"{i}: {int(r.loans):,} loans, {money(r.amount_at_risk)}" for i, r in by_status.iterrows()) + ".\n"
        "By grade: " + "; ".join(f"{i}: {int(r.loans):,} loans, {money(r.amount_at_risk)}" for i, r in by_grade.iterrows()) + ".\n"
        "Top 5 states: " + "; ".join(f"{i}: {int(r.loans):,} loans, {money(r.amount_at_risk)}" for i, r in by_state.head(5).iterrows()) + "."
    )
    lines += ["", "=" * 60, "READY-TO-PASTE LLM PROMPT", "=" * 60, prompt]
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def write_chart(path, wl):
    top = table(wl, "state").head(10).sort_values("amount_at_risk")
    fig, ax = plt.subplots(figsize=(8, 5))
    ax.barh(top.index, top["amount_at_risk"] / 1e6, color="#c0504d")
    for i, v in enumerate(top["amount_at_risk"] / 1e6):
        ax.text(v + 0.05, i, f"${v:,.1f}M", va="center", fontsize=8)
    ax.set_title("Top 10 states by amount at risk (high-risk open loans)", fontweight="bold")
    ax.set_xlabel("Amount at risk ($ million)"); ax.set_ylabel("State")
    fig.tight_layout(); fig.savefig(path, dpi=150); plt.close(fig)


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else "loans_clean.csv"
    out = sys.argv[2] if len(sys.argv) > 2 else "."
    os.makedirs(out, exist_ok=True)
    df = load(src)
    open_loans, wl = build_watchlist(df)
    wl.to_csv(os.path.join(out, "high_risk_watchlist.csv"), index=False)
    write_summary(os.path.join(out, "risk_summary.txt"), open_loans, wl)
    write_chart(os.path.join(out, "risk_by_state.png"), wl)
    print(f"Read {len(df):,} loans | open {len(open_loans):,} | watchlist {len(wl):,} | "
          f"amount at risk {money(wl['amount_at_risk'].sum())} -> files written to '{out}'")


if __name__ == "__main__":
    main()
