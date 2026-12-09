@moduledoc """
kakeibo::store — the account book on disk: one DuckDB file, four append-only
tables, and the deterministic snapshot whose BLAKE3 anchor the factory
records. Every value crosses the SQL border through kueri::quote_str or the
integer and boolean renderers below — never by interpolating caller text.

The border speaks query documents (string keys, the shape kakeibo's `*_doc`
words render and kueri's rows return), and the field reads below accept the
record too: a task files identically as `task_row(...)` or `task_doc(...)`.
Verdicts cross as text; `verdict_of` is the way back for the gold labels.
A level never imports its ancestor, so the round trip through the records
lives with the caller, not here.

    contains?(schema_script, "kakeibo_tasks") #=> true
"""

use("kueri", %i[quote_str rows_at run_at])
use("retsu", %i[first is_empty size])
use("shomei", %i[hash_message is_hash_hex])
use("tesuto", [:raises?])

@doc """
schema_script: the four CREATE TABLE statements, joined as one script. Every
table is IF NOT EXISTS, so `open` may run it any number of times. The ledger
is append-only: no table carries a key, because no row is ever replaced.

    contains?(schema_script, "CREATE TABLE IF NOT EXISTS kakeibo_attempts") #=> true
"""
def schema_script()
  join_lines(
    [
      "CREATE TABLE IF NOT EXISTS kakeibo_tasks (task_b3 VARCHAR, intent VARCHAR, contract_b3 VARCHAR, created_ms BIGINT);",
      "CREATE TABLE IF NOT EXISTS kakeibo_attempts (task_b3 VARCHAR, junction VARCHAR, tier VARCHAR, model VARCHAR, spec_version VARCHAR, tokens_in BIGINT, tokens_out BIGINT, cost_micros BIGINT, latency_ms BIGINT, verdict VARCHAR, escalated BOOLEAN);",
      "CREATE TABLE IF NOT EXISTS kakeibo_verdicts (task_b3 VARCHAR, verdict VARCHAR, at_ms BIGINT);",
      "CREATE TABLE IF NOT EXISTS kakeibo_outcomes (task_b3 VARCHAR, survived_days BIGINT, rolled_back BOOLEAN, incident BOOLEAN);"
    ]
  )
end

@doc """
tables: the four table names, schema order — the closed set a snapshot reads.

    size(tables) == 4 #=> true
"""
def tables()
  %w[kakeibo_tasks kakeibo_attempts kakeibo_verdicts kakeibo_outcomes]
end

@doc """
sql_bool: a boolean as the SQL literal DuckDB reads.

    sql_bool(true) == "TRUE" #=> true
"""
def sql_bool(b)
  if b
    "TRUE"
  else
    "FALSE"
  end
end

@doc """
verdict_of: the keyword `to_s` files, or nil for any other text,
closed over the gold-label set accepted/rejected/modified — the way back for
a human verdict; a gate verdict stays text until its caller says otherwise.

    verdict_of("modified") == :modified #=> true
"""
def verdict_of(text)
  found = filter((v) -> to_s(v) == text, %i[accepted rejected modified])
  if is_empty(found)
    nil
  else
    first(found)
  end
end

@doc """
open: `db` with the schema in place; nil. Idempotent — the schema is all IF
NOT EXISTS, so opening an already-open book is a no-op and opening a fresh
file creates it.

    s = schema_script
    size(split(s, "CREATE TABLE ")) == size(split(s, "IF NOT EXISTS")) #=> true
"""
def open(db)
  run_at(db, schema_script)
  nil
end

@doc """
record_task: one task filed, from its record or its query document. The row
is never replaced.

    r = {task_b3: "O'B", intent: "i", contract_b3: "c", created_ms: 1}
    task_insert(r) #=> "INSERT INTO kakeibo_tasks VALUES ('O''B', 'i', 'c', 1)"
"""
def record_task(db, row)
  run_at(db, task_insert(row))
  nil
end

@doc """
task_insert: the statement `record_task` runs for one task row, every text
field quoted by kueri::quote_str.

    r = {task_b3: "t", intent: "say 'hi'", contract_b3: "c", created_ms: 2}
    contains?(task_insert(r), "'say ''hi'''") #=> true
"""
def task_insert(row)
  "INSERT INTO kakeibo_tasks VALUES (#{quote_str(row.task_b3)}, #{quote_str(row.intent)}, #{quote_str(row.contract_b3)}, #{to_s(row.created_ms)})"
