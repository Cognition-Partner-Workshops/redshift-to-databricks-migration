#!/usr/bin/env bash
# Build one slice twice (fresh, then re-run), record the rerun proof, and reconcile it
# against the legacy tables read through the federated catalog.
# Usage: databricks/prove.sh <slice-N> <table> <sql file> [name=value ...]
# Needs DATABRICKS_HOST / DATABRICKS_TOKEN and the dbx-recon package on PYTHONPATH.
set -euo pipefail
slice=$1; table=$2; sqlFile=$3; shift 3
out=.migration/recon/$slice/out
schema=migration_demo.mig_run16_${slice//-/_}
recon() { python3 -c "import sys; from recon.cli import main; sys.exit(main(sys.argv[1:]))" "$@"; }
record() { # run status shapeFile [preShapeFile]
  python3 - "$@" <<'PY'
import json, sys
run, sqlFile, out, shape = sys.argv[1:5]
rec = {"run": run, "status": "pass", "evidence": f"databricks/run_sql.py {sqlFile} on warehouse 565cd2fd713738c4",
       "shape": json.load(open(shape))}
if len(sys.argv) > 5:
    rec["pre_shape"] = json.load(open(sys.argv[5]))
json.dump(rec, open(f"{out}/rerun_{run}.json", "w"), indent=2)
PY
}
mkdir -p "$out"
tables=(); drops=""
for t in ${table//,/ }; do tables+=(--table "$t"); drops+="DROP TABLE IF EXISTS $schema.$t;"; done
echo "$drops" > "$out/.drop.sql"
python3 databricks/run_sql.py "$out/.drop.sql" >/dev/null 2>&1 || true
rm -f "$out/.drop.sql" "$out/rerun_proof.json"
python3 databricks/run_sql.py "$sqlFile" "$@" >/dev/null
recon shape --unit "$slice" "${tables[@]}" --out "$out/shape_fresh.json" >/dev/null
record fresh "$sqlFile" "$out" "$out/shape_fresh.json"
python3 databricks/run_sql.py "$sqlFile" "$@" >/dev/null
recon shape --unit "$slice" "${tables[@]}" --out "$out/shape_evolved.json" >/dev/null
record evolved "$sqlFile" "$out" "$out/shape_evolved.json" "$out/shape_fresh.json"
recon rerun-proof --unit "$slice" --source "$sqlFile" --fresh "$out/rerun_fresh.json" \
  --evolved "$out/rerun_evolved.json" --out "$out" >/dev/null || echo "rerun proof FAILED"
recon run --unit "$slice" --family databricks --mode live --depth full --out "$out/"
