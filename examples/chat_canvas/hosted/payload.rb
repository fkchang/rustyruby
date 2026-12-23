# Only the subset of JSON Schema used by the local publish tool is supported.
# Unknown types fail closed. Do not trust client-side tool validation.
module Payload
  MAX_BYTES = 100_000
  MAX_TEXT = 8_000
  module_function

  def valid?(schema, value)
    types = Array(schema.fetch('type'))
    return types.include?('null') if value.nil?
    return false if schema.key?('enum') && !schema['enum'].include?(value)

    case types.first
    when 'object' then object?(schema, value)
    when 'array' then array?(schema, value)
    when 'boolean' then value == true || value == false
    when 'string'
      value.is_a?(String) && value.size.between?(schema.fetch('minLength', 0), schema.fetch('maxLength', MAX_TEXT))
    else false
    end
  end

  def object?(schema, value)
    return false unless value.is_a?(Hash)
    return false unless (schema.fetch('required') - value.keys).empty?
    fields = schema.fetch('properties')
    value.all? { |key, item| fields.key?(key) && valid?(fields[key], item) }
  end

  def array?(schema, value)
    value.is_a?(Array) && value.size.between?(schema.fetch('minItems', 0), schema.fetch('maxItems')) &&
      value.all? { |item| valid?(schema.fetch('items'), item) }
  end
end
