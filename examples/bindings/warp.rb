# Route declarations are compile-time Ruby. At runtime Warp matches requests
# and invokes a statically typed Rust closure for the selected route.
program_entry :get, dependencies: {
  "warp" => {version: "=0.4.2", features: ["server"]},
  "tokio" => {version: "1", features: ["rt-multi-thread", "net"]},
  "percent-encoding" => "2"
} do |routes, compiler|
  filters = routes.map do |route|
    args = route.arguments&.arguments || []
    compiler.declaration_error(route, "get expects one literal path") unless
      args.one? && args.first.is_a?(Prism::StringNode)
    path = args.first.unescaped
    compiler.declaration_error(route, "route must start with /") unless path.start_with?("/")
    segments = path == "/" ? [] : path.delete_prefix("/").split("/", -1)
    captures = []
    filter = +"warp::any()"
    segments.each do |segment|
      if segment.match?(/\A:[a-zA-Z_][a-zA-Z_0-9]*\z/)
        compiler.declaration_error(route, "duplicate capture #{segment}") if captures.include?(segment)
        captures << segment
        filter << ".and(warp::path::param::<String>().map(|s: String| percent_encoding::percent_decode_str(&s).decode_utf8_lossy().into_owned()))"
      elsif segment.match?(/\A[a-zA-Z0-9._~-]+\z/)
        filter << ".and(warp::path(\"#{segment}\"))"
      else
        compiler.declaration_error(route, "unsupported route segment #{segment.inspect}")
      end
    end
    compiler.declaration_error(route, "Warp routes support at most 16 path captures") if captures.size > 16
    handler = compiler.typed_callback(route, arguments: Array.new(captures.size, :string), returns: :string)
    "#{filter}.and(warp::path::end()).and(warp::get()).map(#{handler}).boxed()"
  end
  chain = filters.first.dup
  filters.drop(1).each { |filter| chain << "\n.or(#{filter}).unify().boxed()" }
  items = <<~RUST
    fn routes() -> warp::filters::BoxedFilter<(String,)> {
        use warp::Filter;
        #{chain}
    }
  RUST
  startup = <<~RUST
    let start = || -> std::io::Result<()> {
        let port = std::env::var("PORT").unwrap_or_else(|_| "4567".into()).parse::<u16>()
            .map_err(|_| std::io::Error::new(std::io::ErrorKind::InvalidInput, "PORT must be a number from 0 to 65535"))?;
        let runtime = tokio::runtime::Builder::new_multi_thread().enable_all().build()?;
        runtime.block_on(async {
            let listener = tokio::net::TcpListener::bind(std::net::SocketAddr::from(([127, 0, 0, 1], port))).await?;
            eprintln!("Listening on http://{}", listener.local_addr()?);
            warp::serve(routes()).incoming(listener).run().await;
            Ok(())
        })
    };
    if let Err(error) = start() {
        eprintln!("warp: {error}");
        std::process::exit(1);
    }
  RUST
  [items, startup]
end
