require "open3"

module RustyRuby
  # Source descriptions are metadata, not names reconstructed from Rust identifiers.
  class TestReporter
    def initialize(name: nil)
      @filter = name
      @groups = []
      @total = 0
      @failures = 0
    end

    def run(binary, tests)
      tests.each do |example|
        description = (example[:groups].map { |group| group[:description] } + [example[:description]]).join(" ")
        next if @filter && !description.include?(@filter)
        headings(example[:groups])
        out, err, status = Open3.capture3([binary, binary], "--exact", example[:name], "--nocapture", "--color", "never")
        @total += 1
        @failures += 1 unless status.success?
        puts "#{'  ' * @groups.length}#{example[:description]}#{' (FAILED)' unless status.success?}"
        next if status.success?
        puts "    #{example[:location].join(':')}"
        puts out
        warn err unless err.empty?
      end
    end

    def finish
      raise ArgumentError, "no examples matched #{@filter.inspect}" if @total.zero?
      puts "\n#{@total} example#{'s' unless @total == 1}, #{@failures} failure#{'s' unless @failures == 1}"
      @failures.zero?
    end

    private

    def headings(groups)
      common = groups.zip(@groups).take_while { |left, right| left[:id] == right&.fetch(:id) }.length
      groups.each_with_index do |group, index|
        puts "#{'  ' * index}#{group[:description]}" if index >= common
      end
      @groups = groups
    end
  end
end
