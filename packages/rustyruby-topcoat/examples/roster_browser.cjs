const { chromium } = require("playwright-core")
const assert = require("node:assert/strict")

async function verify() {
  const browser = await chromium.launch({ channel: "chrome" })
  try {
    const page = await browser.newPage()
    const errors = []
    page.on("pageerror", error => errors.push(error.message))
    page.setDefaultTimeout(4000)
    await page.goto(process.argv[2] || "http://127.0.0.1:38748")
    const rows = page.locator(".crew_member-row")
    const grace = page.locator("#crew_member-2")
    const search = page.getByRole("searchbox")
    const sort = page.getByRole("combobox")
    const checkOvertime = async (row, extra, flag) => {
      assert.equal(await row.locator('[data-computed="overtime_hours"] strong').innerText(), extra)
      assert.equal(await row.locator('[data-computed="overtime"] strong').innerText(), flag)
      assert.equal(await row.locator("[data-computed] input").count(), 0)
      assert.equal(await row.getByText("Overtime shift", {exact: true}).isVisible(), flag === "true")
    }
    const checkSaved = async () => {
      await checkOvertime(grace, "7", "true")
      assert.deepEqual(await grace.locator(".record-display span").allTextContents(), ["Hopper", "Admiral", "Navigation", "47"])
      await search.fill("NAVIGATION")
      await rows.nth(1).waitFor({state: "detached"})
      assert.equal(await rows.count(), 1)
      assert.equal(await rows.first().getAttribute("id"), "crew_member-2")
      await search.fill("Operations")
      await page.getByText("No matching crew members.").waitFor()
      await search.fill("hopper")
      await grace.waitFor()
    }
    if (process.argv[3] === "--reopened") {
      await checkSaved()
    } else {
      assert.deepEqual(await rows.locator(".record-display span").allTextContents(),
        ["Ada", "Engineer", "Engineering", "12", "Grace", "Captain", "Operations", "2", "Matz", "Designer", "Design", "7"])
      await checkOvertime(grace, "0", "false")
      await page.getByRole("heading", {name: "Crew Roster"}).waitFor()
      await page.getByRole("searchbox", {name: "Search crew"}).waitFor()
      await sort.selectOption("department_asc")
      await rows.first().locator(".value-name").getByText("Matz").waitFor()
      assert.deepEqual(await rows.locator(".value-department").allTextContents(), ["Design", "Engineering", "Operations"])
      await sort.selectOption("department_desc")
      await rows.first().locator(".value-name").getByText("Grace").waitFor()
      await search.fill("operation")
      await rows.nth(1).waitFor({state: "detached"})
      assert.equal(await rows.first().getAttribute("id"), "crew_member-2")
      await search.fill("engineer")
      await grace.waitFor({state: "detached"})
      assert.equal(await rows.count(), 1)
      await search.fill("")
      await grace.waitFor()
      for (const [direction, hours] of [["asc", ["2", "7", "12"]], ["desc", ["12", "7", "2"]]]) {
        await sort.selectOption("hours_" + direction)
        await rows.first().getByText(hours[0], {exact: true}).waitFor()
        await rows.nth(1).getByText(hours[1], {exact: true}).waitFor()
        assert.deepEqual(await rows.locator(".value-hours").allTextContents(), hours)
      }
      const field = name => grace.getByLabel(name, {exact: true})
      const edit = grace.getByRole("button", {name: "Edit"})
      const save = grace.getByRole("button", {name: "Save"})
      await edit.click()
      assert.deepEqual(await grace.locator("legend").allTextContents(), ["Identity", "Assignment"])
      assert.deepEqual(await grace.locator("fieldset").first().locator("label").allTextContents(), ["Name", "Role"])
      assert.deepEqual(await grace.locator("fieldset").last().locator("label").allTextContents(), ["Department", "Hours"])
      await field("Name").fill("Discard")
      await grace.getByRole("button", {name: "Cancel"}).click()
      await edit.click()
      assert.equal(await field("Name").inputValue(), "Grace")
      for (const [name, role, department, hours, message] of [
        [" ", "Admiral", "Navigation", "21", "Name is required."],
        ["Hopper", " ", "Navigation", "21", "Role is required."],
        ["Hopper", "Admiral", " ", "21", "Department is required."],
        ["Hopper", "Admiral", "Navigation", "-1", "Hours must be a nonnegative whole number."]
      ]) {
        await field("Name").fill(name)
        await field("Role").fill(role)
        await field("Department").fill(department)
        await field("Hours").fill(hours)
        await save.click()
        await grace.getByText(message).waitFor()
        assert.deepEqual(await Promise.all(["Name", "Role", "Department", "Hours"].map(k => field(k).inputValue())), [name, role, department, hours])
      }
      assert.equal(await grace.locator("form input").count(), 4)
      for (const [hours, extra, flag] of [["40", "0", "false"], ["41", "1", "true"]]) {
        await field("Hours").fill(hours)
        await save.click()
        await grace.getByText(hours, {exact: true}).waitFor()
        await checkOvertime(grace, extra, flag)
        await edit.click()
      }
      await field("Name").fill(" Hopper ")
      await field("Role").fill(" Admiral ")
      await field("Department").fill(" Navigation ")
      await field("Hours").fill(" 47 ")
      await save.click()
      await rows.first().getByText("47", {exact: true}).waitFor()
      assert.equal(await sort.inputValue(), "hours_desc")
      assert.deepEqual(await rows.locator(".value-hours").allTextContents(), ["47", "12", "7"])
      await checkSaved()
      await page.reload()
      await checkSaved()
    }
    assert.deepEqual(errors, [])
    console.log("Crew roster passed", process.argv[3] || "edit flow")
  } finally {
    await browser.close()
  }
}
verify().catch(error => { console.error(error); process.exitCode = 1 })
