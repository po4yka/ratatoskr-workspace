// Opens the link of the bot in Chromium, signs in with a code from the bot and reads the page.
// usage: node browser.mjs PLAN.json, written by scenario.py. It prints one JSON line for each check.
import { X509Certificate, createHash } from "node:crypto"
import { readFileSync } from "node:fs"
import { createRequire } from "node:module"
import { join } from "node:path"

// `require` honours NODE_PATH, so Playwright can come from any checkout that has it installed.
const { chromium } = createRequire(import.meta.url)("playwright")
const plan = JSON.parse(readFileSync(process.argv[2], "utf8"))
const WAIT = 20_000

const pin = createHash("sha256")
  .update(new X509Certificate(readFileSync(plan.certificate)).publicKey.export({ type: "spki", format: "der" }))
  .digest("base64")

function report(check, passed, seen) {
  process.stdout.write(`${JSON.stringify({ check, passed: Boolean(passed), seen })}\n`)
  return passed
}

const appears = (locator) => locator.first().waitFor({ timeout: WAIT }).then(() => true, () => false)
const flat = (text) => text.replace(/\s+/g, " ").trim()

// The page a person sees, in the form of content.py. Code keeps its line breaks and indentation.
async function missingFrom(main) {
  const text = flat(await main.innerText())
  const items = (await main.locator("li").allInnerTexts()).map(flat)
  const codes = await main.locator("pre").evaluateAll((nodes) => nodes.map((node) => node.textContent.trim()))
  const tables = await main.locator("table").evaluateAll((nodes) =>
    nodes.map((table) => [...table.rows].map((row) => [...row.cells].map((cell) => cell.textContent.trim())))
  )
  const missing = []
  for (const block of plan.blocks) {
    if (block.kind === "list") {
      for (const item of block.items) {
        // The text of an outer item is followed by the text of its inner list.
        if (!items.some((seen) => seen === item.text || seen.startsWith(`${item.text} `))) missing.push({ list_item: item.text })
      }
    } else if (block.kind === "code") {
      if (!codes.some((seen) => seen.includes(block.text))) missing.push({ code: block.text })
    } else if (block.kind === "table") {
      const wanted = JSON.stringify([block.header, ...block.rows])
      if (!tables.some((seen) => JSON.stringify(seen) === wanted)) missing.push({ table: block.header })
    } else if (!text.includes(flat(block.text))) {
      missing.push({ [block.kind]: block.text })
    }
  }
  return missing
}

// The certificate belongs to this run. Chromium accepts this one key and still refuses any other.
const context = await chromium.launchPersistentContext(plan.profile, {
  args: [`--ignore-certificate-errors-spki-list=${pin}`],
  locale: "en-US",
})
try {
  const page = await context.newPage()
  await page.goto(plan.url, { timeout: WAIT })
  const heading = page.getByRole("heading", { name: "Sign in to Ratatoskr" })
  const asked = await appears(heading)
  const early = (await page.locator("body").innerText()).includes(plan.summary)
  report("sign_in_page_comes_first", asked && !early, { sign_in_page: asked, summary_visible_without_a_session: early })

  await page.getByLabel("Sign-in code").fill(plan.code, { timeout: WAIT })
  await page.keyboard.press("Enter")
  const left = await heading.waitFor({ state: "detached", timeout: WAIT }).then(() => true, () => false)
  const session = (await context.cookies()).filter(({ name, httpOnly, secure }) => name === "__Host-ratatoskr-session" && httpOnly && secure)
  report("code_from_the_bot_signs_in", left && session.length === 1, { sign_in_page_left: left, session_cookies: session.length })

  const main = page.getByRole("main")
  const summary = await appears(main.getByText(plan.summary))
  const title = await appears(main.getByRole("heading", { name: plan.title }))
  const text = flat(await main.innerText())
  const points = plan.key_points.filter((point) => !text.includes(point))
  const { pathname } = new URL(page.url())
  report("same_analysis_opens", pathname === plan.path && summary && title && points.length === 0, {
    path: pathname, summary, title, missing_key_points: points, text: text.slice(0, 400),
  })

  // The document can arrive after the analysis.
  const end = Date.now() + WAIT
  let missing = await missingFrom(main)
  while (missing.length > 0 && Date.now() < end) {
    await page.waitForTimeout(500)
    missing = await missingFrom(main)
  }
  report("reader_shows_every_block", missing.length === 0, { blocks: plan.blocks.length, missing })
  // Not before the sign-in is over: the field could still hold the code.
  if (left) await page.screenshot({ path: join(plan.screenshots, "reader.png"), fullPage: true })
} finally {
  await context.close()
}