end

@doc """
record_attempt: one attempt filed; the verdict lands as text and the
escalation as a SQL boolean.

    a = {task_b3: "t", junction: "lint", tier: 1, model: "m", spec_version: "1"}
    a = {**a, tokens_in: 3, tokens_out: 4, cost_micros: 5, latency_ms: 6}
    s = attempt_insert({**a, verdict: :pass, escalated: true})
    ends_with?(s, "'pass', TRUE)") #=> true
"""
def record_attempt(db, row)
  run_at(db, attempt_insert(row))
  nil
end

@doc """
attempt_insert: the statement `record_attempt` runs for one attempt row.

    a = {task_b3: "t", junction: "lint", tier: 1, model: "m", spec_version: "1"}
    a = {**a, tokens_in: 3, tokens_out: 4, cost_micros: 5, latency_ms: 6}
    s = attempt_insert({**a, verdict: :fail, escalated: false})
    contains?(s, "('t', 'lint', 1, 'm', '1', 3, 4, 5, 6, 'fail', FALSE)") #=> true
"""
def attempt_insert(row)
  "INSERT INTO kakeibo_attempts VALUES (#{quote_str(row.task_b3)}, #{quote_str(row.junction)}, #{to_s(row.tier)}, #{quote_str(row.model)}, #{quote_str(row.spec_version)}, #{to_s(row.tokens_in)}, #{to_s(row.tokens_out)}, #{to_s(row.cost_micros)}, #{to_s(row.latency_ms)}, #{quote_str(to_s(row.verdict))}, #{sql_bool(row.escalated)})"
end

@doc """
record_human_verdict: one gold label filed.

    v = {task_b3: "t", verdict: :rejected, at_ms: 9}
    verdict_insert(v) #=> "INSERT INTO kakeibo_verdicts VALUES ('t', 'rejected', 9)"
"""
def record_human_verdict(db, row)
  run_at(db, verdict_insert(row))
  nil
end

@doc """
verdict_insert: the statement `record_human_verdict` runs; the verdict
crosses as its text.

    v = {task_b3: "t", verdict: :modified, at_ms: 3}
    contains?(verdict_insert(v), "'modified'") #=> true
"""
def verdict_insert(row)
  "INSERT INTO kakeibo_verdicts VALUES (#{quote_str(row.task_b3)}, #{quote_str(to_s(row.verdict))}, #{to_s(row.at_ms)})"
end

@doc """
record_production_outcome: one delayed label filed.

    o = {task_b3: "t", survived_days: 3, rolled_back: true, incident: false}
    outcome_insert(o) #=> "INSERT INTO kakeibo_outcomes VALUES ('t', 3, TRUE, FALSE)"
"""
def record_production_outcome(db, row)
  run_at(db, outcome_insert(row))
  nil
end

@doc """
outcome_insert: the statement `record_production_outcome` runs; the two
flags cross as SQL booleans.

    o = {task_b3: "t", survived_days: 0, rolled_back: false, incident: true}
    ends_with?(outcome_insert(o), "0, FALSE, TRUE)") #=> true
"""
def outcome_insert(row)
  "INSERT INTO kakeibo_outcomes VALUES (#{quote_str(row.task_b3)}, #{to_s(row.survived_days)}, #{sql_bool(row.rolled_back)}, #{sql_bool(row.incident)})"
end

@doc """
filed_query: the query `tasks_for` and `attempts_for` run: `table`'s rows
for `task_b3`, in filing order. `table` must be one of
`kakeibo::store::tables`, and the task is quoted.

    q = filed_query("kakeibo_tasks", "O'B")
    contains?(q, "= 'O''B' ORDER BY rowid") #=> true
"""
def filed_query(table, task_b3)
  "SELECT * FROM #{known_table(table)} WHERE task_b3 = #{quote_str(task_b3)} ORDER BY rowid"
end

@doc """
tasks_for: the task rows filed for `task_b3`, in filing order, as query
documents — string keys, the shape kueri returns.

    contains?(filed_query("kakeibo_tasks", "t"), "FROM kakeibo_tasks") #=> true
"""
def tasks_for(db, task_b3)
  rows_at(db, filed_query("kakeibo_tasks", task_b3))
