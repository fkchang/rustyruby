to barequire "example/database"

def nested_run(url)
  outcome = Store.run(url) do |inner|
    puts "unexpected nested body"
  end
  outcome.error_kind
end

def traced_filter(name)
  puts "receiver"
  name
end

def traced_active
  puts "active"
  true
end

def traced_name(name)
  puts "name"
  name
end

command = ARGV.fetch(0, "")
url = ARGV.fetch(1, "")
name = ARGV.fetch(2, "")
other = ARGV.fetch(3, "")

result = Store.run(url) do |db|
  if command == "init"
    outcome = db.install_schema.await
    puts outcome.error_kind
  elsif command == "create"
    outcome = db.users.create(name: name, active: true).await
    if outcome.ok?
      user = outcome.value!
      puts user.id
    else
      puts outcome.error_kind
      puts outcome.error_message
    end
  elsif command == "read"
    parsed = Integer(name, 10, exception: false)
    if parsed
      outcome = db.users.find(parsed).await
      if outcome.found?
        user = outcome.value!
        puts user.name
      else
        puts outcome.error_kind
      end
    end
  elsif command == "optional"
    outcome = db.users.find_by(name: name).await
    puts outcome.ok?
    puts outcome.found?
    puts outcome.error_kind
  elsif command == "optional_id"
    parsed = Integer(name, 10, exception: false)
    if parsed
      outcome = db.users.find_by(id: parsed).await
      puts outcome.ok?
      puts outcome.found?
      puts outcome.error_kind
    end
  elsif command == "query"
    outcome = db.users.where(name: name).order("name", "asc").limit(10).to_a.await
    if outcome.ok?
      rows = outcome.value!
      puts rows.length
      if rows.length > 0
        first = rows.first.value!
        puts first.name
      end
    else
      puts outcome.error_kind
    end
  elsif command == "list"
    parsed = Integer(name, 10, exception: false)
    if parsed
      outcome = db.users.order("name", "asc").limit(parsed).to_a.await
      if outcome.ok?
        rows = outcome.value!
        puts rows.length
        index = 0
        while index < rows.length
          puts rows.fetch(index).value!.name
          index = index + 1
        end
      else
        puts outcome.error_kind
      end
    end
  elsif command == "bounds"
    outcome = db.users.order("name", "asc").to_a.await
    if outcome.ok?
      rows = outcome.value!
      puts rows.fetch(-1).error_kind
      puts rows.fetch(rows.length).error_kind
    end
  elsif command == "query_active"
    outcome = db.users.where(active: true).order("name", "desc").limit(1).to_a.await
    if outcome.ok?
      rows = outcome.value!
      puts rows.length
      if rows.length > 0
        puts rows.first.value!.name
      end
    else
      puts outcome.error_kind
    end
  elsif command == "update"
    parsed = Integer(name, 10, exception: false)
    if parsed
      found = db.users.find(parsed).await
      if found.ok?
        user = found.value!
        user.name = other
        saved = user.save.await
        if saved.ok?
          updated = saved.value!
          puts updated.name
        else
          puts saved.error_kind
        end
      else
        puts found.error_kind
      end
    end
  elsif command == "commit"
    transaction = db.transaction do |tx|
      created = tx.users.create(name: name, active: true).await
      puts created.error_kind
    end.await
    puts transaction.error_kind
  elsif command == "tx_update"
    parsed = Integer(name, 10, exception: false)
    if parsed
      transaction = db.transaction do |tx|
        found = tx.users.find(parsed).await
        user = found.value!
        user.name = other
        saved = user.save.await
        puts saved.error_kind
      end.await
      puts transaction.error_kind
    end
  elsif command == "tx_update_rollback"
    parsed = Integer(name, 10, exception: false)
    if parsed
      transaction = db.transaction do |tx|
        found = tx.users.find(parsed).await
        user = found.value!
        user.name = other
        user.save.await
        tx.request_rollback("undo update")
      end.await
      puts transaction.error_kind
    end
  elsif command == "rollback"
    transaction = db.transaction do |tx|
      tx.users.create(name: name, active: true).await
      tx.request_rollback("deliberate rollback")
      blocked = tx.users.create(name: other, active: true).await
      puts blocked.error_kind
    end.await
    puts transaction.error_kind
  elsif command == "ignored_error"
    transaction = db.transaction do |tx|
      tx.users.create(name: name, active: true).await
      failed = tx.users.create(name: name, active: false).await
      puts failed.error_kind
      blocked = tx.users.create(name: other, active: true).await
      puts blocked.error_kind
    end.await
    puts transaction.error_kind
  elsif command == "pool_escape"
    pool_future = db.users.create(name: name, active: true)
    transaction = db.transaction do |tx|
      tx.users.create(name: other, active: true).await
      rejected = pool_future.await
      puts rejected.error_kind
    end.await
    puts transaction.error_kind
  elsif command == "lazy"
    future = db.users.create(name: name, active: true)
    puts "constructed"
  elsif command == "snapshot"
    future = db.users.create(name: name, active: true)
    name = other
    created = future.await
    puts created.error_kind
  elsif command == "save_snapshot"
    parsed = Integer(name, 10, exception: false)
    if parsed
      found = db.users.find(parsed).await
      if found.ok?
        user = found.value!
        user.name = other
        pending = user.save
        user.name = "later in memory"
        saved = pending.await
        if saved.ok?
          puts saved.value!.name
          puts user.name
        else
          puts saved.error_kind
        end
      end
    end
  elsif command == "propagate"
    db.users.create(name: name, active: true).await.value!
  elsif command == "nested_helper"
    puts nested_run(url)
  elsif command == "order_eval"
    created = db.users.where(name: traced_filter(name)).create(active: traced_active, name: traced_name(name)).await
    puts created.error_kind
  elsif command == "order_eval_swapped"
    created = db.users.where(name: traced_filter(name)).create(name: traced_name(name), active: traced_active).await
    puts created.error_kind
  elsif command == "reuse_relation"
    users = db.users
    first = users.create(name: name, active: true).await
    second = users.create(name: other, active: false).await
    filtered = users.where(active: true).to_a.await
    puts first.error_kind
    puts second.error_kind
    puts filtered.error_kind
  else
    puts "unknown command"
  end
end
puts result.error_kind unless result.ok?
