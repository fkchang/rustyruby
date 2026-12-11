module RustyRuby
  # Byte offsets match Prism, including when a submission contains UTF-8 text.
  class ReplSource
    Origin = Struct.new(:submission, :line, :text, keyword_init: true)
    attr_reader :text, :origins

    def initialize(history, origins, input, number)
      @text = history + input + "\n"
      @origins = origins.dup
      input.lines.each_with_index do |line, index|
        origin = Origin.new(submission: number, line: index + 1, text: line.chomp)
        @origins.concat(Array.new(line.bytesize, origin))
      end
      @origins << (@origins.last || Origin.new(submission: number, line: 1, text: ""))
    end

    def replace(offset, length, replacement, origins: nil)
      origin = @origins[offset] || @origins.last
      @origins[offset, length] = origins || Array.new(replacement.bytesize, origin)
      @text = @text.b
      @text[offset, length] = replacement.b
      @text.force_encoding(Encoding::UTF_8)
    end

    def append(text, at:)
      replace(@text.bytesize, 0, text, origins: Array.new(text.bytesize, @origins[at]))
    end

    def origin_at_line(line)
      offset = @text.lines.take(line - 1).sum(&:bytesize)
      @origins[offset] || @origins.last
    end
  end
end
