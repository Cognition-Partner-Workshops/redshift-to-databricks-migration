# Recon report: unit `slice-0`

- **PARITY PASS (mode live)**
- Mode: `live`
- Rerun posture: `first_run_baseline`
- Mapping version: `map-2026-12-09-v2`
- Tolerance version: `tol-2026-12-09-v1`
- Seed: `0`
- Tier 3 depth: `full`
- Generated: 2026-12-09T14:29:30.786039+00:00
- Cost: `{"source_statements": 21, "source_rows_fetched": 214970, "target_statements": 15, "target_rows_fetched": 214970, "elapsed_s": 322.651}`
- Rerun proof: passed=True fresh=pass evolved=unsupported

## Findings

- [evidence] `structural_parity` dictionary_unavailable: customers: customers: information_schema.table_constraints read failed (ServerOperationError)
- [evidence] `structural_parity` dictionary_unavailable: orders: orders: information_schema.table_constraints read failed (ServerOperationError)
- [evidence] `structural_parity` dictionary_unavailable: order_items: order_items: information_schema.table_constraints read failed (ServerOperationError)
- [evidence] `structural_parity` structural_blind: structural categories not checkable: ['constraints', 'triggers', 'sequences_identity', 'grants']

| Tier | Name | Checks | Result |
|---|---|---|---|
| 0 | structural_parity | 0 | PASS |
| 1 | counts_through_mapping | 3 | PASS |
| 2 | per_field_aggregates | 21 | PASS |
| 3 | keyed_diffs | 214970 | PASS |

## Tier 0 coverage
```json
{
  "dictionary_unavailable": [
    "customers: customers: information_schema.table_constraints read failed (ServerOperationError)",
    "orders: orders: information_schema.table_constraints read failed (ServerOperationError)",
    "order_items: order_items: information_schema.table_constraints read failed (ServerOperationError)"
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
    "redshift_src.core.customers": 2000,
    "redshift_src.core.orders": 61167,
    "redshift_src.core.order_items": 151803
  }
}
```

## Tier 2 coverage
```json
{
  "deferred_to_tier3": [
    "customers.customer_code",
    "customers.region",
    "orders.order_status",
    "order_items.sku"
  ],
  "minmax_skipped": [
    "customers.is_active"
  ]
}
```

## Tier 3 coverage
```json
{
  "customers": {
    "mode": "full_diff",
    "population": 2000,
    "null_key_rows": {
      "source": 0,
      "target": 0
    },
    "duplicate_source_key_count": 0
  },
  "orders": {
    "mode": "full_diff",
    "population": 61167,
    "null_key_rows": {
      "source": 0,
      "target": 0
    },
    "duplicate_source_key_count": 0
  },
  "order_items": {
    "mode": "full_diff",
    "population": 151803,
    "null_key_rows": {
      "source": 0,
      "target": 0
    },
    "duplicate_source_key_count": 0
  }
}
```
