// Run against the generated alternate screen on a disposable roster.
const { chromium } = require("playwright-core")
const assert = require("node:assert/strict")

async function verify() {
  const browser = await chromium.launch({channel: "chrome"})
  try {
    const page = await browser.newPage({viewport: {width: 360, height: 800}})
    page.setDefaultTimeout(5000)
    await page.goto(process.argv[2])
    await page.getByRole("heading", {name: "Watch List"}).waitFor()
    const search = page.getByRole("searchbox", {name: "Find a watch member"})
    const sort = page.getByRole("combobox")
    assert.deepEqual(await sort.locator("option").allTextContents(), [
      "Role ascending", "Role descending", "Hours ascending", "Hours descending",
      "Name ascending", "Name descending", "Department ascending", "Department descending"
    ])
    const checkLayout = async form => {
      assert.deepEqual(await form.locator("legend").allTextContents(), ["Shift", "Person"])
      assert.deepEqual(await form.locator("label").allTextContents(), ["Hours", "Department", "Role", "Name"])
      const sections = form.locator("fieldset")
      const first = await sections.first().boundingBox()
      const second = await sections.last().boundingBox()
      assert.ok(second.y >= first.y + first.height)
      assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    }
    await page.getByText("New member").click()
    const create = page.locator(".member-create")
    await checkLayout(create)
    for (const [key, value] of Object.entries({Hours: "45", Department: "Bridge", Role: "Pilot", Name: "River"})) {
      await create.getByLabel(key, {exact: true}).fill(value)
    }
    await create.getByText("Add member").click()
    const row = page.locator(".crew_member-row").filter({hasText: "River"})
    await row.getByText("Overtime shift").waitFor()
    const values = row.locator(".record-display span")
    assert.deepEqual(await values.allTextContents(), ["Pilot", "45", "River", "Bridge"])
    assert.deepEqual(await row.locator("[data-computed] strong").allTextContents(), ["true", "5"])
    await search.fill("River")
    await page.getByText("No matching crew members.").waitFor()
    await search.fill("Bridge")
    await row.waitFor()
    await page.locator(".crew_member-row").nth(1).waitFor({state: "detached"})
    await row.getByText("Edit").click()
    await checkLayout(row.locator("form"))
    await row.getByLabel("Department").fill("Unassigned")
    await row.getByText("Save").click()
    await row.getByText("Choose a department for overtime.").waitFor()
    await row.getByLabel("Hours").fill("40")
    await row.getByText("Save").click()
    await page.getByText("No matching crew members.").waitFor()
    await page.reload()
    assert.deepEqual(await values.allTextContents(), ["Pilot", "40", "River", "Unassigned"])
    assert.deepEqual(await row.locator("[data-computed] strong").allTextContents(), ["false", "0"])
    await row.getByText("Delete", {exact: true}).click()
    await row.getByText("Confirm delete").click()
    await row.waitFor({state: "detached"})
    console.log("Alternate screen, narrow grouping and independent write order passed")
  } finally {
    await browser.close()
  }
}

verify().catch(error => { console.error(error); process.exitCode = 1 })
