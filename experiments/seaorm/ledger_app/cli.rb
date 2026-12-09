require "ledger/database"

command = ARGV.fetch(0, "")
url = ARGV.fetch(1, "")
code = ARGV.fetch(2, "")

result = Store.run(url) do |db|
  if command == "init"
    puts db.install_schema.await.error_kind
  elsif command == "create"
    outcome = db.entries.create(code: code, points: 7, done: false).await
    if outcome.ok?
      row = outcome.value!
      puts row.entry_key
    else
      puts outcome.error_kind
    end
  elsif command == "query"
    outcome = db.entries.where(points: 7, done: false).order("code", "asc").limit(1).to_a.await
    if outcome.ok?
      rows = outcome.value!
      puts rows.length
      if rows.length > 0
        puts rows.first.value!.code
      end
    else
      puts outcome.error_kind
    end
  end
end
puts result.error_kind unless result.ok?
