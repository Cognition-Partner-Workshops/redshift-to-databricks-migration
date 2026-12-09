# Recon report: unit `slice-2`

- **PARITY PASS (mode live)**
- Mode: `live`
- Rerun posture: `first_run_baseline`
- Mapping version: `map-2026-12-09-v2`
- Tolerance version: `tol-2026-12-09-v1`
- Seed: `0`
- Tier 3 depth: `full`
- Generated: 2026-12-09T14:30:33.776158+00:00
- Cost: `{"source_statements": 7, "source_rows_fetched": 2000, "target_statements": 5, "target_rows_fetched": 2000, "elapsed_s": 25.176}`
- Rerun proof: passed=True fresh=pass evolved=unsupported

## Findings

- [evidence] `structural_parity` dictionary_unavailable: customer_ltv: customer_ltv: information_schema.table_constraints read failed (ServerOperationError)
- [evidence] `structural_parity` structural_blind: structural categories not checkable: ['constraints', 'triggers', 'sequences_identity', 'grants']

| Tier | Name | Checks | Result |
|---|---|---|---|
| 0 | structural_parity | 0 | PASS |
| 1 | counts_through_mapping | 1 | PASS |
| 2 | per_field_aggregates | 9 | PASS |
| 3 | keyed_diffs | 2000 | PASS |

## Tier 0 coverage
```json
{
  "dictionary_unavailable": [
    "customer_ltv: customer_ltv: information_schema.table_constraints read failed (ServerOperationError)"
  ],
  "structural_checks": {
    "constraints": "unsupported",
    "triggers": "unsupported",
    "indexes": "unsupported",
    "sequences_identity": "unsupported",
    "grants": "unsupported"
  },
  "structural_diff": {},
  "platform_inherent": [],
  "dictionary": {
    "source": "live",
    "target": "live"
  },
  "hole_kinds": [
    "read"
  ]
}
```

## Tier 1 coverage
```json
{
  "source_counts": {
    "redshift_src.mart.customer_ltv": 2000
  }
}
```

## Tier 2 coverage
```json
{
  "deferred_to_tier3": [
    "customer_ltv.customer_code",
    "customer_ltv.region"
  ]
}
```

## Tier 3 coverage
```json
{
  "customer_ltv": {
    "mode": "full_diff",
    "population": 2000,
    "null_key_rows": {
      "source": 0,
      "target": 0
    },
    "duplicate_source_key_count": 0
  }
}
```
