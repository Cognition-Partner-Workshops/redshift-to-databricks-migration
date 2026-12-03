#!/usr/bin/env python3
"""Verify the migration_demo.core backfill against live Redshift.

Runs the same checks on Redshift (Data API, workgroup demo-wg / db demo) and on
Databricks (Statement Execution API) and prints a side-by-side Markdown table.

Env: AWS_DEMO_ACCESS_KEY_ID, AWS_DEMO_SECRET_ACCESS_KEY,
     DATABRICKS_DEMO_HOST, DATABRICKS_DEMO_TOKEN
"""
import os
import sys
import time

import boto3
import requests

warehouseId = "565cd2fd713738c4"
targetCatalog = "migration_demo"

# (table, check label, Redshift expression, Databricks expression)
# Checks listed in semanticChecks are expected to differ: they demonstrate a
# dialect behaviour difference, not a data difference, and do not fail the run.
semanticChecks = {
    "AVG(order_total), native": "Redshift AVG(DECIMAL) truncates to the input scale; Databricks returns decimal(16,6)",
    "rows passing ETL filter order_status <> 'CANCELLED  '":
        "Redshift ignores CHAR trailing blanks in comparisons; Databricks STRING keeps them",
}

checks = [
    ("core.customers", "row count", "COUNT(*)", None),
    ("core.customers", "distinct customer_id", "COUNT(DISTINCT customer_id)", None),
    ("core.customers", "active customers", "SUM(CASE WHEN is_active THEN 1 ELSE 0 END)", None),
    ("core.customers", "min signup_date", "MIN(signup_date)::VARCHAR", "CAST(MIN(signup_date) AS STRING)"),
    ("core.customers", "max signup_date", "MAX(signup_date)::VARCHAR", "CAST(MAX(signup_date) AS STRING)"),
    ("core.customers", "min created_at", "TO_CHAR(MIN(created_at), 'YYYY-MM-DD HH24:MI:SS.US')",
     "DATE_FORMAT(MIN(created_at), 'yyyy-MM-dd HH:mm:ss.SSSSSS')"),
    ("core.customers", "max created_at", "TO_CHAR(MAX(created_at), 'YYYY-MM-DD HH24:MI:SS.US')",
     "DATE_FORMAT(MAX(created_at), 'yyyy-MM-dd HH:mm:ss.SSSSSS')"),
    ("core.orders", "row count", "COUNT(*)", None),
    ("core.orders", "distinct order_id", "COUNT(DISTINCT order_id)", None),
    ("core.orders", "SUM(order_total)", "SUM(order_total)", None),
    ("core.orders", "AVG(order_total), exact to cent",
     "ROUND(SUM(order_total)::DECIMAL(38,6) / COUNT(*), 2)",
     "ROUND(SUM(order_total) / COUNT(*), 2)"),
    ("core.orders", "AVG(order_total), native", "AVG(order_total)", None),
    ("core.orders", "rows passing ETL filter order_status <> 'CANCELLED  '",
     "SUM(CASE WHEN order_status <> 'CANCELLED  ' THEN 1 ELSE 0 END)", None),
    ("core.orders", "cancelled orders (trimmed status)",
     "SUM(CASE WHEN TRIM(order_status) = 'CANCELLED' THEN 1 ELSE 0 END)", None),
    ("core.orders", "min order_ts", "TO_CHAR(MIN(order_ts), 'YYYY-MM-DD HH24:MI:SS.US')",
     "DATE_FORMAT(MIN(order_ts), 'yyyy-MM-dd HH:mm:ss.SSSSSS')"),
    ("core.orders", "max order_ts", "TO_CHAR(MAX(order_ts), 'YYYY-MM-DD HH24:MI:SS.US')",
     "DATE_FORMAT(MAX(order_ts), 'yyyy-MM-dd HH:mm:ss.SSSSSS')"),
    ("core.orders", "min loaded_at", "TO_CHAR(MIN(loaded_at), 'YYYY-MM-DD HH24:MI:SS.US')",
     "DATE_FORMAT(MIN(loaded_at), 'yyyy-MM-dd HH:mm:ss.SSSSSS')"),
    ("core.orders", "max loaded_at", "TO_CHAR(MAX(loaded_at), 'YYYY-MM-DD HH24:MI:SS.US')",
     "DATE_FORMAT(MAX(loaded_at), 'yyyy-MM-dd HH:mm:ss.SSSSSS')"),
    ("core.order_items", "row count", "COUNT(*)", None),
    ("core.order_items", "distinct order_id", "COUNT(DISTINCT order_id)", None),
    ("core.order_items", "SUM(quantity)", "SUM(quantity)", None),
    ("core.order_items", "SUM(quantity * unit_price)", "SUM(quantity * unit_price)", None),
    ("core.order_items", "SUM(discount_pct)", "SUM(discount_pct)", None),
]


