# bidama-kakeibo

kakeibo (家計簿): the household account book — what the software factory writes down about its work, in order, never unwritten.

kakeibo (家計簿): a blue bidama: the factory's task ledger: task and stage-attempt rows, contract hashes, three label classes.

## Use

In a project's Bluefile:

```
source("bidama-kakeibo", "github:pleme-io/bidama-kakeibo", "bidamas")
```

Then `use("kakeibo", %i[append by_task ...])` and reach the rest qualified:
`kakeibo::attempt_row`, `kakeibo::human_verdict_checked`,
`kakeibo::to_query_rows`.

## Rows

| Record | Carries |
|---|---|
| `task_row` | intent, acceptance-contract hash, entry time |
| `attempt_row` | junction, tier, model, spec version, tokens, cost, latency, gate verdict, escalation |
| `human_verdict` | the gold label: accepted / rejected / modified |
| `production_outcome` | the delayed label: survived days, rollback, incident |

The core is pure; the store is the caller's seam (kueri to query, khipu for
the append shape, gitto to anchor). `to_query_rows` renders every row as the
string-keyed document kueri returns.

## Test

```
BLUE_PATH=bidamas blue test bidamas/kakeibo/kakeibo.b
```

## The store level

`kakeibo/store` files the book in one DuckDB database: `open` (idempotent
schema), `task_insert` / `attempt_insert` / `verdict_insert` /
`outcome_insert` (the statement that files one row, run with `kueri::run_at`;
each accepts the record or its query document; verdicts cross the border as
text), `tasks_for` / `attempts_for` (query
documents back, filing order), `snapshot` (every row as canonical JSON, the
deterministic render) and `anchor_b3` (the BLAKE3-256 of the snapshot — the
fact that makes a silently-changed book detectable).

A level never imports its ancestor, so the records-to-docs round trip lives
with the caller. Values cross the SQL border only through `kueri::quote_str`
and the integer/boolean renderers; the table name is a closed set.

`pending-kakeibo: provas-ledger` — anchoring is BLAKE3-of-snapshot today;
recording it in provas' merkle ledger waits on a blue surface for provas
(Rust-only at 0.1.x, no bidama integration exists yet).
