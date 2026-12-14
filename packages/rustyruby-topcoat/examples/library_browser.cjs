const { chromium } = require("playwright-core")
const assert = require("node:assert/strict")

async function verify() {
  const browser = await chromium.launch({ channel: "chrome" })
  try {
    const page = await browser.newPage()
    const errors = []
    page.on("pageerror", error => errors.push(error.message))
    page.setDefaultTimeout(4000)
    await page.goto(process.argv[2] || "http://127.0.0.1:38727")
    const books = page.locator("#books .book-row")
    const catalog = page.locator(".author-row").filter({ hasText: "Ursula" })
    const search = page.getByRole("searchbox")
    await search.fill("kind")
    await books.getByText("Ursula K. Le Guin").first().waitFor({state: "hidden"})
    assert.equal(await books.count(), 1)
    assert.equal(await books.locator("span").innerText(), "Octavia E. Butler")
    const title = "Earthsea " + Date.now()
    await search.fill(title)
    await page.getByText("No matching books.").waitFor()
    await page.getByRole("textbox").fill(title)
    await page.getByRole("button", {name: "Add book"}).click()
    await catalog.getByText(title).waitFor()
    assert.equal(await books.locator("span").textContent(), "Ursula K. Le Guin")
    await books.getByRole("button", {name: "Mark read"}).click()
    await page.getByText("No matching books.").waitFor()
    await page.reload()
    await catalog.getByText(title).waitFor()
    assert.equal(await books.getByText(title).count(), 0)
    assert.deepEqual(errors, [])
    console.log("Library search, associations, create and mark read passed")
  } finally {
    await browser.close()
  }
}

verify().catch(error => { console.error(error); process.exitCode = 1 })
