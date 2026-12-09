@moduledoc """
kakeibo (家計簿) — the household account book: what the software factory
writes down about its work, in order, never unwritten.

A task enters with its intent and its acceptance contract; every stage
attempt lands as a row carrying the junction, the model tier, the cost and
the gate's verdict; the human's verdict and the production outcome close the
task. Three label classes, three costs: gate verdicts are free and
immediate, the human verdict is scarce and gold, the production outcome is
delayed and truest. The core is PURE — rows in, rows out — and the store is
a seam the caller owns (kueri for query, khipu for the append shape, gitto
for anchoring; none of them is a dependency of this package).

    size(append([], [task_row("b3", "ship it", "c3", 5)])) #=> 1
"""

use("kyohi", [:refusal])
use("retsu", [:size])

@doc """
task_row: one task of the factory: what was asked (`intent`), the hash of the
acceptance contract it must satisfy (`contract_b3`), and when it entered.

    task_row("b", "ship it", "c", 4).intent #=> "ship it"
"""
record task_row(task_b3, intent, contract_b3, created_ms)

@doc """
attempt_row: one stage attempt on a task: which junction ran, at which tier,
with which model and spec version, what it cost (micro-dollars, tokens each
way), how long it took, the gate's verdict, and whether it escalated.

    a = attempt_row("b", "lint", 1, "m", "1", 10, 20, 31, 40, :fail, true)
    a.escalated #=> true
"""
record attempt_row(
  task_b3,
  junction,
  tier,
  model,
  spec_version,
  tokens_in,
  tokens_out,
  cost_micros,
  latency_ms,
  verdict,
  escalated
)

@doc """
human_verdict: the gold label: what the person decided about the task. The
verdict is one of `kakeibo::verdicts`; `human_verdict_checked` refuses any
other as data.

    human_verdict("b", :rejected, 9).verdict #=> :rejected
"""
record human_verdict(task_b3, verdict, at_ms)

@doc """
production_outcome: the delayed label: how long the landed work survived,
whether it was rolled back, and whether it drew an incident.

    production_outcome("b", 30, true, false).rolled_back #=> true
"""
record production_outcome(task_b3, survived_days, rolled_back, incident)

@doc """
verdicts: the closed set a human verdict may take.

    verdicts #=> %i[accepted rejected modified]
"""
def verdicts()
  %i[accepted rejected modified]
end

@doc """
verdict?: whether `v` is one of `kakeibo::verdicts`.

    verdict?(:modified) #=> true
"""
def verdict?(v)
  v == :accepted or v == :rejected or v == :modified
end

@doc """
by_task: every row of `rows` whose task is `task_b3`, in order. Accepts the
row of any record: they all carry the task as their first field.

    by_task([], "x") #=> []
"""
def by_task(rows, task_b3)
  filter((r) -> r.task_b3 == task_b3, rows)
end

@doc """
human_verdict_checked: the gold label as data or refusals: `[row, refusals]`.
A verdict outside `kakeibo::verdicts` is refused as `:bad_verdict` and the row
is nil; a sound verdict yields the row and no refusals.

    human_verdict_checked("t", :accepted, 1)[1] == [] #=> true
"""
def human_verdict_checked(task_b3, verdict, at_ms)
  if verdict?(verdict)
    [human_verdict(task_b3, verdict, at_ms), []]
  else
    [
      nil,
      [
        refusal(
          :bad_verdict,
          "#{to_s(verdict)} is not one of kakeibo::verdicts"
        )
      ]
    ]
  end
end

@doc """
task_doc: a task row as a query document: string keys, the shape kueri
returns, so a ledger view joins against it without translation.

    task_doc(task_row("b", "i", "c", 4))["contract_b3"] == "c" #=> true
"""
def task_doc(r)
  {
    "task_b3" => r.task_b3,
    "intent" => r.intent,
    "contract_b3" => r.contract_b3,
    "created_ms" => r.created_ms
  }
end

@doc """
attempt_doc: an attempt row as a query document, string keys.

    a = attempt_row("b", "compile", 2, "ergo", "1", 10, 20, 31, 40, :pass, false)
    attempt_doc(a)["cost_micros"] #=> 31
"""
def attempt_doc(r)
  {
    "task_b3" => r.task_b3,
    "junction" => r.junction,
    "tier" => r.tier,
    "model" => r.model,
    "spec_version" => r.spec_version,
    "tokens_in" => r.tokens_in,
    "tokens_out" => r.tokens_out,
    "cost_micros" => r.cost_micros,
    "latency_ms" => r.latency_ms,
    "verdict" => r.verdict,
    "escalated" => r.escalated
  }
end