end

@doc """
attempts_for: the attempt rows filed for `task_b3`, in filing order, as query
documents; the verdict is text, the escalation a boolean.

    q = filed_query("kakeibo_attempts", "t")
    contains?(q, "FROM kakeibo_attempts WHERE task_b3 = 't'") #=> true
"""
def attempts_for(db, task_b3)
  rows_at(db, filed_query("kakeibo_attempts", task_b3))
end

@doc """
doc_query: the query `doc_texts` runs: each row as to_json text, in filing
order. `table` must be one of `kakeibo::store::tables` — anything else is
refused loudly, because it would otherwise interpolate caller text into SQL.

    contains?(doc_query("kakeibo_verdicts"), "ORDER BY rowid") #=> true
"""
def doc_query(table)
  "SELECT to_json(t)::VARCHAR AS per_row FROM #{known_table(table)} t ORDER BY rowid"
end

@doc """
known_table: `table` itself when it is one of `kakeibo::store::tables`;
anything else raises `:bad_table`, so no caller text reaches SQL as a name.

    known_table("kakeibo_outcomes") #=> "kakeibo_outcomes"
"""
def known_table(table)
  if member?(table, tables)
    table
  else
    raise(:bad_table, "#{table} is not one of kakeibo::store::tables")
  end
end

@doc """
doc_texts: one table's rows as to_json text each, in filing order; read the
`per_row` field of each row the query returns. A table outside
`kakeibo::store::tables` is refused before the book is opened.

    raises?(:bad_table, () -> doc_texts("never-opened.duckdb", "users")) #=> true
"""
def doc_texts(db, table)
  rows_at(db, doc_query(table))
end

@doc """
canonical_texts: raw to_json texts with every object's keys sorted, so the
render does not depend on the engine's column order.

    canonical_texts(["{\"b\": 1, \"a\": 2}"]) == ["{\"a\":2,\"b\":1}"] #=> true
"""
def canonical_texts(texts)
  map(json_canonical, texts)
end

@doc """
texts_of: the texts a query's rows carry in their `per_row` field.

    rows = [{"per_row" => "{\"a\":1}"}, {"per_row" => "{\"b\":2}"}]
    texts_of(rows) #=> ["{\"a\":1}", "{\"b\":2}"]

    texts_of([]) #=> []

    texts_of([{"per_row" => "{\"a\":1}"}]) #=> ["{\"a\":1}"]
"""
def texts_of(rows)
  map((row) -> row.per_row, rows)
end

@doc """
snapshot: every row of the book as canonical JSON text, tables in schema
order and rows in filing order — the deterministic render the anchor hashes.
Two books holding the same rows in the same order render the same bytes
whatever engine read them.

    one = (t) -> [{"per_row" => "{\"t\": \"#{t}\", \"a\": 1}"}]
    nth(1, snapshot_of(one)) #=> "{\"a\":1,\"t\":\"kakeibo_attempts\"}"
"""
def snapshot(db)
  snapshot_of((table) -> doc_texts(db, table))
end

@doc """
snapshot_of: the snapshot render over `read`, which answers a table's query
rows: tables in schema order, each row's text canonical.

    snapshot_of((_t) -> []) #=> []
"""
def snapshot_of(read)
  reduce(
    (texts, table) -> append(texts, canonical_texts(texts_of(read(table)))),
    [],
    tables
  )
end

@doc """
anchor_b3: the BLAKE3-256 of the snapshot, lowercase hex — the fact the
factory records so a book that changed in silence is detectable. An empty
book anchors the empty text, which is a value, not a refusal.

    anchor_of([]) == hash_message("") #=> true
"""
def anchor_b3(db)
  anchor_of(snapshot(db))
end

@doc """
anchor_of: the BLAKE3-256 of snapshot texts joined one per line, lowercase
hex; the order of the texts is part of what it anchors.

    anchor_of(["{}", "[]"]) == anchor_of(["[]", "{}"]) #=> false
"""
def anchor_of(texts)
  hash_message(unlines(texts))
end

