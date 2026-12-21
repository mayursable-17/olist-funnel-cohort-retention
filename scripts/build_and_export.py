"""Build the Olist SQLite database, export query results, and verify metrics.

Usage:
    python scripts/build_and_export.py           # --build if data/ exists, else --verify
    python scripts/build_and_export.py --build   # load Kaggle CSVs from data/, run SQL, export CSVs
    python scripts/build_and_export.py --verify  # validate exports/*.csv and run statistical tests

Zero external dependencies (Python standard library only).
"""

from __future__ import annotations

import argparse
import csv
import math
import sqlite3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = ROOT / "data"
SQL_DIR = ROOT / "sql"
EXPORTS_DIR = ROOT / "exports"
DB_PATH = ROOT / "olist.db"

# Standard Kaggle Olist CSV filenames -> SQLite table names used by sql/*.sql
TABLE_FILES = {
    "orders": "olist_orders_dataset.csv",
    "customers": "olist_customers_dataset.csv",
    "order_items": "olist_order_items_dataset.csv",
    "payments": "olist_order_payments_dataset.csv",
    "reviews": "olist_order_reviews_dataset.csv",
    "products": "olist_products_dataset.csv",
    "sellers": "olist_sellers_dataset.csv",
    "category_translation": "product_category_name_translation.csv",
}

# (sql_file, 0-based statement index, output_csv_filename)
EXPORT_MAP = [
    ("02_funnel.sql", 0, "funnel_overall.csv"),
    ("02_funnel.sql", 1, "funnel_dropoff.csv"),
    ("02_funnel.sql", 2, "funnel_monthly.csv"),
    ("02_funnel.sql", 3, "funnel_state.csv"),
    ("03_cohort.sql", 0, "repeat_rate.csv"),
    ("03_cohort.sql", 1, "cohort_retention.csv"),
    ("03_cohort.sql", 2, "cohort_summary.csv"),
    ("03_cohort.sql", 3, "repeat_gap.csv"),
    ("04_delivery.sql", 1, "delivery_vs_review.csv"),
    ("04_delivery.sql", 2, "review_late_vs_ontime.csv"),
    ("04_delivery.sql", 3, "repeat_by_delivery.csv"),
    ("04_delivery.sql", 4, "repeat_by_delay_bucket.csv"),
]


def split_statements(sql_text: str) -> list[str]:
    """Split a SQL script into executable statements, ignoring ';' in comments and strings."""
    statements: list[str] = []
    buf: list[str] = []
    i = 0
    n = len(sql_text)
    in_single = False
    in_double = False
    in_line_comment = False
    in_block_comment = False
    has_code = False

    while i < n:
        ch = sql_text[i]
        nxt = sql_text[i + 1] if i + 1 < n else ""

        if in_line_comment:
            buf.append(ch)
            if ch == "\n":
                in_line_comment = False
            i += 1
            continue

        if in_block_comment:
            buf.append(ch)
            if ch == "*" and nxt == "/":
                buf.append(nxt)
                in_block_comment = False
                i += 2
                continue
            i += 1
            continue

        if in_single:
            buf.append(ch)
            if ch == "'":
                if nxt == "'":
                    buf.append(nxt)
                    i += 2
                    continue
                in_single = False
            i += 1
            continue

        if in_double:
            buf.append(ch)
            if ch == '"':
                if nxt == '"':
                    buf.append(nxt)
                    i += 2
                    continue
                in_double = False
            i += 1
            continue

        if ch == "-" and nxt == "-":
            buf.append(ch)
            buf.append(nxt)
            in_line_comment = True
            i += 2
            continue

        if ch == "/" and nxt == "*":
            buf.append(ch)
            buf.append(nxt)
            in_block_comment = True
            i += 2
            continue

        if ch == "'":
            in_single = True
            has_code = True
            buf.append(ch)
            i += 1
            continue

        if ch == '"':
            in_double = True
            has_code = True
            buf.append(ch)
            i += 1
            continue

        if ch == ";":
            if has_code:
                statements.append("".join(buf).strip() + ";")
            buf = []
            has_code = False
            i += 1
            continue

        if not ch.isspace():
            has_code = True
        buf.append(ch)
        i += 1

    if has_code:
        statements.append("".join(buf).strip() + ";")
    return statements


