# frozen_string_literal: true

require "json"
require_relative "receiver_methods"

module RustyRuby
  # ReceiverMethods is shared with the REPL. A method name means some
  # supported shape exists, not that every Ruby overload is implemented.
  module Catalog
    TYPES = {
      "Array" => [[:vec, :int], [:vec, :string], [:vec, :bool]],
      "Hash" => [[:hash, :string, :int, false]], "Set" => [[:set, :int]],
      "Range" => [[:range, :inclusive]], "Enumerator" => [[:enumerator, nil, nil, nil, 1]],
      "String" => [:string], "Integer" => [:int], "Float" => [:float],
      "Boolean" => [:bool], "Symbol" => [:symbol], "Time" => [:time], "Date" => [:date]
    }.freeze
    OPERATORS = {"Array" => %w[<< [] []=], "Hash" => %w[[] []=]}.freeze
    ASCII = 'For ASCII-only lowercasing use text.tr("A-Z", "a-z").'
    PREFIX = 'For a leading minus use text.delete_prefix("-").'
    DETAILS = {
      "Array#include?" => ["(T) -> Boolean", "String, Integer, Boolean or UnsignedInteger. The argument can type an empty array.", 'seen = []; puts seen.include?("Ada")'],
      "Array#<<" => ["(T) -> Array<T>", "Append an element of the same type.", 'seen = []; seen << "Ada"; puts seen.length'],
      "Array#push" => ["(T, ...) -> Array<T>", "All items must have the same element type.", 'seen = []; seen.push(3); puts seen.length'],
      "Array#each" => ["{ |item| ... }", "A later direct append can establish the type of an empty local.", 'items = []; items.each { |n| puts n }; items << 4; puts items.length'],
      "Array#first" => ["() -> Optional<T>", "Check for a missing result before using the item.", 'puts [2, 3].first || 0'],
      "Array#last" => ["() -> Optional<T>", "An empty array returns nil. Check for a missing result.", 'puts [1, 2].last || 0'],
      "Array#[]" => ["(Integer) -> Optional<T>", "Use one integer index.", 'puts [2, 3][0] || 0'],
      "Hash#[]" => ["(K) -> Optional<V>", "Without a default, missing keys return nil. A later direct store can supply V.", 'h = {}; puts h["a"] || 0; h["a"] = 1'],
      "Hash#[]=" => ["(K, V) -> V", "Use consistent keys and values. Data values with scalar fields are supported.", 'h = {}; h["a"] = 1; puts h.fetch("a")'],
      "Hash#key?" => ["(K) -> Boolean", "An empty local needs a value type from a store or declaration.", 'h = {}; puts h.key?("a"); h["a"] = 1'],
      "Hash#fetch" => ["(K, V) -> V", "A fallback supplies the missing value. With one argument a missing key raises.", 'h = {"a" => 1}; puts h.fetch("b", 0)'],
      "String#downcase" => ["() -> String", "No options. #{ASCII}", 'puts "Ada".downcase'],
      "String#tr" => ["(String, String) -> String", "Two strings, no block.", 'puts "ABC".tr("A-Z", "a-z")'],
      "String#delete_prefix" => ["(String) -> String", "Removes one literal prefix if present.", 'puts "-word".delete_prefix("-")'],
      "String#[]" => [nil, "String slicing is unsupported. #{PREFIX}", nil]
    }.freeze

    module_function

    def index
      TYPES.to_h do |name, types|
        methods = types.flat_map { |type| ReceiverMethods.for(type, {}) }
        [name, (methods + OPERATORS.fetch(name, [])).uniq.sort]
      end
    end

    def lookup(query)
      return {receivers: index} unless query
      receiver, method = query.split("#", 2)
      methods = index.fetch(receiver) { raise ArgumentError, "unknown receiver #{receiver.inspect}. Run rustyrb catalog" }
      return {receiver: receiver, methods: methods} unless method
      unless methods.include?(method) || DETAILS.key?(query)
        raise ArgumentError, "#{query} is not indexed. Run rustyrb catalog #{receiver}"
      end
      signature, limits, example = DETAILS[query]
      {id: query, supported: methods.include?(method), signature: signature, limits: limits, example: example}
    end

    def text(row)
      return row[:receivers].map { |name, names| "#{name}: #{names.join(' ')}" }.join("\n") if row[:receivers]
      return "#{row[:receiver]}: #{row[:methods].join(' ')}" if row[:methods]
      status = row[:supported] ? "supported subset" : "unsupported"
      [[row[:id], row[:signature], "(#{status})"].compact.join(" "), row[:limits], row[:example]].compact.join("\n")
    end

    def call(arguments)
      json = arguments.delete("--json")
      raise ArgumentError, Commands::HELP.fetch("catalog") if arguments.size > 1 || arguments.first&.start_with?("-")
      data = lookup(arguments.first)
      puts(json ? JSON.generate({version: 1, **data}) : text(data))
    end
  end
end
