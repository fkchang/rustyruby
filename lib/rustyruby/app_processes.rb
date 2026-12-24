require_relative "app_parallel"

module RustyRuby
  module AppProcesses
    include AppParallel
    LIBRARIES = %w[open3 parallel].freeze

    def capture_assignment(node, env)
      return unless node.is_a?(Prism::MultiWriteNode)
      call = node.value
      return unless library_call?(call, :Open3, :capture2, "open3")
      targets = node.lefts
      reject(node, "capture2 expects output and status locals") unless targets.size == 2 &&
        !node.rest && node.rights.empty? && targets.all? { |t| t.is_a?(Prism::LocalVariableTargetNode) }
      reject(call, "capture2 expects an executable and separate arguments") unless args(call).size >= 2 && !call.block
      argv = args(call).map do |arg|
        type, value = owned(arg, env)
        reject(arg, "expected a String process argument") unless type == :string
        value
      end
      names = targets.map(&:name)
      reject(node, "capture2 requires distinct output and status locals") if names.uniq.size != 2
      bindings = names.zip([:string, :process_status]).map do |name, type|
        reject(node, "incompatible local reassignment") if env.key?(name) && env[name] != type
        binding = env.key?(name) ? var(name) : "let mut #{var(name)}"
        env[name] = type
        binding
      end
      mark(node, <<~RUST)
        let r2r_output = std::process::Command::new(#{argv.shift}).args([#{argv.join(', ')}])
            .stderr(std::process::Stdio::inherit()).output().expect("could not start subprocess");
        #{bindings.first} = String::from_utf8(r2r_output.stdout).expect("expected UTF-8 subprocess output");
        #{bindings.last} = r2r_output.status;
      RUST
    end

    def library_call?(node, constant, method, feature)
      node.is_a?(Prism::CallNode) && node.receiver.is_a?(Prism::ConstantReadNode) &&
        node.receiver.name == constant && node.name == method && @features.include?(feature)
    end

    def parallel_map(node, env)
      return unless library_call?(node, :Parallel, :map, "parallel")
      collection, kwargs = args(node)
      option = kwargs.elements.first if kwargs.is_a?(Prism::KeywordHashNode) && kwargs.elements.one?
      reject(node, "expected Parallel.map(collection, in_threads: positive integer)") unless args(node).size == 2 &&
        option.is_a?(Prism::AssocNode) && option.key.is_a?(Prism::SymbolNode) && option.key.unescaped == "in_threads" &&
        option.value.is_a?(Prism::IntegerNode) && (1..65535).cover?(option.value.value)
      type, source = borrowing(collection, env)
      reject(collection, "Parallel.map requires a typed Array") unless type.is_a?(Array) && type.first == :vec && type.last
      check_parallel_type(collection, type.last, "input element")
      names, body = block_parts(node, 1)
      reject(node, "expected one expression in Parallel.map block") unless body.one?
      check_parallel_captures(node.block, env)
      inner = env.merge(names.first => [:ref, type.last])
      result, value = result_iteration(node, env, inner, callback: true) { owned(body.first, inner) }
      reject(node, "Results and native errors cannot be collected into arrays yet") if affine_type?(result)
      check_parallel_type(body.first, result, "worker result")
      @runtime[:parallel_map] ||= <<~RUST
        fn r2r_parallel_map<T: Sync, U: Send + Sync>(items: &[T], limit: usize, job: impl Fn(&T) -> U + Sync) -> Vec<U> {
            let cursor = std::sync::atomic::AtomicUsize::new(0);
            let results: Vec<_> = items.iter().map(|_| std::sync::OnceLock::new()).collect();
            std::thread::scope(|scope| {
                for _ in 0..limit.min(items.len()) {
                    scope.spawn(|| loop {
                        let index = cursor.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                        let Some(item) = items.get(index) else { break };
                        results[index].set(job(item)).ok().unwrap();
                    });
                }
            });
            results.into_iter().map(|slot| slot.into_inner().unwrap()).collect()
        }
      RUST
      [[:vec, result], "r2r_parallel_map(#{source}, #{option.value.value}, |#{var(names.first)}| #{value})"]
    end
  end
end
