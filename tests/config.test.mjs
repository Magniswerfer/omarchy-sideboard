import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { readFileSync } from "node:fs"
import test from "node:test"

const source = readFileSync(new URL("../Config.js", import.meta.url), "utf8").replace(".pragma library", "")
const names = ["parse", "peekOf", "engineConfig", "toLua", "card", "clock", "pickPlayer", "shellPath"]
const Config = new Function(`${source}\nreturn { ${names.join(", ")} }`)()

const widgets = (...list) => Config.parse(JSON.stringify({ widgets: list }))
const run = (command, input) => execFileSync(command, ["-"], { input, encoding: "utf8" })

test("the example config has no problems", () => {
  const parsed = Config.parse(readFileSync(new URL("../examples/config.json", import.meta.url), "utf8"))
  assert.deepEqual(parsed.errors, [])
  assert.ok(parsed.config.widgets.length > 0)
})

test("broken JSON is reported, not thrown", () => {
  const parsed = Config.parse("{ nope")
  assert.equal(parsed.ok, false)
  assert.match(parsed.errors[0], /not valid JSON/)
})

test("one bad widget does not take the others with it", () => {
  const parsed = widgets({ id: "Bad Id", url: "https://a.b" }, { id: "good", url: "https://a.b" })
  assert.deepEqual(parsed.config.widgets.map(w => w.id), ["good"])
  assert.equal(parsed.errors.length, 1)
})

test("mistakes are named", () => {
  const cases = [
    [{ id: "a" }, /needs something to show/],
    [{ id: "a", url: "x.com" }, /full http or https/],
    [{ id: "a", url: "https://x.com", terminal: "btop" }, /only one of/],
    [{ id: "a", app: "spotify" }, /needs match/],
    [{ id: "a", command: "date", qml: "a.qml" }, /not both/],
    [{ id: "a", command: "date", intervall: 5 }, /unknown setting intervall/],
    [{ id: "a", command: "date", interval: 0 }, /interval must be/],
  ]
  for (const [widget, message] of cases) assert.match(widgets(widget).errors.join("\n"), message)
  assert.match(widgets({ id: "a", command: "x" }, { id: "a", command: "y" }).errors[0], /same id/)
})

test("a disabled widget is left out", () => {
  const parsed = widgets({ id: "a", command: "date", enabled: false })
  assert.deepEqual([parsed.config.widgets, parsed.errors], [[], []])
})

test("a web app is matched by its host only", () => {
  const { match, command } = Config.peekOf(widgets({ id: "x", url: "https://x.com/home?a='b" }).config.widgets[0])
  const regex = new RegExp(match)
  assert.ok(regex.test("chrome-x.com__home-Default"))
  assert.ok(!regex.test("chrome-xxcom__-Default"))
  assert.ok(!regex.test("chrome-notx.com__-Default"))
  assert.equal(run("bash", `omarchy-launch-webapp() { printf %s "$1"; }; ${command}`), "https://x.com/home?a='b")
})

test("terminal commands and folders reach the shell intact", () => {
  const widget = widgets({ id: "t", title: "It's", terminal: `echo "a b" 'c'`, cwd: "~" }).config.widgets[0]
  const { command, match } = Config.peekOf(widget)
  const out = run("bash", `HOME=/; omarchy-launch-tui() { pwd; printf '%s\\n' "$@"; }; ${command}`)
  assert.deepEqual(out.trim().split("\n"), ["/", "--app-id=org.omarchy.sideboard.t", "--title=It's", "bash", "-c", `echo "a b" 'c'`])
  assert.ok(new RegExp(match).test("org.omarchy.sideboard.t"))
})

test("Lua strings cannot be broken out of", t => {
  try { execFileSync("lua", ["-v"]) } catch { return t.skip("lua is not installed") }
  const nasty = `"] = os.exit(1) --\\ \n\0 ]] é 9`
  const out = run("lua", `local v = ${Config.toLua({ [nasty]: [nasty, 5, true] })}; io.write(v[next(v)][1])`)
  assert.equal(out, nasty)
})

test("cards read JSON and plain text, and stay bounded", () => {
  assert.deepEqual(Config.card("one\ntwo").rows.map(r => r.text), ["one", "two"])
  assert.deepEqual(Config.card("").rows, [])
  assert.equal(Config.card("{ not json").rows[0].text, "{ not json")
  const card = Config.card(JSON.stringify({ value: 3, alert: true, rows: [{ text: "a\nb", tone: "pink", arg: "1" }, "plain"] }))
  assert.equal(card.value, "3")
  assert.deepEqual(card.rows[0], { text: "a b", detail: "", tone: "", arg: "1" })
  assert.equal(card.rows[1].text, "plain")
  assert.equal(Config.card("x\n".repeat(500)).rows.length, 40)
  assert.equal(Config.card("x".repeat(5000)).rows[0].text.length, 300)
})

test("widgets that show something open on a click, launchers on hover", () => {
  const parsed = widgets(
    { id: "launcher", url: "https://a.b" },
    { id: "card", url: "https://a.b", command: "true" },
    { id: "music", app: "spotify", match: "spotify", player: "Spotify" },
    { id: "asked", url: "https://a.b", command: "true", openOn: "hover" },
    { id: "playing", player: "any" }
  )
  assert.deepEqual(parsed.errors, [])
  assert.deepEqual(parsed.config.widgets.map(w => [w.openOn, w.player]),
    [["hover", ""], ["click", ""], ["click", "spotify"], ["hover", ""], ["click", "any"]])
})

test("a card can say what its player would resume", () => {
  const resume = value => Config.card(JSON.stringify({ resume: value })).resume
  assert.deepEqual(resume({ text: "An\nepisode", detail: "Feed", position: 61.5, length: 3600, arg: "7" }),
    { text: "An episode", detail: "Feed", position: 61.5, length: 3600, arg: "7" })
  assert.deepEqual(resume({ text: "Bare", position: -4, length: "long", arg: 7 }),
    { text: "Bare", detail: "", position: 0, length: 0, arg: "" })
  for (const nothing of [null, undefined, "text", [], {}, { arg: "7" }]) assert.equal(resume(nothing), null)
})

test("times read as a clock", () => {
  assert.deepEqual([0, 9, 75, 3675, 36000, -5, NaN].map(Config.clock), ["0:00", "0:09", "1:15", "1:01:15", "10:00:00", "0:00", "0:00"])
})

test("a player is found by name, and one that plays goes first", () => {
  const at = (dbusName, isPlaying = false, extra = {}) => ({ dbusName: "org.mpris.MediaPlayer2." + dbusName, isPlaying, ...extra })
  const hedgehog = at("hedgehog.instance12")
  const browser = at("chromium.instance3", true)
  const proxy = at("playerctld", true)
  const named = at("x1", false, { desktopEntry: "Spotify" })
  const all = [proxy, hedgehog, browser, named]
  assert.equal(Config.pickPlayer(all, "hedgehog"), hedgehog)
  assert.equal(Config.pickPlayer(all, "spotify"), named)
  assert.equal(Config.pickPlayer(all, "any"), browser)
  assert.equal(Config.pickPlayer([hedgehog], "any"), hedgehog)
  assert.equal(Config.pickPlayer(all, "vlc"), null)
  assert.equal(Config.pickPlayer(all, ""), null)
})
