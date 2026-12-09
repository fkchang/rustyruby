require "ruby2rust/sqlite"

command = ARGV.fetch(0, "")
url = ARGV.fetch(1, "")
value = ARGV.fetch(2, "")
extra = ARGV.fetch(3, "")

if url.empty?
  abort("usage: contacts COMMAND SQLITE_URL [VALUE] [EXTRA]")
end
if command == "create" || command == "rollback" || command == "update"
  if value.empty? || extra.empty?
    abort("expected a name and email, or an id and email")
  end
end
if command == "find" || command == "update"
  if Integer(value, 10, exception: false).nil?
    abort("expected an integer contact id")
  end
end
if command != "init" && command != "create" && command != "find" && command != "filter" &&
    command != "update" && command != "list" && command != "rollback"
  abort("commands: init, create, find, filter, update, list, rollback")
end

result = Store.run(url) do |db|
  if command == "init"
    db.install_schema.await.value!
    puts "initialized"
  elsif command == "create"
    contact = db.contacts.create(name: value, email: extra, active: true).await.value!
    puts contact.id
  elsif command == "find"
    id = Integer(value, 10, exception: false)
    if id
      contact = db.contacts.find(id).await.value!
      puts contact.name
      puts contact.email
    end
  elsif command == "filter"
    rows = db.contacts.where(name: value).order("id", "asc").to_a.await.value!
    puts rows.length
    index = 0
    while index < rows.length
      puts rows.fetch(index).value!.email
      index = index + 1
    end
  elsif command == "update"
    id = Integer(value, 10, exception: false)
    if id
      contact = db.contacts.find(id).await.value!
      contact.email = extra
      saved = contact.save.await.value!
      puts saved.email
    end
  elsif command == "list"
    rows = db.contacts.order("name", "asc").to_a.await.value!
    index = 0
    while index < rows.length
      contact = rows.fetch(index).value!
      puts contact.name
      index = index + 1
    end
  elsif command == "rollback"
    transaction = db.transaction do |tx|
      tx.contacts.create(name: value, email: extra, active: true).await.value!
      tx.request_rollback("example rollback")
    end.await
    if transaction.error_kind == "rolled_back"
      puts "rolled_back"
    else
      transaction.value!
    end
  end
end
unless result.ok?
  warn result.error_kind
  exit(1)
end