def load_csv_into_sqlite(conn: sqlite3.Connection, table: str, csv_path: Path) -> int:
    with csv_path.open("r", encoding="utf-8-sig", newline="") as f:
        reader = csv.reader(f)
        header = [col.strip() for col in next(reader)]
        cols_sql = ", ".join(f'"{c}" TEXT' for c in header)
        placeholders = ", ".join("?" for _ in header)
        conn.execute(f'DROP TABLE IF EXISTS "{table}"')
        conn.execute(f'CREATE TABLE "{table}" ({cols_sql})')
        rows = [row for row in reader]
        conn.executemany(f'INSERT INTO "{table}" VALUES ({placeholders})', rows)
    return len(rows)


def build_and_export() -> None:
    if not DATA_DIR.is_dir():
        sys.exit(f"Missing data directory: {DATA_DIR}\nDownload the Kaggle dataset into data/ first.")

    missing = [fname for fname in TABLE_FILES.values() if not (DATA_DIR / fname).is_file()]
    if missing:
        sys.exit(f"Missing CSV file(s) in {DATA_DIR}: {', '.join(missing)}")

    print(f"Building {DB_PATH.name} from {DATA_DIR} ...")
    with sqlite3.connect(DB_PATH) as conn:
        for table, fname in TABLE_FILES.items():
            count = load_csv_into_sqlite(conn, table, DATA_DIR / fname)
            print(f"  Loaded {table:<22} {count:>8,} rows")

        setup_sql = (SQL_DIR / "00_setup.sql").read_text(encoding="utf-8")
        conn.executescript(setup_sql)
        print("  Applied sql/00_setup.sql (NULL cleanup + indexes)")

        EXPORTS_DIR.mkdir(exist_ok=True)
        cache: dict[str, list[str]] = {}
        for sql_file, idx, out_name in EXPORT_MAP:
            if sql_file not in cache:
                cache[sql_file] = split_statements((SQL_DIR / sql_file).read_text(encoding="utf-8"))
            query = cache[sql_file][idx]
            cur = conn.execute(query)
            headers = [desc[0] for desc in cur.description]
            out_rows = cur.fetchall()
            out_path = EXPORTS_DIR / out_name
            with out_path.open("w", encoding="utf-8", newline="") as f:
                writer = csv.writer(f)
                writer.writerow(headers)
                writer.writerows(out_rows)
            print(f"  Exported {out_name:<28} {len(out_rows):>4} rows")

    print("Build and export complete.\n")


