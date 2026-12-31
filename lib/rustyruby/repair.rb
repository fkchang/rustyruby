# frozen_string_literal: true

require "digest"

module RustyRuby
  # Suggest edits only on original Prism spans. Never evaluate a replacement
  # or change a source file. Byte offsets refer to the exact source parsed.
  module Repair
    module_function

    def ascii(call)
      return unless call.closing_loc && call.message_loc
      span = call.message_loc.join(call.closing_loc)
      return unless span.slice.match?(/\A(?:downcase|upcase)\([ \t]*:ascii[ \t]*\)\z/)
      replacement = call.name == :downcase ? 'tr("A-Z", "a-z")' : 'tr("a-z", "A-Z")'
      edit(span, replacement)
    end

    def size(call, type)
      type = type.last while type.is_a?(Array) && %i[ref shared].include?(type.first)
      return unless type == :string || (type.is_a?(Array) && %i[vec hash].include?(type.first))
      return unless call.name == :size && !call.arguments && !call.block && call.message_loc
      edit(call.message_loc, "length")
    end

    def each_line(call)
      return unless call.receiver.is_a?(Prism::ConstantReadNode) && call.receiver.name == :STDIN
      return unless call.name == :each_line && !call.arguments && call.block.is_a?(Prism::BlockNode)
      return unless call.block.body.is_a?(Prism::StatementsNode)
      params = call.block.parameters
      return unless params.is_a?(Prism::BlockParametersNode)
      span = call.message_loc.join(params.location)
      match = /\Aeach_line([ \t]+do|[ \t]*\{)[ \t]*\|[ \t]*([a-z_]\w*)[ \t]*\|\z/.match(span.slice)
      return unless match
      name = "_line_number"
      source = span.source_lines.join
      name += "_" while source.include?(name)
      edit(span, "each_line.with_index(1)#{match[1]} |#{match[2]}, #{name}|")
    end

    def edit(span, replacement)
      source = span.source_lines.join
      return unless source.valid_encoding? && source.byteslice(span.start_offset...span.end_offset) == span.slice
      {start_byte: span.start_offset, end_byte: span.end_offset, original: span.slice,
       replacement: replacement, source_sha256: Digest::SHA256.hexdigest(source)}
    end
  end
end
