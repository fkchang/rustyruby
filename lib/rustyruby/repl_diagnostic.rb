module RustyRuby
  module ReplDiagnostic
    LABELS = Unsupported::LABELS

    def self.render(error, source, path, submission)
      reason = error.detail
      line = error.line if error.path == path || error.path == "session"
      if !line && (match = reason.match(/\A(?:#{Regexp.escape(path)}|session):(\d+):\s*(.*)\z/m))
        line, reason = match[1].to_i, match[2]
      end
      reason = reason.sub(/\A#{Regexp.escape(path)}:\s*/, "")
      reason = reason.gsub(/__r2r_repl_result_\d+(?:_receiver)?/, "_")
      heading = "#{LABELS.fetch(error.kind, 'Unsupported feature')}: #{reason}"
      if source && line
        origin = source.origins[error.offset] if error.offset
        origin ||= source.origin_at_line(line)
      end
      return heading unless origin

      message = "session:#{origin.line} (submission #{origin.submission}): #{heading}\n  #{origin.line} | #{origin.text}"
      message += "\n  Triggered while checking submission #{submission}." if origin.submission != submission
      message
    end
  end
end
