# Local delivery fixture. Never launches a model or executes terminal input.
require_relative '../hosted/report'
STDOUT.sync=true
journal,url=ARGV
puts "Offline test · feedback receiver (no model)\n#{url}"
puts 'Click Browser, then Annotate and select an element.'
STDIN.each_line do |line|
  text=line.strip
  Report.append(journal,'prompt',text:text)
  puts "Receipt recorded for #{File.basename(Dir.pwd)}"
  Report.append(journal,'stop',text:'Received in this test terminal.')
end
