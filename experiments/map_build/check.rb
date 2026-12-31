require "open3"
require "tmpdir"
require "json"
require "timeout"

def capture(input, *cmd)
  Open3.popen3(*cmd) do |stdin, stdout, stderr, waiter|
    out = Thread.new { stdout.read }
    err = Thread.new { stderr.read }
    stdin.write(input)
    stdin.close
    unless waiter.join(25)
      Process.kill("KILL",waiter.pid)
      abort "timeout"
    end
    [out.value,err.value,waiter.value.success?]
  end
end

Dir.mktmpdir do |dir|
  binary = File.join(dir,"program")
  _, error, ok = capture("", RbConfig.ruby, ENV.fetch("RR_CLI"), "build", "main.rb", "--out", binary)
  abort "compile failed: #{error[0,800]}" unless ok
  JSON.parse(File.read(ARGV.fetch(0))).each do |input, expected, warning, members|
    File.write("team_members.csv",members) if members
    [[RbConfig.ruby,"main.rb"],[binary]].each do |cmd|
      out, err, ok = capture(input,*cmd)
      unless ok && out == expected && err == warning
        abort "test failed #{cmd.size == 1 ? 'native' : 'Ruby'}: expected #{[expected,warning].inspect[0,700]} got #{[out,err].inspect[0,700]}"
      end
    end
  end
  puts "PASS Ruby and compiled"
end
