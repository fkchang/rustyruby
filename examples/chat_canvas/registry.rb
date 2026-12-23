require 'digest'
require 'json'
require 'net/http'
require_relative 'source_gems'

# Check the version API first. Missing files on the downloads CDN can
# return the same HTTP status as a denied request.
class Registry
  def initialize(base = 'https://rubygems.org')
    @base = base
  end

  def fetch(name, directory)
    version = SourceGems::VERSIONS.fetch(name)
    metadata = get("/api/v2/rubygems/#{name}/versions/#{version}.json")
    return if metadata.is_a?(Net::HTTPNotFound)

    metadata.value
    spec = JSON.parse(metadata.body)
    expected = SourceGems::CHECKSUMS.fetch(name)
    raise "Unexpected RubyGems release for #{name} #{version}" unless
      spec.values_at('name','version','sha') == [name,version,expected]

    download("#{name}-#{version}.gem", expected, directory)
  end

  private

  def get(path)
    uri = URI("#{@base}#{path}")
    Net::HTTP.start(uri.host,uri.port,use_ssl:uri.scheme=='https',open_timeout:10,read_timeout:30) do |http|
      http.get(uri.request_uri)
    end
  end

  def download(filename, expected, directory)
    response = get("/gems/#{filename}")
    response.value
    raise "Checksum mismatch for #{filename}" unless Digest::SHA256.hexdigest(response.body) == expected

    path = File.join(directory,filename)
    File.binwrite(path,response.body)
    path
  end
end