def read_csv(name: str) -> list[dict[str, str]]:
    with (EXPORTS_DIR / name).open("r", encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def wilson_ci(x: int, n: int, z: float = 1.959963984540054) -> tuple[float, float]:
    p = x / n
    denom = 1.0 + z * z / n
    center = (p + z * z / (2.0 * n)) / denom
    half = z * math.sqrt((p * (1.0 - p) + z * z / (4.0 * n)) / n) / denom
    return max(0.0, center - half), min(1.0, center + half)


def verify_exports() -> None:
    print("Verifying exports/*.csv consistency ...")

    # 1. Funnel arithmetic
    fo = {r["stage"]: int(r["orders"]) for r in read_csv("funnel_overall.csv")}
    fd = {r["step"]: int(r["orders_lost"]) for r in read_csv("funnel_dropoff.csv")}
    assert fo["1. Purchased"] - fo["2. Approved"] == fd["Purchased -> Approved"]
    assert fo["2. Approved"] - fo["3. Shipped"] == fd["Approved -> Shipped"]
    assert fo["3. Shipped"] - fo["4. Delivered"] == fd["Shipped -> Delivered"]

    # 2. Cohort retention grid completeness (every observable month 0..end_month present)
    cr = read_csv("cohort_retention.csv")
    present = {(r["cohort_month"], int(r["month_number"])) for r in cr}
    cohorts = sorted({r["cohort_month"] for r in cr})

    def ym_idx(ym: str) -> int:
        y, m = map(int, ym.split("-"))
        return y * 12 + m

    missing_cells = []
    for c in cohorts:
        for m in range(0, ym_idx("2018-08") - ym_idx(c) + 1):
            if (c, m) not in present:
                missing_cells.append((c, m))
    assert not missing_cells, f"Missing observable cohort cells: {missing_cells}"

    # 3. Repeat totals match across repeat_rate and repeat_gap
    rr = read_csv("repeat_rate.csv")[0]
    rg = read_csv("repeat_gap.csv")
    assert int(rr["repeat_customers"]) == sum(int(r["customers"]) for r in rg)

    # 4. Delivery review totals match across delivery_vs_review and review_late_vs_ontime
    dvr = read_csv("delivery_vs_review.csv")
    rlo = {r["delivery_status"]: int(r["orders"]) for r in read_csv("review_late_vs_ontime.csv")}
    assert int(dvr[0]["orders"]) == rlo["On time"]
    assert sum(int(r["orders"]) for r in dvr[1:]) == rlo["Late"]

    # 5. Repeat-by-delivery totals match delay-bucket table
    rbd = {r["first_order_delivery"]: r for r in read_csv("repeat_by_delivery.csv")}
    rdb = read_csv("repeat_by_delay_bucket.csv")
    assert int(rbd["First order on time"]["customers"]) == int(rdb[0]["customers"])
    assert int(rbd["First order late"]["customers"]) == sum(int(r["customers"]) for r in rdb[1:])
    assert int(rbd["First order late"]["returned_within_90d"]) == sum(
        int(r["returned_within_90d"]) for r in rdb[1:]
    )

    # 6. Cohort summary sum check (informational)
    cs = read_csv("cohort_summary.csv")
    cohort_sum = sum(int(r["cohort_size"]) for r in cs)
    all_customers = int(rr["customers"])
    fm = read_csv("funnel_monthly.csv")
    fm_deliv = sum(int(r["delivered"]) for r in fm)
    reviewed_deliv = sum(int(r["orders"]) for r in dvr)

    print("  All export consistency checks PASSED.")
    print(f"  Cohort customers (2017-01..2018-08): {cohort_sum:,} vs all-dates repeat_rate: {all_customers:,} (diff {all_customers - cohort_sum:,})")
    print(f"  Delivered orders (2017-01..2018-08): {fm_deliv:,} vs reviewed delivered: {reviewed_deliv:,} (no review: {fm_deliv - reviewed_deliv:,})")

    # 7. Two-proportion z-test: late vs on-time 90-day return rate
    n1 = int(rbd["First order late"]["customers"])
    x1 = int(rbd["First order late"]["returned_within_90d"])
    n2 = int(rbd["First order on time"]["customers"])
    x2 = int(rbd["First order on time"]["returned_within_90d"])
    p1, p2 = x1 / n1, x2 / n2
    p_pool = (x1 + x2) / (n1 + n2)
    se = math.sqrt(p_pool * (1.0 - p_pool) * (1.0 / n1 + 1.0 / n2))
    z = (p1 - p2) / se
    p_val = 2.0 * (1.0 - 0.5 * (1.0 + math.erf(abs(z) / math.sqrt(2.0))))
    abs_diff_pp = (p2 - p1) * 100.0
    rel_diff_pct = (p2 - p1) / p2 * 100.0
    excess_customers = n1 * (p2 - p1)

    print("\nTwo-proportion z-test (90-day return rate, late vs on-time first orders):")
    print(f"  Late:    {x1}/{n1:,} ({p1 * 100:.2f}%)")
    print(f"  On time: {x2}/{n2:,} ({p2 * 100:.2f}%)")
    print(f"  Diff:    -{abs_diff_pp:.2f} pp ({rel_diff_pct:.1f}% relative drop, ~{excess_customers:.1f} excess customers)")
    print(f"  z = {z:.4f}, two-sided p = {p_val:.4f}")

    print("\n95% Wilson CIs by first-order delay bucket:")
    for r in rdb:
        n = int(r["customers"])
        x = int(r["returned_within_90d"])
        lo, hi = wilson_ci(x, n)
        print(f"  {r['first_order_delay']:<22} {x:>3}/{n:<6,} {x / n * 100:5.2f}%  [{lo * 100:.2f}%, {hi * 100:.2f}%]")


def main() -> None:
    parser = argparse.ArgumentParser(description="Build Olist SQLite DB, export CSVs, and verify metrics.")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--build", action="store_true", help="Load data/*.csv, run SQL, and overwrite exports/*.csv")
    group.add_argument("--verify", action="store_true", help="Verify exports/*.csv and print statistical tests")
    args = parser.parse_args()

    if args.build or (not args.verify and DATA_DIR.is_dir()):
        build_and_export()
    verify_exports()


if __name__ == "__main__":
    main()
