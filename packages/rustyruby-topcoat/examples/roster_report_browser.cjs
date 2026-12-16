// Run only on a disposable seeded roster. This changes hours and creates/deletes members.
const {chromium} = require("playwright-core")
const assert = require("node:assert/strict")

async function verify() {
  const browser = await chromium.launch({channel: "chrome"})
  try {
    const page = await browser.newPage({viewport: {width: 360, height: 800}})
    const errors = []
    page.on("pageerror", e => errors.push(e.message))
    page.setDefaultTimeout(6000)
    await page.goto(process.argv[2])
    const search = page.getByRole("searchbox")
    const sort = page.getByRole("combobox")
    const group = page.getByRole("checkbox", {name: "Group by Department"})
    const mode = name => page.getByRole("radio", {name, exact: true})
    const report = page.locator(".report-lines")
    const rows = page.locator(".crew_member-row")
    const grace = page.locator("#crew_member-2")
    const check = async (names, hours, overtime) => {
      await report.getByText(`Total · Members ${names.length} · Hours ${hours} · Overtime hours ${overtime}`, {exact: true}).waitFor()
      assert.deepEqual(await rows.locator(".value-name").allTextContents(), names)
      assert.equal(await page.locator(".roster-report input[type=radio]:checked").count(), 1)
      assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    }
    async function setHours(hours) {
      await grace.getByRole("button", {name: "Edit"}).click()
      await grace.getByLabel("Hours", {exact: true}).fill(String(hours))
      await grace.getByRole("button", {name: "Save", exact: true}).click()
    }
    await page.getByRole("heading", {name: "Shift report"}).waitFor()
    assert.ok(await mode("All").isChecked())
    await check(["Ada", "Grace", "Matz"], 21, 0)
    await mode("Overtime").check()
    await check([], 0, 0)
    await mode("Regular").check()
    await check(["Ada", "Grace", "Matz"], 21, 0)
    await setHours(45)
    await check(["Ada", "Matz"], 19, 0)
    await mode("All").check()
    await check(["Ada", "Grace", "Matz"], 64, 5)
    await group.check()
    await report.getByText(/Operations/).waitFor()
    const lines = await report.locator("p").allTextContents()
    assert.equal(lines.length, 4)
    for (const [index, department] of ["Design", "Engineering", "Operations"].entries()) {
      assert.ok(lines[index + 1].includes(department))
    }
    assert.match(lines[3], /Members 1 · Hours 45 · Overtime hours 5/)
    await sort.selectOption("hours_desc")
    await rows.first().getByText("Grace", {exact: true}).first().waitFor()
    await check(["Grace", "Ada", "Matz"], 64, 5)
    await mode("Overtime").check()
    await check(["Grace"], 45, 5)
    assert.equal(await report.locator("p").count(), 2)
    await search.fill("engineering")
    await check([], 0, 0)
    assert.equal(await report.locator("p").count(), 1)
    await search.fill("operations")
    await check(["Grace"], 45, 5)
    await setHours(2)
    await check([], 0, 0)
    assert.ok(await group.isChecked())
    assert.equal(await sort.inputValue(), "hours_desc")
    await search.fill("")
    const form = page.locator(".member-create")
    for (const name of ["Test One", "Test Two"]) {
      await page.getByText("New member").click()
      for (const [key, value] of Object.entries({Name: name, Role: "Pilot", Department: "Test", Hours: "9223372036854775807"})) {
        await form.getByLabel(key, {exact: true}).fill(value)
      }
      await form.getByText("Add member").click()
      await rows.locator(".value-name").getByText(name, {exact: true}).waitFor()
    }
    await check(["Test One", "Test Two"], "18446744073709551614", "18446744073709551534")
    assert.equal(await report.locator("p").count(), 2)
    assert.match(await report.locator("p").last().textContent(), /Test · Members 2 · Hours 18446744073709551614 · Overtime hours 18446744073709551534/)
    for (const name of ["Test One", "Test Two"]) {
      const row = rows.filter({hasText: name})
      await row.getByRole("button", {name: "Delete", exact: true}).click()
      await row.getByText("Confirm delete").click()
      await row.waitFor({state: "detached"})
    }
    await check([], 0, 0)
    await group.uncheck()
    await mode("All").check()
    await check(["Ada", "Matz", "Grace"], 21, 0)
    assert.equal(await report.locator("p").count(), 1)
    assert.deepEqual(errors, [])
    console.log("Shift filters, grouping, search, sort, CRUD, overflow and narrow layout passed")
  } finally {
    await browser.close()
  }
}

verify().catch(error => { console.error(error); process.exitCode = 1 })
