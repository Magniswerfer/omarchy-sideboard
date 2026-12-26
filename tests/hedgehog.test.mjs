import { test } from "node:test"
import assert from "node:assert/strict"
import { execFileSync, spawnSync } from "node:child_process"
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"

const script = new URL("../bin/sideboard-hedgehog", import.meta.url).pathname
const MINUTE = 60e9 // hedgehog counts in nanoseconds
const daysAgo = days => new Date(Date.now() - days * 86400000).toISOString().replace("T", " ").replace(/\..*/, "+00:00")

function card({ feeds = ["Morning Show"], episodes, playing }) {
  const home = mkdtempSync(join(tmpdir(), "sideboard-hedgehog-"))
  if (episodes) {
    const quote = value => value === null ? "NULL" : typeof value === "number" ? value : "'" + value.replaceAll("'", "''") + "'"
    mkdirSync(join(home, "hedgehog"))
    execFileSync("sqlite3", [join(home, "hedgehog/episodes")], { input: [
      "CREATE TABLE feeds(id INTEGER PRIMARY KEY, title TEXT, title_override TEXT, enabled INTEGER DEFAULT 1);",
      "CREATE TABLE episodes(id INTEGER PRIMARY KEY, feed_id INTEGER, title TEXT, duration INTEGER, publication_date TEXT, status INTEGER DEFAULT 0, position INTEGER DEFAULT 0, hidden INTEGER DEFAULT 0);",
      ...feeds.map((title, i) => `INSERT INTO feeds(id, title) VALUES (${i + 1}, ${quote(title)});`),
      ...episodes.map(e => `INSERT INTO episodes VALUES (${[e.id, e.feed ?? 1, e.title ?? "Episode " + e.id, e.minutes === null ? null : (e.minutes ?? 50) * MINUTE, daysAgo(e.days ?? 100), e.status ?? 0, (e.at ?? 0) * MINUTE, e.hidden ?? 0].map(quote)});`)
    ].join("\n") })
    if (playing !== undefined) writeFileSync(join(home, "hedgehog/playing_episode"), playing + "\n")
  }
  return JSON.parse(execFileSync(script, { env: { ...process.env, XDG_DATA_HOME: home } }))
}

test("without hedgehog the card is hidden", () => {
  assert.deepEqual(card({}), { hidden: true })
})

test("an empty library", () => {
  assert.deepEqual(card({ episodes: [] }), { value: "", empty: "No episodes left", resume: null, rows: [] })
})

test("what was playing is resumed, then what was begun, then the newest", () => {
  const out = card({ playing: 5, episodes: [
    { id: 1, days: 1 }, { id: 2, days: 3, minutes: 100 }, { id: 3, days: 30, status: 2 }, { id: 4, days: 40, hidden: 1 },
    { id: 5, days: 50, status: 3, at: 10.5, minutes: 90 }, { id: 6, days: 60, status: 3, at: 8 }, { id: 7, days: 70, minutes: null }
  ] })
  assert.equal(out.value, "2 new")
  assert.deepEqual(out.resume, { text: "Episode 5", detail: "Morning Show", position: 630, length: 5400, arg: "5" })
  assert.deepEqual(out.rows, [
    { text: "Episode 6", detail: "42m left", tone: "accent", arg: "6" },
    { text: "Episode 1", detail: "50m", tone: "", arg: "1" },
    { text: "Episode 2", detail: "1h 40m", tone: "", arg: "2" },
    { text: "Episode 7", detail: "", tone: "", arg: "7" }
  ])
})

test("with nothing left open the next episode is offered", () => {
  for (const playing of [undefined, "", "gone", 3]) {
    const out = card({ playing, episodes: [{ id: 1, days: 9 }, { id: 2, days: 8 }, { id: 3, days: 1, status: 2 }] })
    assert.equal(out.resume.arg, "2")
    assert.deepEqual(out.rows.map(row => row.arg), ["1"])
  }
})

test("the feed is named once there are several, and six episodes are enough", () => {
  const out = card({ feeds: ["Morning Show", "It's \"Quoted\""], episodes: Array.from({ length: 20 }, (_, i) => ({ id: i + 1, days: i + 10, feed: 1 + i % 2 })) })
  assert.equal(out.resume.arg, "1")
  assert.deepEqual(out.rows.map(row => row.arg), ["2", "3", "4", "5", "6"])
  assert.equal(out.rows[0].detail, "50m · It's \"Quoted\"")
})

test("only an episode's id can be played", () => {
  for (const args of [["play", "1; true"], ["play", "x"], ["play"], ["other"]]) {
    assert.notEqual(spawnSync(script, args, { env: { ...process.env, SIDEBOARD_WIDGET: "podcasts", XDG_DATA_HOME: "/nonexistent" } }).status, 0)
  }
})
