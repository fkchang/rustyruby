require "rustyruby/desktop"
module RustyRuby::Desktop
  module Syntax
    def fail_at(node, message)
      @compiler.declaration_error(node, message)
    end

    def call?(node, name = nil)
      node.is_a?(Prism::CallNode) && !node.receiver && !node.safe_navigation? &&
        (name.nil? || node.name == name)
    end

    def args(node) = node.arguments&.arguments || []

    def body(node)
      block = node.block
      fail_at(node, "expected a declaration block") unless block.is_a?(Prism::BlockNode)
      fail_at(block, "declaration block takes no parameters") if block.parameters
      fail_at(block, "expected nonempty declarations") unless block.body.is_a?(Prism::StatementsNode)
      block.body.body
    end

    def options(node, count, allowed = [], block: false)
      fail_at(node, "expected a DSL declaration") unless call?(node)
      fail_at(node, "#{node.name} does not take a block") if node.block && !block
      positional = args(node).dup
      hash = positional.last.is_a?(Prism::KeywordHashNode) ? positional.pop : nil
      fail_at(node, "#{node.name} expects #{count} arguments") unless positional.size == count
      opts = {}
      hash&.elements&.each do |pair|
        fail_at(pair, "expected literal keyword") unless pair.is_a?(Prism::AssocNode)
        key = symbol(pair.key)
        fail_at(pair, "unsupported or duplicate option #{key}") unless allowed.include?(key) && !opts.key?(key)
        opts[key] = pair.value
      end
      [positional, opts]
    end

    def symbol(node)
      fail_at(node, "expected a lowercase symbol name") unless node.is_a?(Prism::SymbolNode) &&
        node.unescaped.match?(/\A[a-z][a-z0-9_]*\z/)
      node.unescaped
    end

    def string(node)
      fail_at(node, "expected a literal string") unless node.is_a?(Prism::StringNode)
      node.unescaped
    end

    def quote(value)
      '"' + value.codepoints.map { |c| c.between?(32, 126) && ![34, 92].include?(c) ? c.chr : "\\u{#{c.to_s(16)}}" }.join + '"'
    end

    def label(name) = name.split('_').map(&:capitalize).join(' ')
  end
end
