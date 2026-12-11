require_relative "../../lib/rustyruby/commands"

module WarpChecks
  ROOT = File.expand_path("../..", __dir__)
  PLUGIN = File.join(ROOT, "experiments/warp/binding.rb")

  def self.verify
    Dir.mktmpdir("rustyruby-warp") do |dir|
      app = File.join(dir, "app.rb")
      FileUtils.cp(File.join(ROOT, "experiments/warp/hello.rb"), dir)
      File.write(app, <<~'RUBY_SOURCE')
        require_relative 'hello'
        def describe(left, right)
          "#{left} / #{right}"
        end
        get '/' do
          'home'
        end
        get '/compare/:first/:second' do |a, b|
          label = describe(a, b)
          "Result: #{label}"
        end
      RUBY_SOURCE
      compiled = RustyRuby::Commands.program(app, plugins: [PLUGIN])
      source = RustyRuby::Commands.write_cargo_project(compiled, dir)
      File.open(File.join(dir, "Cargo.toml"), "a") do |f|
        f.puts "", "[dev-dependencies.warp]", 'version = "=0.4.2"', 'features = ["test"]'
      end
      File.open(source, "a") do |f|
        f.puts <<~'RUST'
          #[test]
          fn requests() {
              tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap().block_on(async {
                  let app = routes();
                  for (method, path, status, body) in [
                      ("GET", "/", 200, "home"),
                      ("GET", "/hello/Forrest", 200, "Hello, Forrest!"),
                      ("GET", "/hello/Ada%20%26%20Bo", 200, "Hello, Ada & Bo!"),
                      ("GET", "/compare/a/b", 200, "Result: a / b"),
                      ("POST", "/hello/Forrest", 405, ""),
                      ("GET", "/hello", 404, ""),
                      ("GET", "/hello/Forrest/extra", 404, ""),
                      ("GET", "/missing", 404, ""),
                  ] {
                      let response = warp::test::request().method(method).path(path).reply(&app).await;
                      assert_eq!(response.status().as_u16(), status, "{method} {path}");
                      if status == 200 { assert_eq!(response.body().as_ref(), body.as_bytes()); }
                  }
              });
          }
        RUST
      end
      out, err, status = Open3.capture3("cargo", "test", "--quiet", "--manifest-path", File.join(dir, "Cargo.toml"))
      raise "Warp request tests failed: #{out}#{err}" unless status.success?

      long_path = (1..17).map { |i| "/:p#{i}" }.join
      {"get '#{long_path}' do\n  'ok'\nend" => "at most 16 path captures",
       "get '/bad/*' do\n  'ok'\nend" => "unsupported route segment",
       "get '/bad' do |extra|\n  extra\nend" => "more parameters",
       "get '/bad' do\n  123\nend" => "handler must return string"}.each do |ruby, message|
        File.write(app, ruby)
        begin
          RustyRuby::Commands.program(app, plugins: [PLUGIN])
        rescue RustyRuby::Unsupported => e
          raise unless e.message.include?(app) && e.message.include?(message)
        else
          raise "invalid route accepted: #{ruby}"
        end
      end
    end
    puts "Warp passed 8 in-process HTTP requests and Ruby diagnostic checks."
  end
end

WarpChecks.verify
