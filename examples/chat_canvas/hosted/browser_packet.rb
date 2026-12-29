# Keep bulky DOM metadata and opt-in images off the terminal. MCP can read
# only validated, submitted batches belonging to its own journal.
require 'json'
require 'fileutils'
module BrowserPacket
  module_function

  def store(journal, id, notes)
    file = path(journal,id)
    FileUtils.mkdir_p(File.dirname(file), mode:0o700)
    File.open(file, 'wx', 0o600) { |io| io.write(JSON.generate(notes)) }
  end

  def read(journal, id)
    file = path(journal,id)
    return unless file && File.file?(file)
    JSON.parse(File.read(file)).flat_map do |note|
      image = note.delete('image')
      content = [{type:'text', text: JSON.generate(note)}]
      content << {type:'image', mimeType:'image/jpeg', data:image} if image
      content
    end
  end

  def path(journal, id)
    return unless id.is_a?(String) && /\A[0-9a-f]{16}\z/.match?(id)
    File.join(File.dirname(journal),'preview-notes',File.basename(journal,'.jsonl'),"#{id}.json")
  end
end
