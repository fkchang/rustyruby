require "open3"
require "tmpdir"
require "rbconfig"
require_relative "../lib/rustyruby/commands"
require_relative "../lib/rustyruby/repl_compiler"

ruby = RbConfig.ruby
cli = [ruby, File.expand_path("../bin/rustyrb", __dir__)]
source = <<~'SOURCE'
  require "date"
  require "set"

  Agent = Struct.new(:name, :role)
  agent = Agent.new("Rusty", "Driver")
  puts "#{agent.name} is the #{agent.role}"
  p agent
  p Agent.new("Linus", "Scout").name
  Badge = Data.define(:label, :level)
  badge = Badge.new("Gold", 3)
  p badge.label
  p badge

  def announce(text)
    puts text
    text
  end

  p Badge.new(level: 2, label: "Silver")
  p Badge.new(level: announce("first").length, label: announce("second"))
  label = "Bronze"
  level = 1
  p Badge.new(label:, level:)
  scout = Agent.new(role: "Scout", name: "Linus")
  p scout

  partner = scout
  partner.role = "Lead"
  p scout.role
  renamed = (scout.name = "Livingston")
  p renamed
  p partner

  def promote(member)
    member.role = "Chief"
  end

  promote(agent)
  p agent
  crew = [agent, scout]
  crew.each { |member| member.name = member.name + "!" }
  p agent.name
  p crew

  Slot = Struct.new(:owner, :count)
  empty = Slot.new
  p empty
  slot = Slot.new(owner: "Ada")
  p slot
  p slot.count
  p slot.count.nil?
  slot.count = 2
  p slot
  p empty
  slot.count = nil
  p slot
  p Slot.new("Grace")
  p Slot.new("Grace", 4)

  Tally = Struct.new(:total, :note)
  tally = Tally.new(0, "start")
  tally.total += 5
  tally.note += "ed"
  p tally

  Pair = Struct.new(:left, :right)
  p Pair.new(1, "weight" => 2)

  Unset = Struct.new(:value)
  unset = Unset.new
  p unset
  p unset.value
  puts "value: #{unset.value}"

  Quota = Struct.new(:limit)
  quota = Quota.new
  p quota.limit || 10
  quota.limit = 3
  p quota.limit || 10

  Node = Struct.new(:value, :next_node)
  last = Node.new(2)
  head = Node.new(1, last)
  p head
  p last.next_node
  last.next_node = head
  p head
  puts "#{last}"

  Person = Data.define(:name, :dob, :mom, :dad) do
    def to_s = "#{name} #{dob}, parents: #{mom.name} and #{dad.name}"

    def initials(separator = ".")
      name.upcase + separator
    end
  end

  mother = Person.new("Jane", Date.new(1975, 1, 1), nil, nil)
  father = Person.new(name: "John", dob: Date.new(1974, 1, 1), mom: nil, dad: nil)
  child = Person.new("Jo", Date.new(2001, 12, 18), mother, father)
  puts "me: #{child}"
  puts child
  p child.mom.name
  p child.mom.mom.nil?
  p child.initials
  p child.initials("!")
  p child.to_s.length

  Folder = Data.define(:name, :parent)
  root = Folder.new("root", nil)
  p Folder.new(name: "docs", parent: root)
  p root

  Account = Struct.new(:owner, :balance) do
    def deposit(amount)
      self.balance += amount
      balance
    end

    def summary = "#{owner}: #{balance}"

    def to_s = summary
  end

  account = Account.new("Ada", 10)
  p account.deposit(5)
  puts account
  puts "#{account}!"
  p account

  Wallet = Struct.new(:cash, :owner)
  wallet = Wallet.new
  wallet.cash = 4
  wallet.owner = account
  p wallet.cash + 1
  p wallet.owner.balance
  wallet.owner.balance += 1
  p account.balance

  shifted = badge.with(level: 9)
  p shifted
  p badge
  p badge.with(label: "Tin", level: 0)
  p badge.with.label
  p badge == Badge.new("Gold", 3)
  p badge == shifted
  p badge != shifted
  p badge.eql?(shifted)
  p badge.members
  p Badge.members
  p Badge["Iron", 1]
  p Badge[label: "Zinc", level: 4]
  p badge.inspect
  p badge.to_s
  p Agent.members
  p Agent["Basher", "Demo"]
  p agent == Agent.new(agent.name, agent.role)
  p agent == scout
  orphan = child.with(mom: nil)
  p orphan.mom.nil?
  p child.mom.nil?
  puts child.with(name: "Sam")
  p root == Folder.new("root", nil)

  seats = {badge => "front", shifted => "back"}
  p seats[Badge.new("Gold", 3)]
  p seats[Badge.new("None", 0)]
  p seats.length
  p seats
  p [badge, shifted, Badge.new("Gold", 3)].uniq.length
  p badge.hash == Badge.new("Gold", 3).hash
  p badge.hash == shifted.hash
  p Set.new([badge, shifted, badge]).length

  Money = Data.define(:amount, :currency) do
    def initialize(amount:, currency: "USD")
      super(amount: amount * 100, currency: currency)
    end
  end

  p Money.new(5)
  p Money.new(amount: 7, currency: "EUR")
  p Money.new(3, "GBP")
  p Money[2]
  p Money.new(1).with(amount: 9)
  p Money.new(1).with(currency: "CAD")

  Length = Data.define(:meters) do
    def initialize(meters:)
      super
    end

    def doubled = with(meters: meters * 2)
  end

  p Length.new(3)
  p Length.new(3).doubled
  p Length.new(meters: 4)

  Crew = Struct.new(:name, :role) do
    def initialize(name, role = "Crew")
      super(name.upcase, role)
    end
  end

  p Crew.new("ann")
  p Crew.new("bo", "Lead")

  Bag = Struct.new(:items, :owner)
  bag = Bag.new([1, 2], "Ann")
  bag.items << 3
  bag.items.push(4)
  p bag.items
  same_bag = bag
  same_bag.items << 5
  p bag.items.length
  p bag.items.pop
  p bag
  def add_two(target)
    target.items << 2
    3
  end
  pile = Bag.new([1], "Bo")
  pile.items << add_two(pile)
  p pile.items
  pile.items << (pile.items.pop || 0)
  p pile.items

  Twin = Struct.new(:name, :peer)
  left_twin = Twin.new("twin", nil)
  right_twin = Twin.new("twin", nil)
  left_twin.peer = right_twin
  right_twin.peer = left_twin
  p left_twin == right_twin
  loner = Twin.new("loner", nil)
  loner.peer = loner
  p loner == loner
  p left_twin == loner

  Seal = Data.define(:mark) do
    def inspect = "<seal #{mark}>"
  end
  Envelope = Data.define(:seal, :address)
  Crate = Struct.new(:seal)

  p Envelope.new(Seal.new("wax"), "Lyon")
  p Crate.new(Seal.new("ink"))
  p [Envelope.new(Seal.new("tape"), "Oslo")]

  Shelf = Struct.new(:books, :row)
  shelves = [Shelf.new([1], 0)]
  shelves.first.books << 3
  p shelves

  Pet = Struct.new(:name)
  Owner = Data.define(:name, :age)
  pet = Pet.new("Rex")
  pet.name = nil
  owner = Owner.new("Bob", 3)
  pets_by_owner = {owner.name => 1}
  p pets_by_owner
  p pet

  Counter = Struct.new(:n)
  Other = Struct.new(:n)
  counter = Counter.new(1)
  other = Other.new(2)
  other.n = nil
  counter.n += 2
  p counter.n
  Pin = Data.define(:x)
  Score = Data.define(:x)
  unpinned = Pin.new(1).with(x: nil)
  score = Score.new(5)
  scores = {score.x => "five"}
  p unpinned
  p scores

  Ticket = Data.define(:number, :holder)
  ticket = Ticket.new(1, nil)
  p ticket == Ticket.new(1, nil)
  stubs = {ticket => "one"}
  p stubs[Ticket.new(1, nil)]
  p [ticket, Ticket.new(1, nil)].uniq.length
  p Set.new([ticket, Ticket.new(1, nil)]).length
