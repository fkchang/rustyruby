const { chromium } = require("playwright-core")
const assert = require("node:assert/strict")

async function verifyPagination(page, books, search, editBook) {
  const pager = page.getByRole("navigation", { name: "books pages" })
  const previous = pager.getByRole("button", { name: "Previous" })
  const next = pager.getByRole("button", { name: "Next" })
  const prefix = "Series " + Date.now()
  const titles = ["C", "A", "B"].map(suffix => prefix + " " + suffix)
  const expectPage = async (current, pages, expected) => {
    await pager.getByText(`Page ${current} of ${pages}`, { exact: true }).waitFor()
    assert.equal(await previous.isDisabled(), current === 1)
    assert.equal(await next.isDisabled(), current === pages)
    assert.deepEqual(await books.locator("strong").allTextContents(), expected)
    assert.equal(await search.inputValue(), prefix)
  }

  await search.fill(prefix)
  await page.getByText("No matching books.").waitFor()
  await expectPage(1, 1, [])
  for (const title of titles) {
    await page.getByRole("textbox", {name: "Add a Le Guin title"}).fill(title)
    await page.getByRole("button", {name: "Add book"}).click()
    await page.locator("#catalog").getByText(title, {exact: true}).waitFor()
  }
  await expectPage(1, 2, titles.slice(0, 2))
  await next.click()
  await expectPage(2, 2, titles.slice(2))
  await previous.click()
  await expectPage(1, 2, titles.slice(0, 2))
  await next.click()
  await expectPage(2, 2, titles.slice(2))

  // A new query starts on the first page even when it has multiple pages.
  await search.fill(prefix.toLowerCase())
  await books.getByText(titles[0], {exact: true}).waitFor()
  await pager.getByText("Page 1 of 2").waitFor()
  await search.fill(prefix)
  await expectPage(1, 2, titles.slice(0, 2))
  await next.click()
  await expectPage(2, 2, titles.slice(2))

  // Edit the sole result on the last page so it stops matching.
  await editBook(titles[2])
  await page.getByRole("textbox", {name: "Book title"}).fill("Renamed " + Date.now())
  await page.getByRole("button", {name: "Save"}).click()
  await expectPage(1, 1, titles.slice(0, 2))
  await search.fill("")
  await books.getByText(titles[0], {exact: true}).waitFor()
  await next.click()
  await pager.getByText("Page 2 of", {exact: false}).waitFor()
  await search.fill(prefix)
  await books.getByText(titles[0], {exact: true}).waitFor()
  await expectPage(1, 1, titles.slice(0, 2))
}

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
    const bookTitle = page.getByRole("textbox", { name: "Book title" })
    const catalogBook = name => catalog.locator("li").filter({ has: page.getByText(name, { exact: true }) })
    const editBook = async name => {
      await catalogBook(name).getByRole("button", { name: "Edit" }).click()
      await bookTitle.waitFor()
      assert.equal(await bookTitle.inputValue(), name)
    }
    await verifyPagination(page, books, search, editBook)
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
    await editBook(title)
    await bookTitle.fill("Canceled draft")
    await page.getByRole("button", { name: "Cancel" }).click()
    await catalogBook(title).waitFor()
    assert.equal(await bookTitle.count(), 0)

    await editBook(title)
    await bookTitle.fill("   ")
    await page.getByRole("button", { name: "Save" }).click()
    await page.getByText("Enter a book title.").waitFor()
    assert.equal(await bookTitle.inputValue(), "   ")
    await bookTitle.fill("x".repeat(121))
    await page.getByRole("button", { name: "Save" }).click()
    await page.getByText("Use 120 characters or fewer.").waitFor()
    assert.equal(await bookTitle.inputValue(), "x".repeat(121))

    const renamed = `A Wizard of Earthsea ${Date.now()}`
    await bookTitle.fill(renamed)
    await page.getByRole("button", { name: "Save" }).click()
    await catalogBook(renamed).waitFor()
    assert.equal(await catalogBook(title).count(), 0)
    await page.getByText("No matching books.").waitFor()
    await search.fill(renamed)
    await books.getByText(renamed).waitFor()
    await books.getByRole("button", {name: "Mark read"}).click()
    await page.getByText("No matching books.").waitFor()
    await editBook(renamed)
    const readRenamed = `The Earthsea Cycle ${Date.now()}`
    await bookTitle.fill(readRenamed)
    await page.getByRole("button", { name: "Save" }).click()
    await catalogBook(readRenamed).waitFor()
    await search.fill(readRenamed)
    await page.getByText("No matching books.").waitFor()
    await page.reload()
    await catalogBook(readRenamed).waitFor()
    assert.equal(await catalogBook(renamed).count(), 0)
    assert.equal(await books.getByText(readRenamed).count(), 0)
    assert.deepEqual(errors, [])
    console.log("Library pagination, search, create, edit, validation and mark read passed")
  } finally {
    await browser.close()
  }
}

verify().catch(error => { console.error(error); process.exitCode = 1 })
