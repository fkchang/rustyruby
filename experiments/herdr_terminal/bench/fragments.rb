# Focused test of the private gather method of Scott's PR, independent of paint.
require 'benchmark'
require 'json'
require File.join(File.realpath(ARGV.fetch(0)), 'hosted/stream.rb')

bytes = 256 * 1024
[1, 16, 256, 1024, 4096].each do |pieces|
  samples = 3.times.map do
    input = Queue.new
    pieces.times { input << 'a' * (bytes / pieces) }
    stream = TerminalStream.allocate
    stream.instance_variable_set(:@bytes, input)
    first = input.pop
    data = nil
    seconds = Benchmark.realtime { data = stream.send(:gather, first) }
    abort 'missing bytes' unless data == 'a' * bytes
    (seconds * 1000).round(2)
  end
  puts JSON.generate(bytes: bytes, pieces: pieces, ms: samples, median_ms: samples.sort[1])
end
