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
