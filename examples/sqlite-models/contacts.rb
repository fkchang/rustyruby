require "rustyruby/sqlite"

command = ARGV.fetch(0, "")
if command == "init"
  Database.install_schema
  puts "initialized"
elsif command == "create"
  Database.transaction do
    company = Company.create(name: "Analytical Engines")
    contact = Contact.create(company_id: company.id, name: "Ada", email: " ADA@example.org ")
    puts contact.id
    puts contact.email
    puts contact.company.name
  end
elsif command == "update"
  contact = Contact.find(1)
  contact.email = " ADA.NEW@example.org "
  contact.save
  puts contact.email
elsif command == "async"
  await do
    contact = Contact.find(1)
    contact.email = " ADA.ASYNC@example.org "
    contact.save
    company = contact.company
    puts contact.email
    puts company.contacts.where(name: "Ada").to_a.length
  end
elsif command == "find"
  contact = Contact.find(1)
  puts contact.email
else
  abort("commands: init, create, update, async, find")
end