@doc """
human_verdict_doc: a gold-label row as a query document, string keys.

    human_verdict_doc(human_verdict("b", :accepted, 9))["at_ms"] #=> 9
"""
def human_verdict_doc(r)
  {"task_b3" => r.task_b3, "verdict" => r.verdict, "at_ms" => r.at_ms}
end

@doc """
production_outcome_doc: a delayed-label row as a query document, string keys.

    o = production_outcome("b", 30, false, true)
    production_outcome_doc(o)["survived_days"] #=> 30
"""
def production_outcome_doc(r)
  {
    "task_b3" => r.task_b3,
    "survived_days" => r.survived_days,
    "rolled_back" => r.rolled_back,
    "incident" => r.incident
  }
end

@doc """
docs_of: any ledger row as its query document, by its record; a value that is
no ledger row answers nil, so a mixed list the caller filtered badly shows up
at query time instead of throwing at write time.

    docs_of(human_verdict("b", :accepted, 9))["at_ms"] == 9 #=> true
"""
def docs_of(row)
  if task_row?(row)
    task_doc(row)
  elsif attempt_row?(row)
    attempt_doc(row)
  elsif human_verdict?(row)
    human_verdict_doc(row)
  elsif production_outcome?(row)
    production_outcome_doc(row)
  end
end

@doc """
to_query_rows: every row as its query document, in order; nils (non-rows)
stay visible as nil so the caller can count them rather than lose them.

    to_query_rows([]) #=> []
"""
def to_query_rows(rows)
  map(docs_of, rows)
end

test "the empty ledger answers empty"
  assert by_task([], "x") == []
  assert to_query_rows([]) == []
  assert verdicts == %i[accepted rejected modified]
end

test "records carry their fields and their name"
  t = task_row("b3", "ship it", "c3", 5)
  assert t.task_b3 == "b3"
  assert t.intent == "ship it"
  assert t.contract_b3 == "c3"
  assert t.created_ms == 5
  assert task_row?(t)
  assert task_row?({task_b3: "b3"}) == false
  a = attempt_row("b3", "compile", 2, "ergo", "1", 10, 20, 31, 40, :pass, false)
  assert attempt_row?(a)
  assert a.cost_micros == 31
  assert a.escalated == false
end

test "the builtin append keeps order and by_task selects its own task only"
  t1 = task_row("a", "one", "c1", 1)
  t2 = task_row("b", "two", "c2", 2)
  a1 = attempt_row("a", "compile", 2, "ergo", "1", 10, 20, 31, 40, :pass, false)
  rows = append(append(append([], [t1]), [a1]), [t2])
  assert size(by_task(rows, "a")) == 2
  assert size(by_task(rows, "b")) == 1
  assert by_task(rows, "c") == []
  assert retsu::first(by_task(rows, "a")) == t1
end

test "the human verdict is a closed set, refused as data outside it"
  [row, refusals] = human_verdict_checked("t", :accepted, 1)
  assert row == human_verdict("t", :accepted, 1)
  assert refusals == []
  [bad, found] = human_verdict_checked("t", :maybe, 1)
  assert bad.nil?
  assert found == [[:bad_verdict, "maybe is not one of kakeibo::verdicts"]]
  assert verdict?(:accepted)
  assert verdict?(:rejected)
  assert verdict?(:modified)
  assert verdict?(:maybe) == false
end

test "query documents round-trip the row's facts with string keys"
  t = task_row("b", "i", "c", 4)
  d = task_doc(t)
  assert d["task_b3"] == "b"
  assert d["intent"] == "i"
  assert d["contract_b3"] == "c"
  assert d["created_ms"] == 4
  a = attempt_row("b", "compile", 2, "ergo", "1", 10, 20, 31, 40, :fail, true)
  ad = attempt_doc(a)
  assert ad["junction"] == "compile"
  assert ad["verdict"] == :fail
  assert ad["escalated"] == true
  assert docs_of(a) == ad
  assert docs_of(42).nil?
  assert to_query_rows([t, 42]) == [task_doc(t), nil]
end

test "gold and delayed labels render as query documents with every field"
  v = human_verdict("t", :modified, 7)
  assert human_verdict?(v)
  assert v.verdict == :modified
  vd = human_verdict_doc(v)
  assert vd == {"task_b3" => "t", "verdict" => :modified, "at_ms" => 7}
  assert docs_of(v) == vd
  o = production_outcome("t", 0, true, false)
  assert production_outcome?(o)
  assert o.survived_days == 0
  assert o.rolled_back
  assert o.incident == false
  od = production_outcome_doc(o)
  assert od["task_b3"] == "t"
  assert od["survived_days"] == 0
  assert od["rolled_back"] == true
  assert od["incident"] == false
  assert to_query_rows([v, o]) == [vd, od]
  assert by_task([v, o], "t") == [v, o]
end
