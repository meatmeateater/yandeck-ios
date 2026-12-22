import test from "node:test"
import assert from "node:assert/strict"
import { handle } from "./functions/example/index.ts"

const config = { base: "https://local.invalid", publishable: "public", secret: "sb_secret_fake", groq: "test" }
const input = { term: "invoice", language: "zh-Hant" }
const answer = { sentence: "Please attach the invoice.", hint: "請附上發票。" }

async function run({ body = input, auth = true, status = 200, allowed = true, model = answer, provider = 200 } = {}) {
  const calls = []
  const headers = { "Content-Type": "application/json" }
  if (auth) headers.Authorization = "Bearer sample"
  const request = new Request(config.base, { method: "POST", headers, body: JSON.stringify(body) })
  const response = await handle(request, config, async (url, options) => {
    calls.push({ url, ...options })
    if (url.endsWith("/user")) return Response.json({ id: "uid", email_confirmed_at: "now" }, { status })
    if (url.endsWith("/reserve_example")) return Response.json(allowed)
    return Response.json({ choices: [{ message: { content: JSON.stringify(model) } }] }, { status: provider })
  })
  return { response, calls }
}

test("no credentials or invalid session never reaches quota or model", async () => {
  for (const opts of [{auth: false}, {status: 401}]) {
    const { response, calls } = await run(opts)
    assert.equal(response.status, 401)
    assert.ok(calls.length < 2)
  }
})
test("no extra fields or oversized text", async () => {
  for (const body of [{ ...input, notes: "private" }, { ...input, term: "a".repeat(81) }, { ...input, meaning: 4 }]) {
    const { response, calls } = await run({ body })
    assert.equal(response.status, 400)
    assert.equal(calls.length, 0)
  }
})
test("quota exhausted before model call", async () => {
  const { response, calls } = await run({ allowed: false })
  assert.equal(response.status, 429)
  assert.equal(calls.length, 2)
})
test("server derives user id and passes only vocabulary fields to provider", async () => {
  const { response, calls } = await run()
  assert.deepEqual(await response.json(), answer)
  assert.equal(response.headers.get("cache-control"), "no-store")
  assert.deepEqual(JSON.parse(calls[1].body), { account_id: "uid" })
  assert.equal(calls[1].headers.apikey, config.secret)
  assert.deepEqual(JSON.parse(JSON.parse(calls[2].body).messages[1].content), {term: "invoice"})
  assert.equal(calls[2].headers.Authorization, "Bearer test")
})
test("English hints and opt-in meaning", async () => {
  const { calls } = await run({body: {...input, language: "en", meaning: "bill"}})
  const chat = JSON.parse(calls[2].body)
  assert.match(chat.messages[0].content, /English explanation/)
  assert.deepEqual(JSON.parse(chat.messages[1].content), {term:"invoice", meaning:"bill"})
})
test("reject malformed output and propagate provider limit", async () => {
  for (const model of [{}, {sentence: "Wrong word", hint: "wrong"}, null]) {
    assert.equal((await run({ model })).response.status, 502)
  }
  assert.equal((await run({ provider: 429 })).response.status, 429)
})
