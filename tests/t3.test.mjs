import { test } from "node:test"
import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { mkdtempSync, mkdirSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"

const script = new URL("../bin/sideboard-t3", import.meta.url).pathname
const ago = minutes => new Date(Date.now() - minutes * 60000 - 5000).toISOString()

function card(threads) {
  const home = mkdtempSync(join(tmpdir(), "sideboard-t3-"))
  if (threads) {
    const quote = value => value === null ? "NULL" : "'" + String(value).replaceAll("'", "''") + "'"
    const sql = [
      "CREATE TABLE orchestration_v2_projection_threads(thread_id, project_id, title, updated_at, archived_at, deleted_at, payload_json);",
      "CREATE TABLE projection_projects(project_id, title);",
      "CREATE TABLE orchestration_v2_projection_runs(thread_id, ordinal, status);",
      "CREATE TABLE orchestration_v2_projection_runtime_requests(thread_id, status);",
      "INSERT INTO projection_projects VALUES ('p', 'webshop');"
    ]
    for (const t of threads) {
      sql.push(`INSERT INTO orchestration_v2_projection_threads VALUES (${[t.id, t.project === undefined ? "p" : t.project, t.title ?? t.id, ago(t.minutes ?? 0), t.archived ? ago(0) : null, null, JSON.stringify(t.payload ?? {})].map(quote)});`)
      ;(t.runs ?? []).forEach((status, i) => sql.push(`INSERT INTO orchestration_v2_projection_runs VALUES (${quote(t.id)}, ${i}, ${quote(status)});`))
      if (t.pending) sql.push(`INSERT INTO orchestration_v2_projection_runtime_requests VALUES (${quote(t.id)}, 'pending');`)
    }
    mkdirSync(join(home, "userdata"))
    execFileSync("sqlite3", [join(home, "userdata/statev2.sqlite")], { input: sql.join("\n") })
  }
  return JSON.parse(execFileSync(script, { env: { ...process.env, T3CODE_HOME: home } }))
}

test("without T3 Code the card is hidden", () => {
  assert.deepEqual(card(null), { hidden: true })
})

test("no threads", () => {
  assert.deepEqual(card([]), { value: "", alert: false, empty: "No open threads", rows: [] })
})

test("what wants you comes first, then newest first", () => {
  const out = card([
    { id: "oldest", runs: ["completed"], minutes: 3000 },
    { id: "old", runs: ["completed"], minutes: 200 },
    { id: "new", runs: ["completed"], minutes: 5 },
    { id: "busy", runs: ["completed", "running"] },
    { id: "queued", runs: ["queued"] },
    { id: "broken", runs: ["failed"] },
    { id: "asks", runs: ["running"], pending: true }
  ])
  assert.equal(out.value, "1 waiting")
  assert.equal(out.alert, true)
  assert.deepEqual(out.rows.map(row => [row.arg, row.detail, row.tone]), [
    ["asks", "webshop · needs you", "warning"],
    ["broken", "webshop · failed", "urgent"],
    ["busy", "webshop · running", "accent"],
    ["queued", "webshop · queued", "muted"],
    ["new", "webshop · 5m", ""],
    ["old", "webshop · 3h", ""],
    ["oldest", "webshop · 2d", ""]
  ])
})

test("settled, snoozed, archived and subagent threads stay out, unless running", () => {
  const settled = { settledAt: ago(1) }
  const out = card([
    { id: "settled", runs: ["completed"], payload: settled },
    { id: "settled-failed", runs: ["failed"], payload: settled },
    { id: "settled-running", runs: ["running"], payload: settled },
    { id: "snoozed", runs: ["completed"], payload: { snoozedUntil: ago(-60) } },
    { id: "awake", runs: ["completed"], payload: { snoozedUntil: ago(60) } },
    { id: "archived", runs: ["running"], archived: true },
    { id: "thread:subagent:1", runs: ["running"] },
    { id: "never-ran" }
  ])
  assert.equal(out.value, "1 running")
  assert.deepEqual(out.rows.map(row => row.arg), ["settled-running", "awake"])
})

test("odd titles, no project, at most eight rows", () => {
  const title = `"quoted" 'it''s' \\ $(id) <b>æøå</b>`
  const out = card([{ id: "odd", title, project: null, runs: ["running"] }, { id: "blank", title: "", runs: ["completed"] },
    ...Array.from({ length: 10 }, (_, i) => ({ id: "t" + i, runs: ["completed"], minutes: 60 + i }))])
  assert.equal(out.rows.length, 8)
  assert.equal(out.rows[0].text, title)
  assert.equal(out.rows[0].detail, "running")
  assert.equal(out.rows[1].text, "Untitled")
})
