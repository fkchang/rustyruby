module RustyRuby
  module AppRuntimeDiagnostics
    def runtime_site(node)
      return rust_string("") unless @persistent_locals && !@source_origins.key?(node)
      site = node.is_a?(Prism::CallNode) && node.message_loc || node.location
      rust_string("R2R_SITE:#{site.start_offset}:")
    end

    def checked_runtime_value(node, code, message)
      "(#{code}).unwrap_or_else(|| panic!(\"{}{}\", #{runtime_site(node)}, #{rust_string(message)}))"
    end
  end
end