SOURCE

Dir.mktmpdir("rustyruby-struct-") do |directory|
  path = File.join(directory, "main.rb")
  File.write(path, source)
  expected, ruby_error, ruby_status = Open3.capture3(ruby, path)
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "Struct/Data parity failed:\n#{output}\n#{error}\nCRuby:\n#{expected}\n#{ruby_error}" unless
    status.success? && ruby_status.success? && output.b == expected.b && error == ruby_error

  compiler = RustyRuby::ReplCompiler.new(File.join(directory, "session.rb"))
  declaration = compiler.prepare('Agent = Struct.new(:name, :role)')
  raise "record definition emitted before type inference" if declaration.items.any? { |item| item.include?("struct R_Agent") }
  compiler.commit(declaration)
  constructor = compiler.prepare('agent = Agent.new("Rusty", "Driver")')
  raise "missing record type" unless constructor.local_types[:agent] == :Agent
  raise "record definition not emitted" unless constructor.items.any? { |item| item.include?("struct R_Agent") }
  compiler.commit(constructor)
  raise "record completion missing" unless compiler.completion.candidates("agent.na") == ["agent.name"]
  compiler.commit(compiler.prepare('agent.name'))
  compiler.commit(compiler.prepare('agent.name = "New"'))
  compiler.commit(compiler.prepare('agent.name += "er"'))
  compiler.commit(compiler.prepare('Agent.new(role: "Scout", name: "Linus")'))
  {
    'Agent.new("A", "B", "C")' => 'struct size differs',
    'Agent.new(name: "A", rank: 1)' => 'unknown keywords: rank',
    'Agent.new("A", 2)' => 'inconsistent record field types',
    'agent.name = 5' => 'Expected String for field name',
    # Live instances already store role as a required String.
    'Agent.new("Only")' => 'use \reset'
  }.each do |input, message|
    begin
      compiler.prepare(input)
      raise "accepted #{input}"
    rescue RustyRuby::Unsupported => problem
      raise "wrong diagnostic for #{input}: #{problem.message}" unless problem.message.include?(message)
    end
  end
  badge = "Badge = Data.define(:label, :level)\n"
  money = "Money = Data.define(:amount, :currency) do\n  def initialize(amount:, currency: \"USD\")\n    super(amount: amount, currency: currency)\n  end\nend\n"
  point = "require \"parallel\"\nPoint = Struct.new(:x)\n"
  bracket_swap = <<~'RUBY'
    Bag = Struct.new(:items)
    Swap = Struct.new(:value) do
      def initialize(b)
        b.items = [9]
        super(3)
      end
    end
    bag = Bag.new([1])
  RUBY
  replace = "Pile = Struct.new(:items)\ndef replace(target)\n  target.items = [9]\n  3\nend\npile = Pile.new([1])\n"
  {
    'Agent = Struct.new()' => 'Struct.new requires at least one field symbol',
    'Agent = Struct.new("name")' => 'expected a simple field symbol',
    'Agent = Struct.new(:name, :name)' => 'duplicate record or field',
    'Agent = Struct.new(:name, keyword_init: true)' => 'expected a simple field symbol',
    "#{badge}Badge.new(label: \"A\")" => 'missing keyword: :level',
    "#{badge}Badge.new" => 'missing keywords: :label, :level',
    "#{badge}Badge.new(\"A\")" => 'missing keyword: :level',
    "#{badge}Badge.new(label: \"A\", level: 1, rank: 2)" => 'unknown keyword: :rank',
    "#{badge}Badge.new(\"A\", level: 1)" => 'positional or keyword arguments, not both',
    "#{badge}Badge.new(\"A\", 1, 2)" => 'wrong number of arguments (given 3, expected 0..2)',
    "#{badge}Badge.new(label: \"A\", label: \"B\", level: 1)" => 'duplicate keyword: :label',
    "#{badge}options = {label: \"A\", level: \"B\"}\nBadge.new(**options)" => 'keyword splats',
    "#{badge}badge = Badge.new(\"A\", 1)\nbadge.label = \"B\"" => 'Data records are immutable; Badge has no label= method',
    "#{badge}Badge.new(\"A\", 1).with(2)" => 'wrong number of arguments (given 1, expected 0)',
    "#{badge}Badge.new(\"A\", 1).with(rank: 2)" => 'unknown keyword: :rank',
    "#{badge}Badge.new(\"A\", 1).with(level: \"high\")" => 'Expected Integer for field level',
    "Agent = Struct.new(:name)\nAgent.new(\"A\").with(name: \"B\")" => "undefined method 'with' for an instance of Agent",
    "#{money}Money.new" => 'missing keyword: :amount',
    "#{money}Money.new(amount: 1, rate: 2)" => 'unknown keyword: :rate',
    "#{money}Money.new(1, \"A\", 3)" => 'wrong number of arguments (given 3, expected 0..2)',
    "Odd = Data.define(:a) do\n  def initialize(a:)\n    a\n  end\nend\nOdd.new(1)" => 'initialize must end by calling super',
    "Rate = Data.define(:value)\nrates = {Rate.new(1.5) => 1}" => 'hash key',
    "Pile = Struct.new(:items)\npile = Pile.new([1, 2])\npile.items << (pile.items = [9]; 3)" => 'main.rb:3: an argument cannot assign items while it is being changed',
    "Pile = Struct.new(:items)\npile = Pile.new([1, 2])\npile.items << (pile.items += [9]; 3)" => 'main.rb:3: an argument cannot assign items while it is being changed',
    "#{bracket_swap}bag.items << Swap[bag].value" => "main.rb:9: an argument calls [], which can assign items while it is being changed",
    "#{bracket_swap}bag.items << ([1][0] || 0) + Swap[bag].value" => "main.rb:9: an argument calls [], which can assign items while it is being changed",
    "#{replace}pile.items << replace(pile)" => 'main.rb:7: an argument calls replace, which can assign items while it is being changed',
    "#{replace}def outer(target) = replace(target) + 1\npile.items << outer(pile)" => 'main.rb:8: an argument calls outer, which can assign items while it is being changed',
    "#{replace}class Swap\n  def initialize(target)\n    target.items = []\n  end\nend\npile.items << Swap.new(pile).hash" => 'main.rb:12: an argument calls new, which can assign items while it is being changed',
    "Spot = Struct.new(:x, :y)\nspot = Spot.new(1)\ndef get(record) = record.y\np get(spot)" => 'main.rb:3: a field that has only held nil has no type yet',
    "Spot = Struct.new(:x, :y)\nspot = Spot.new(1)\ndef count(list) = list.length\np count([spot.y])" => 'main.rb:4: a field that has only held nil has no type yet',
    "require \"parallel\"\nScale = Struct.new(:factor) do\n  def scaled(items) = Parallel.map(items, in_threads: 2) { |item| item * factor }\nend\np Scale.new(2).scaled([1, 2])" => 'cannot share a mutable Struct between threads',
    "Spot = Struct.new(:x, :y)\ndef show(value) = value.to_s\norigin = Spot.new(1)\nputs show(origin.y)\norigin.y = 2" => 'a field that has only held nil has no type yet',
    "Slot = Data.define(:id, :extra)\nfirst = Slot.new(1, nil)\np first == Slot.new(1, nil)\nSlot.new(2, {\"a\" => 1})" => 'cannot be compared',
    "#{point}points = [Point.new(1)]\np Parallel.map(points, in_threads: 2) { |point| point.x }" => 'cannot share a mutable Struct between threads',
    "#{point}origin = Point.new(1)\np Parallel.map([1, 2], in_threads: 2) { |number| number + origin.x }" => 'cannot share a mutable Struct between threads',
    "#{point}p Parallel.map([1, 2], in_threads: 2) { |number| Point.new(number) }" => 'cannot share a mutable Struct between threads'
  }.each do |input, message|
    File.write(path, "#{input}\n")
    output, error, status = Open3.capture3(*cli, "run", path)
    raise "accepted #{input}: #{output}" if status.success?
    raise "wrong diagnostic for #{input}: #{error}" unless error.include?(message)
  end
  File.write(path, <<~'UNTYPED')
    Contact = Struct.new(:name, :nick)
    contact = Contact.new("Ada")
    pp contact.nick
    contact.nick = "Countess"
    pp contact.nick
  UNTYPED
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "pp of a field with no type yet failed: #{output}#{error}" unless status.success? && output == "nil\n\"Countess\"\n"

  File.write(path, <<~'FAILING_METHOD')
    Tag = Data.define(:label) do
      def broken = label.bogus_call
    end
    tag = Tag.new("t")
    names = {"a" => "b"}
    puts names["a"] + tag.broken
  FAILING_METHOD
  _, error, status = Open3.capture3(*cli, "run", path)
  raise "a failing method beside an Optional value crashed the compiler: #{error}" unless
    !status.success? && error.start_with?("rustyrb: ") && error.include?("unsupported call bogus_call")

  File.write(path, "text = \"a\"\nputs text.bogus_call#{'.strip' * 40}\n")
  input, output, wait = Open3.popen2e(*cli, "run", path)
  input.close
  reader = Thread.new { output.read }
  finished = wait.join(30)
  Process.kill("KILL", wait.pid) unless finished
  raise "an error at the start of a long call chain was not reported promptly" unless finished && reader.value.include?("unsupported call bogus_call")
  File.write(path, <<~'NIL')
    Person = Data.define(:name, :mom) do
      def to_s = "#{name}, child of #{mom.name}"
    end
    mother = Person.new("Jane", nil)
    child = Person.new("Jo", mother)
    puts child
    puts mother
  NIL
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "nil receiver did not fail at run time:\n#{output}\n#{error}" unless
    !status.success? && output == "Jo, child of Jane\n" && error.include?("undefined method 'name' for nil")

  File.write(path, <<~'CHAIN')
    Person = Data.define(:name, :mom)
    jane = Person.new("Jane", nil)
    kid = Person.new("Kid", Person.new("Jo", jane))
    puts kid.mom.mom.name
  CHAIN
  output, error, status = Open3.capture3(*cli, "run", path)
  raise "a chain of record fields that may be nil was not checked at run time:\n#{output}\n#{error}" unless
    status.success? && output == "Jane\n"

  # Only record fields are checked at run time. Other values that may be nil
  # keep the compile-time missing-value check.
  {
    "counts = {a: 1}\np counts[:missing] + 1\n" => "Optional<Integer> may be nil",
    "crew_names = [\"Grace\", \"Lin\"]\np crew_names.first.length\n" => "Optional<String> may be nil",
    "Item = Data.define(:count)\nitems = [Item.new(1)]\np items.first.count\n" => "Optional<Item> may be nil"
  }.each do |program, message|
    File.write(path, program)
    _, error, status = Open3.capture3(*cli, "run", path)
    raise "a value that may be nil compiled without a check:\n#{program}\n#{error}" unless
      !status.success? && error.start_with?("rustyrb: ") && error.include?(message)
  end
  puts "Struct and Data records matched CRuby; REPL inference, completion, and rejection passed."
end
