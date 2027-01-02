require "open3"

module RustyRuby
  # Source descriptions are metadata, not names reconstructed from Rust identifiers.
  class TestReporter
    def initialize(name: nil, compact: false)
      @compact = compact
      @filter = name
      @groups = []
      @total = 0
      @reused = 0
      @failures = 0
    end

    def reuse(count)
      @total += count
      @reused += count
    end

    def run(binary, tests)
      tests.each do |example|
        description = (example[:groups].map { |group| group[:description] } + [example[:description]]).join(" ")
        next if @filter && !description.include?(@filter)
        headings(example[:groups]) unless @compact
        out, err, status = Open3.capture3([binary, binary], "--exact", example[:name], "--nocapture", "--color", "never")
        passed = status.success? && budgets_passed?(example, err)
        @total += 1
        @failures += 1 unless passed
        if @compact
          puts "#{description} (FAILED)" unless passed
        else
          puts "#{'  ' * @groups.length}#{example[:description]}#{' (FAILED)' unless passed}"
        end
        if passed
          yield example[:name] if block_given? && out.match?(/^test result: ok\. 1 passed; 0 failed;/)
          next
        end
        report_failure(example, out, err)
      end
    end

    def finish
      raise ArgumentError, "no examples matched #{@filter.inspect}" if @total.zero?
      puts "\n#{@total} example#{'s' unless @total == 1}, #{@failures} failure#{'s' unless @failures == 1}"
      puts "#{@total - @reused} run, #{@reused} reused" if @reused.positive?
      @failures.zero?
    end

    private

    def budgets_passed?(example, err)
      return true unless example[:metered]
      results = err.lines.grep(/^rustyrb allocations:/)
      if results.size != example[:metered]
        warn "Expected #{example[:metered]} allocation measurements, got #{results.size}"
        return false
      end
      puts results
      true
    end

    def report_failure(example, out, err)
      puts "    #{example[:location].join(':')}"
      puts out
      warn err unless err.empty?
    end

    def headings(groups)
      common = groups.zip(@groups).take_while { |left, right| left[:id] == right&.fetch(:id) }.length
      groups.each_with_index do |group, index|
        puts "#{'  ' * index}#{group[:description]}" if index >= common
      end
      @groups = groups
    end
  end
end