test "the schema script names the four tables and never replaces a row"
  assert contains?(schema_script, "kakeibo_tasks")
  assert contains?(schema_script, "kakeibo_attempts")
  assert contains?(schema_script, "kakeibo_verdicts")
  assert contains?(schema_script, "kakeibo_outcomes")
  assert contains?(schema_script, "IF NOT EXISTS")
  assert contains?(schema_script, "PRIMARY KEY") == false
  assert contains?(schema_script, "UPDATE") == false
  assert size(tables) == 4
end

test "value renderers are closed and total"
  assert sql_bool(true) == "TRUE"
  assert sql_bool(false) == "FALSE"
  assert to_s(:accepted) == "accepted"
  assert verdict_of("modified") == :modified
  assert verdict_of("accepted") == :accepted
  assert verdict_of("rejected") == :rejected
  assert verdict_of("maybe").nil?
  assert canonical_texts(["{\"b\": 1, \"a\": 2}"]) == ["{\"a\":2,\"b\":1}"]
  assert texts_of([{"per_row" => "{\"a\":1}"}]) == ["{\"a\":1}"]
end

test "a table outside the closed set is refused loudly"
  assert raises?(:bad_table, () -> doc_query("kakeibo_secrets; DROP TABLE"))
  assert raises?(:bad_table, () -> doc_query(""))
  assert raises?(:bad_table, () -> known_table("users"))
  assert raises?(:bad_table, () -> filed_query("users", "t"))
  assert raises?(:bad_table, () -> doc_texts("never-opened.duckdb", "users"))
  assert known_table("kakeibo_tasks") == "kakeibo_tasks"
  assert contains?(doc_query("kakeibo_tasks"), "FROM kakeibo_tasks t")
  assert filed_query("kakeibo_verdicts", "a'b") ==
    "SELECT * FROM kakeibo_verdicts WHERE task_b3 = 'a''b' ORDER BY rowid"
end

test "each insert statement renders its row in schema column order"
  assert task_insert(
    {task_b3: "t", intent: "it's", contract_b3: "c", created_ms: 5}
  ) == "INSERT INTO kakeibo_tasks VALUES ('t', 'it''s', 'c', 5)"
  a = {
    task_b3: "t",
    junction: "review",
    tier: 3,
    model: "m",
    spec_version: "s7",
    tokens_in: 10,
    tokens_out: 20,
    cost_micros: 30,
    latency_ms: 40,
    verdict: :pass,
    escalated: true
  }
  assert attempt_insert(a) ==
    "INSERT INTO kakeibo_attempts VALUES ('t', 'review', 3, 'm', 's7', 10, 20, 30, 40, 'pass', TRUE)"
  assert verdict_insert({task_b3: "t", verdict: :accepted, at_ms: 0}) ==
    "INSERT INTO kakeibo_verdicts VALUES ('t', 'accepted', 0)"
  assert outcome_insert(
    {task_b3: "t", survived_days: 12, rolled_back: false, incident: false}
  ) == "INSERT INTO kakeibo_outcomes VALUES ('t', 12, FALSE, FALSE)"
end

test "the snapshot render keeps schema order and the anchor keeps text order"
  assert snapshot_of((_t) -> []) == []
  read = (t) -> [{"per_row" => "{\"t\": \"#{t}\", \"n\": #{size(t)}}"}]
  assert snapshot_of(read) ==
    [
      "{\"n\":13,\"t\":\"kakeibo_tasks\"}",
      "{\"n\":16,\"t\":\"kakeibo_attempts\"}",
      "{\"n\":16,\"t\":\"kakeibo_verdicts\"}",
      "{\"n\":16,\"t\":\"kakeibo_outcomes\"}"
    ]
  assert anchor_of([]) == hash_message("")
  assert is_hash_hex(anchor_of(["{}"]))
  assert anchor_of(%w[a b]) != anchor_of(%w[b a])
end

