// Called only by verify_shared_roster.rb, against its temporary native database.
const { chromium } = require("playwright-core")
const assert = require("node:assert/strict")

async function verify() {
  const browser = await chromium.launch({channel: "chrome"})
  try {
    const [first, second] = await Promise.all([browser.newPage(), browser.newPage()])
    for (const page of [first, second]) {
      page.setDefaultTimeout(4000)
      await page.goto(process.argv[2])
      await page.locator("#crew_member-4294967297").getByText("Edit").click()
    }
    const department = page => page.getByRole("textbox", {name: "Department", exact: true})
    await department(first).fill("Bridge")
    await department(second).fill("Galley")
    await second.getByRole("button", {name: "Save", exact: true}).click()
    await second.getByText("Changes saved.").waitFor()
    await first.getByRole("button", {name: "Save", exact: true}).click()
    await first.getByText("Crew member changed or was removed.", {exact: false}).waitFor()
    assert.equal(await department(first).inputValue(), "Bridge")
    await first.reload()
    assert.equal(await first.locator("#crew_member-4294967297 .value-department").textContent(), "Galley")
    const target = first.locator("#crew_member-4294967297")
    await target.getByRole("button", {name: "Delete", exact: true}).click()
    await second.locator("#crew_member-4294967297").getByText("Edit").click()
    await department(second).fill("Operations")
    await second.getByRole("button", {name: "Save", exact: true}).click()
    await second.locator("#crew_member-4294967297").getByText("Operations", {exact: true}).waitFor()
    await target.getByText("Confirm delete").click()
    await first.getByText("Reload before deleting.", {exact: false}).waitFor()
    await first.reload()
    assert.equal(await target.locator(".value-department").textContent(), "Operations")
    console.log("Shared update and delete conflicts and 64-bit ID passed")
  } finally {
    await browser.close()
  }
}
verify().catch(error => { console.error(error); process.exitCode = 1 })
