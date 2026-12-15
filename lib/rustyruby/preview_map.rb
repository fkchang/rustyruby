module RustyRuby
  # Map only the entry file. Helper code from other files has no row in this editor.
  class PreviewMap
    def initialize(compiled)
      @source = compiled.source
      @mapping = compiled.mapping
    end

    def render
      return [@source, runs(@source.lines, @mapping)] unless block_given?
      # Put a temporary comment at each change of origin so rustfmt can expand a
      # statement across lines. Never infer source locations from matching text.
      marker = "// rustyruby-source-"
      marker += "_" while @source.include?(marker)
      origins = []
      previous = nil
      marked = +""
      @source.each_line.with_index(1) do |line, number|
        origin = @mapping[number]
        if previous != origin
          marked << "#{marker}#{origins.length}\n"
          origins << origin
          previous = origin
        end
        marked << line
      end
      formatted = yield marked
      lines = []
      mapping = {}
      current = nil
      index = 0
      formatted.each_line do |line|
        if line.include?(marker)
          return render unless line.strip == "#{marker}#{index}" && index < origins.length
          current = origins[index]
          index += 1
        else
          lines << line
          mapping[lines.length] = current if current
        end
      end
      return render unless index == origins.length
      [lines.join, runs(lines, mapping)]
    end

    private

    def runs(lines, mapping)
      ranges = []
      lines.each_with_index do |line, index|
        number = index + 1
        origin = mapping[number]
        next unless origin && !line.strip.empty?
        last = ranges.last
        if last && last[0] == origin && last[2] == index
          last[2] = number
        else
          ranges << [origin, number, number]
        end
      end
      ranges.map { |range| range.join(":") }.join(",")
    end
  end
end
