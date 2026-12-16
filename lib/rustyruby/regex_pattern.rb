require "strscan"

module RustyRuby
  # Translate the Ruby syntax whose meaning Rust regex can preserve.
  class RegexPattern
    class Unsupported < StandardError; end

    ASCII_CLASSES = {
      "d" => "0-9", "w" => "A-Za-z0-9_", "s" => " \x09-\x0d", "h" => "0-9A-Fa-f"
    }.freeze
    CONTROL_ESCAPES = {"a" => 7, "e" => 27, "f" => 12, "n" => 10, "r" => 13, "t" => 9, "v" => 11}.freeze
    REPETITION = /(?:[*+?]|\{\d+(?:,\d*)?\}|\{,\d+\})/

    attr_reader :captures

    def initialize(pattern, ignore_case:)
      @source = StringScanner.new(pattern)
      @ignore_case = ignore_case
      @captures = 0
      @depth = 0
      @in_class = false
      @leading_line_anchor = pattern.start_with?("^")
    end

    def translate
      result = String.new
      until @source.eos?
        result << (@in_class ? class_token : token)
      end
      raise Unsupported, "unterminated character class" if @in_class
      result
    end

    def leading_line_anchor?
      @leading_line_anchor
    end

    private

    def token
      return repetition if @source.check(REPETITION)
      char = @source.getch
      case char
      when "\\" then escape
      when "[" then open_class
      when "(" then open_group
      when ")"
        @depth -= 1
        char
      when "^"
        raise Unsupported, "^ is supported only at the start of a pattern" unless @source.pos == 1
        char
      when "|"
        raise Unsupported, "group alternatives that follow a leading ^" if @leading_line_anchor && @depth.zero?
        char
      when "{", "}", "]" then codepoint(char.ord)
      else char
      end
    end

    def open_class
      if shorthand = @source.scan(/\^?\\[wW]\]/)
        char = shorthand[-2]
        return ascii_class(shorthand.start_with?("^") ? char.swapcase : char)
      end
      @in_class = true
      prefix = @source.scan(/\^?\]?/)
      "[" + prefix.sub("]", '\x{5d}')
    end

    def class_token
      char = @source.getch
      case char
      when "\\" then escape
      when "]"
        @in_class = false
        char
      when "[" then raise Unsupported, "nested and POSIX character classes are not supported"
      when "&", "~", "-"
        raise Unsupported, "character class set operations are not supported" if @source.peek(1) == char
        char
      else char
      end
    end

    def open_group
      @depth += 1
      return "(?:" if @source.scan(/\?:/)
      raise Unsupported, "lookaround is not supported" if @source.check(/\?(?:[=!]|<[=!])/)
      raise Unsupported, "named captures are not supported" if @source.check(/\?[<']/)
      raise Unsupported, "only capturing (...) and noncapturing (?:...) groups are supported" if @source.check(/\?/)
      @captures += 1
      "("
    end

    def repetition
      quantifier = @source.scan(REPETITION).sub(/\A\{,/, "{0,")
      quantifier += @source.scan(/\?/).to_s
      raise Unsupported, "possessive or repeated quantifiers are not supported" if @source.check(REPETITION)
      quantifier
    end

    def escape
      char = @source.getch
      return ascii_class(char) if ASCII_CLASSES.key?(char&.downcase)
      return codepoint(CONTROL_ESCAPES.fetch(char)) if CONTROL_ESCAPES.key?(char)
      return codepoint(8) if char == "b" && @in_class
      return "\\#{char}" if !@in_class && %w[A z b B].include?(char)
      return hex_escape if char == "x"
      return unicode_escape if char == "u"
      return codepoint(char.ord) if char && !char.match?(/[a-zA-Z0-9]/)
      if char&.match?(/[1-9kg]/)
        raise Unsupported, "pattern backreferences and subexpression calls are not supported"
      end
      raise Unsupported, "\\#{char} escape is not supported"
    end

    def ascii_class(char)
      chars = ASCII_CLASSES.fetch(char.downcase)
      contents = char == char.downcase ? "[#{chars}]" : "[^#{chars}]"
      return contents unless @ignore_case && char.downcase == "w"
      raise Unsupported, "case-insensitive classes cannot combine \\w or \\W with other members" if @in_class
      "(?-i:#{contents})"
    end

    def hex_escape
      digits = @source.scan(/[a-fA-F0-9]{1,2}/)
      raise Unsupported, "only ASCII byte escapes are supported; use a Unicode escape" unless digits && digits.to_i(16) < 128
      codepoint(digits.to_i(16))
    end

    def unicode_escape
      text = @source.scan(/\{[a-fA-F0-9]+(?:[ \t]+[a-fA-F0-9]+)*\}|[a-fA-F0-9]{4}/)
      raise Unsupported, "invalid Unicode escape" unless text
      text.scan(/[a-fA-F0-9]+/).map { |digits| codepoint(digits.to_i(16)) }.join
    end

    def codepoint(value)
      "\\x{#{value.to_s(16)}}"
    end
  end
end