def redshiftQuery(sql):
    client = boto3.client("redshift-data", region_name="us-east-1",
                          aws_access_key_id=os.environ["AWS_DEMO_ACCESS_KEY_ID"],
                          aws_secret_access_key=os.environ["AWS_DEMO_SECRET_ACCESS_KEY"])
    statementId = client.execute_statement(WorkgroupName="demo-wg", Database="demo", Sql=sql)["Id"]
    while True:
        desc = client.describe_statement(Id=statementId)
        if desc["Status"] in ("FINISHED", "FAILED", "ABORTED"):
            break
        time.sleep(1)
    if desc["Status"] != "FINISHED":
        sys.exit(f"Redshift query failed: {desc.get('Error')}")
    record = client.get_statement_result(Id=statementId)["Records"][0]
    return ["" if v.get("isNull") else str(list(v.values())[0]) for v in record]


def databricksQuery(sql):
    host = os.environ["DATABRICKS_DEMO_HOST"].rstrip("/")
    headers = {"Authorization": f"Bearer {os.environ['DATABRICKS_DEMO_TOKEN']}"}
    resp = requests.post(f"{host}/api/2.0/sql/statements", headers=headers, json={
        "warehouse_id": warehouseId, "statement": sql, "wait_timeout": "50s"})
    resp.raise_for_status()
    body = resp.json()
    while body["status"]["state"] in ("PENDING", "RUNNING"):
        time.sleep(2)
        body = requests.get(f"{host}/api/2.0/sql/statements/{body['statement_id']}", headers=headers).json()
    if body["status"]["state"] != "SUCCEEDED":
        sys.exit(f"Databricks query failed: {body['status']}")
    return ["" if v is None else str(v) for v in body["result"]["data_array"][0]]


def normalize(value):
    try:
        return format(float(value), ".6f") if "." in value or value.isdigit() else value
    except ValueError:
        return value


def main():
    tables = list(dict.fromkeys(c[0] for c in checks))
    rows = []
    for table in tables:
        tableChecks = [c for c in checks if c[0] == table]
        rsSql = "SELECT " + ", ".join(c[2] for c in tableChecks) + f" FROM {table}"
        dbxSql = "SELECT " + ", ".join(c[3] or c[2] for c in tableChecks) + f" FROM {targetCatalog}.{table}"
        rsVals, dbxVals = redshiftQuery(rsSql), databricksQuery(dbxSql)
        for check, rsVal, dbxVal in zip(tableChecks, rsVals, dbxVals):
            if check[1] in semanticChecks:
                status = "⚠️ expected"
            elif normalize(rsVal) == normalize(dbxVal):
                status = "✅"
            else:
                status = "❌"
            rows.append((table, check[1], rsVal, dbxVal, status))

    print("| Table | Check | Redshift | Databricks | Match |")
    print("|---|---|---|---|---|")
    for table, label, rsVal, dbxVal, status in rows:
        print(f"| `{table}` | {label} | {rsVal} | {dbxVal} | {status} |")
    for label, reason in semanticChecks.items():
        print(f"\n⚠️ {label}: {reason}.")
    return 1 if any(r[4] == "❌" for r in rows) else 0


if __name__ == "__main__":
    sys.exit(main())
