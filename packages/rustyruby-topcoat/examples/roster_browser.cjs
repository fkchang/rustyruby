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
    const checkSaved = async () => {
      assert.deepEqual(await grace.locator(".record-display span").allTextContents(), ["Hopper", "Admiral", "21"])
      await search.fill("ADMIRAL")
      await rows.nth(1).waitFor({state: "detached"})
      assert.equal(await rows.count(), 1)
      assert.equal(await rows.first().getAttribute("id"), "crew_member-2")
      await search.fill("Grace")
      await page.getByText("No matching crew members.").waitFor()
      await search.fill("hopper")
      await grace.waitFor()
    }
    if (process.argv[3] === "--reopened") {
      await checkSaved()
    } else {
      assert.deepEqual(await rows.locator(".record-display span").allTextContents(),
        ["Ada", "Engineer", "12", "Grace", "Captain", "2", "Matz", "Designer", "7"])
      await search.fill("engineer")
      await grace.waitFor({state: "detached"})
      assert.equal(await rows.count(), 1)
      await search.fill("")
      await grace.waitFor()
      for (const [direction, hours] of [["asc", ["2", "7", "12"]], ["desc", ["12", "7", "2"]]]) {
        await sort.selectOption("hours_" + direction)
        await rows.first().getByText(hours[0], {exact: true}).waitFor()
        assert.deepEqual(await rows.locator(".value-hours").allTextContents(), hours)
      }
      const field = name => grace.getByLabel(name, {exact: true})
      const edit = grace.getByRole("button", {name: "Edit"})
      const save = grace.getByRole("button", {name: "Save"})
      await edit.click()
      await field("Name").fill("Discard")
      await grace.getByText("Cancel").click()
      await edit.click()
      assert.equal(await field("Name").inputValue(), "Grace")
      for (const [name, role, hours, message] of [
        [" ", "Admiral", "21", "Name is required."],
        ["Hopper", " ", "21", "Role is required."],
        ["Hopper", "Admiral", "-1", "Hours must be a nonnegative whole number."]
      ]) {
        await field("Name").fill(name)
        await field("Role").fill(role)
        await field("Hours").fill(hours)
        await save.click()
        await grace.getByText(message).waitFor()
        assert.deepEqual(await Promise.all(["Name", "Role", "Hours"].map(k => field(k).inputValue())), [name, role, hours])
      }
      await field("Name").fill(" Hopper ")
      await field("Role").fill(" Admiral ")
      await field("Hours").fill(" 21 ")
      await save.click()
      await rows.first().getByText("Hopper").waitFor()
      assert.equal(await sort.inputValue(), "hours_desc")
      assert.deepEqual(await rows.locator(".value-hours").allTextContents(), ["21", "12", "7"])
      await checkSaved()
    }
    assert.deepEqual(errors, [])
    console.log("Crew roster passed", process.argv[3] || "edit flow")
  } finally {
    await browser.close()
  }
}
verify().catch(error => { console.error(error); process.exitCode = 1 })
