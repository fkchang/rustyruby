# Run from a generated roster directory with the installed gem on PATH.
require "tmpdir"
require "socket"
require "net/http"
require "open3"
require_relative "../../../examples/crew_roster/resource"
require_relative "../script/roster_contract"
require_relative "../../rustyruby-seaorm/lib/rustyruby/seaorm/runtime"
require_relative "../../rustyruby-seaorm/lib/rustyruby/seaorm/ruby_schema"

def sql(path, statement)
  output, error, status = Open3.capture3("sqlite3", path, statement)
  raise error unless status.success?
  output
end

def with_server(path, log)
  port = TCPServer.open("127.0.0.1", 0) { |s| s.addr[1] }
  url = URI("http://127.0.0.1:#{port}/")
  pid = Process.spawn({"HOST" => "127.0.0.1", "PORT" => port.to_s},
    "rustyrb-topcoat", "run", "app.rb", "--database", path, out: log, err: [:child, :out])
  begin
    1200.times do
      raise File.read(log) if Process.waitpid(pid, Process::WNOHANG)
      response = begin
        Net::HTTP.get_response(url)
      rescue Errno::ECONNREFUSED
        sleep 0.25
        next
      end
      raise File.read(log) unless response.is_a?(Net::HTTPSuccess)
      return yield(url.to_s, response.body)
    end
    raise "Roster server timeout"
  ensure
    begin
      Process.kill("TERM", pid)
      Process.waitpid(pid)
    rescue Errno::ECHILD, Errno::ESRCH
    end
  end
end

abort "Run inside a generated roster directory" unless File.read("app.rb") == RosterContract.source
resource = CrewRoster::RESOURCE
Dir.mktmpdir("topcoat-native-") do |tmp|
  log = File.join(tmp, "server.log")
  schema_file = File.join(tmp, "schema.rb")
  File.write(schema_file, resource.schema_rb)
  schema = RustyRuby::SeaORM::RubySchema.load(schema_file)
  browser = File.expand_path("../examples/roster_browser.cjs", __dir__)
  %w[fresh appended].each do |layout|
    path = File.join(tmp, "#{layout} crew.sqlite")
    if layout == "fresh"
      sql(path, RustyRuby::SeaORM::Runtime.new(schema).ddl.join(";"))
    else
      sql(path, <<~SQL)
        CREATE TABLE crew_members(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
                                  role TEXT NOT NULL, hours INTEGER NOT NULL);
      SQL
      system(RbConfig.ruby, File.expand_path('../../../examples/crew_roster/upgrade.rb', __dir__), path, exception: true)
    end
    original = sql(path, ".schema")
    with_server(path, log) do |url, html|
      raise "Unexpected seed" if html.include?('class="record-row crew_member-row"')
      system({"ROSTER_SQLITE" => path}, "node", File.expand_path("../examples/roster_crud_browser.cjs", __dir__), url, "--empty", exception: true)
    end
    raise "Unexpected records" unless sql(path, "SELECT count(*) FROM crew_members") == "0\n"
    resource.rows.each do |row|
      values = row.values.map { |v| "'#{v.to_s.gsub("'", "''")}'" }
      sql(path, "INSERT INTO crew_members(#{row.keys.join(',')}) VALUES (#{values.join(',')})")
    end
    with_server(path, log) do |url, _|
      system("node", File.expand_path("../examples/roster_report_browser.cjs", __dir__), url, exception: true) if RosterContract.screen_report(resource)
      system("node", browser, url, exception: true)
      raise "Save missing" unless sql(path, "SELECT name,role,department,hours FROM crew_members WHERE id=2") == "Hopper|Admiral|Navigation|47\n"
    end
    with_server(path, log) do |url, _|
      system("node", browser, url, "--reopened", exception: true)
      sql(path, "UPDATE crew_members SET id=4294967297 WHERE id=1")
      system("node", File.join(__dir__, "shared_roster_browser.cjs"), url, exception: true)
    end
    raise "Schema changed" unless sql(path, ".schema") == original
    raise "Integrity failure" unless sql(path, "pragma integrity_check") == "ok\n"
    puts "#{layout} layout, empty open, save, restart and unchanged schema passed"
  end
end