test "open is idempotent and the round trip returns the rows that went in", {
  kind: :integration,
  allow: %i[filesystem process]
}
  dir = temp_dir("kakeibo-store")
  db = "#{dir}/ledger.duckdb"
  open(db)
  open(db)
  record_task(
    db,
    {
      "task_b3" => "b3",
      "intent" => "ship it",
      "contract_b3" => "c3",
      "created_ms" => 5
    }
  )
  record_attempt(
    db,
    {
      "task_b3" => "b3",
      "junction" => "compile",
      "tier" => 2,
      "model" => "amazon.ergo-1.0",
      "spec_version" => "spec-7",
      "tokens_in" => 1250,
      "tokens_out" => 380,
      "cost_micros" => 900,
      "latency_ms" => 2417,
      "verdict" => :pass,
      "escalated" => false
    }
  )
  record_attempt(
    db,
    {
      "task_b3" => "b3",
      "junction" => "review",
      "tier" => 3,
      "model" => "claude-opus-5-5",
      "spec_version" => "spec-7",
      "tokens_in" => 2100,
      "tokens_out" => 640,
      "cost_micros" => 6100,
      "latency_ms" => 9050,
      "verdict" => :fail,
      "escalated" => true
    }
  )
  record_human_verdict(
    db,
    {"task_b3" => "b3", "verdict" => :modified, "at_ms" => 99}
  )
  record_production_outcome(
    db,
    {
      "task_b3" => "b3",
      "survived_days" => 30,
      "rolled_back" => false,
      "incident" => true
    }
  )
  tasks_got = tasks_for(db, "b3")
  assert size(tasks_got) == 1
  assert json_get(first(tasks_got), :task_b3) == "b3"
  assert json_get(first(tasks_got), :intent) == "ship it"
  assert json_get(first(tasks_got), :contract_b3) == "c3"
  assert json_get(first(tasks_got), :created_ms) == 5
  got = attempts_for(db, "b3")
  assert size(got) == 2
  assert json_get(first(got), :verdict) == "pass"
  assert json_get(first(got), :escalated) == false
  assert json_get(retsu::last(got), :escalated) == true
  assert json_get(first(got), :cost_micros) == 900
  assert tasks_for(db, "other") == []
  book = unlines(snapshot(db))
  assert contains?(book, "\"intent\":\"ship it\"")
  assert contains?(book, "\"verdict\":\"modified\"")
  assert contains?(book, "\"incident\":true")
end

test "the snapshot is deterministic and the anchor is a 64-hex BLAKE3", {
  kind: :integration,
  allow: %i[filesystem process]
}
  dir = temp_dir("kakeibo-anchor")
  left = "#{dir}/left.duckdb"
  right = "#{dir}/right.duckdb"
  open(left)
  open(right)
  row = {
    "task_b3" => "same",
    "intent" => "intent",
    "contract_b3" => "contract",
    "created_ms" => 1
  }
  record_task(left, row)
  record_task(right, row)
  assert snapshot(left) == snapshot(right)
  assert anchor_b3(left) == anchor_b3(right)
  assert is_hash_hex(anchor_b3(left))
  empty = "#{dir}/empty.duckdb"
  open(empty)
  assert snapshot(empty) == []
  assert anchor_b3(empty) == hash_message("")
end

test "doc_texts reads one table's rows as JSON text in filing order", {
  kind: :integration,
  allow: %i[filesystem process]
}
  dir = temp_dir("kakeibo-doc-texts")
  db = "#{dir}/ledger.duckdb"
  open(db)
  assert doc_texts(db, "kakeibo_verdicts") == []
  record_human_verdict(db, {task_b3: "a", verdict: :accepted, at_ms: 1})
  record_human_verdict(db, {task_b3: "b", verdict: :rejected, at_ms: 2})
  texts = canonical_texts(texts_of(doc_texts(db, "kakeibo_verdicts")))
  assert texts ==
    [
      "{\"at_ms\":1,\"task_b3\":\"a\",\"verdict\":\"accepted\"}",
      "{\"at_ms\":2,\"task_b3\":\"b\",\"verdict\":\"rejected\"}"
    ]
  assert doc_texts(db, "kakeibo_tasks") == []
  assert raises?(:bad_table, () -> doc_texts(db, "kakeibo"))
end

test "an intent with a quote in it files and returns whole", {
  kind: :integration,
  allow: %i[filesystem process]
}
  dir = temp_dir("kakeibo-quote")
  db = "#{dir}/ledger.duckdb"
  open(db)
  record_task(
    db,
    {
      "task_b3" => "q1",
      "intent" => "ship O'Brien's fix",
      "contract_b3" => "c",
      "created_ms" => 2
    }
  )
  assert json_get(first(tasks_for(db, "q1")), :intent) == "ship O'Brien's fix"
end
