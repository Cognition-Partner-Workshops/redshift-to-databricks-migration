#!/usr/bin/env python3
"""Run a SQL file on the migration SQL warehouse, one statement at a time.

Usage: run_sql.py <file.sql> [name=value ...]
Named parameter markers (:name) are bound from the name=value arguments as strings.
Host and token come from DATABRICKS_HOST / DATABRICKS_TOKEN (or the *_DEMO_* pair).
"""
import json
import os
import re
import sys
import time
import urllib.request

warehouseId = "565cd2fd713738c4"
host = (os.environ.get("DATABRICKS_DEMO_HOST") or os.environ["DATABRICKS_HOST"]).rstrip("/")
token = os.environ.get("DATABRICKS_DEMO_TOKEN") or os.environ["DATABRICKS_TOKEN"]


def call(method, path, body=None):
    req = urllib.request.Request(
        host + path, method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"})
    with urllib.request.urlopen(req) as resp:
        return json.load(resp)


def splitStatements(text):
    noComments = "\n".join(line for line in text.splitlines() if not line.strip().startswith("--"))
    return [s.strip() for s in noComments.split(";") if s.strip()]


def run(statement, params):
    used = [{"name": k, "value": v, "type": "STRING"} for k, v in params.items()
            if re.search(rf":{k}\b", statement)]
    d = call("POST", "/api/2.0/sql/statements", {
        "warehouse_id": warehouseId, "statement": statement, "parameters": used,
        "wait_timeout": "50s"})
    while d["status"]["state"] in ("PENDING", "RUNNING"):
        time.sleep(2)
        d = call("GET", f"/api/2.0/sql/statements/{d['statement_id']}")
    if d["status"]["state"] != "SUCCEEDED":
        sys.exit(json.dumps(d["status"], indent=2))
    cols = [c["name"] for c in d.get("manifest", {}).get("schema", {}).get("columns", [])]
    rows = d.get("result", {}).get("data_array") or []
    return cols, rows


if __name__ == "__main__":
    params = dict(a.split("=", 1) for a in sys.argv[2:])
    for stmt in splitStatements(open(sys.argv[1]).read()):
        cols, rows = run(stmt, params)
        if cols:
            print("\t".join(cols))
        for row in rows:
            print("\t".join("" if v is None else str(v) for v in row))
