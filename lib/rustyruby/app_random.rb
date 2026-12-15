module RustyRuby
  module AppRandom
    RUNTIME = <<~'RUST'
      use rand::{Rng as _, SeedableRng as _};
      use rand::seq::SliceRandom as _;
      #[allow(dead_code)]
      #[derive(Clone)]
      struct R2rRandom(std::rc::Rc<std::cell::RefCell<rand_chacha::ChaCha8Rng>>);
      #[allow(dead_code)]
      impl R2rRandom {
          fn seeded(seed: i64) -> Self { Self(std::rc::Rc::new(std::cell::RefCell::new(rand_chacha::ChaCha8Rng::seed_from_u64(seed as u64)))) }
          fn entropy() -> Self { Self(std::rc::Rc::new(std::cell::RefCell::new(rand_chacha::ChaCha8Rng::from_entropy()))) }
          fn float(&self) -> f64 { self.0.borrow_mut().gen::<f64>() }
          fn integer(&self, upper: i64) -> i64 { self.0.borrow_mut().gen_range(0..upper) }
          fn shuffle<T>(&self, values: &mut [T]) { values.shuffle(&mut *self.0.borrow_mut()); }
          fn choose<T: Clone>(&self, values: &[T]) -> Option<T> { values.choose(&mut *self.0.borrow_mut()).cloned() }
          fn sample_indices(&self, len: usize, count: usize) -> Vec<usize> {
              if count == 0 { return Vec::new(); }
              rand::seq::index::sample(&mut *self.0.borrow_mut(), len, count).into_vec()
          }
      }
    RUST

    def random_expr(call, env)
      return unless call.is_a?(Prism::CallNode)
      return random_new(call, env) if call.name == :new && call.receiver.is_a?(Prism::ConstantReadNode) && call.receiver.name == :Random
      return random_draw(call, env) if call.name == :rand && (!call.receiver || random_receiver?(call.receiver, env))
      return array_random(call, env) if call.receiver && %i[sample shuffle].include?(call.name)
      nil
    end

    private

    def random_dependencies
      @dependencies['rand'] ||= '=0.8.8'
      @dependencies['rand_chacha'] ||= '=0.3.1'
      @runtime[:random] = RUNTIME
    end

    def random_receiver?(node, env)
      type, = expr(node, env)
      type == :random || type == [:ref, :random]
    end

    def random_new(call, env)
      reject(call, 'Random.new accepts zero or one Integer seed and no block') unless args(call).size <= 1 && !call.block
      seed = nil
      if args(call).one?
        type, seed = owned(args(call).first, env)
        type_mismatch(args(call).first, :int, type, context: 'Random seed') unless type == :int
      end
      random_dependencies
      [:random, seed ? "R2rRandom::seeded(#{seed})" : 'R2rRandom::entropy()']
    end

    def random_draw(call, env)
      reject(call, 'rand accepts zero or one positive Integer bound and no block') unless args(call).size <= 1 && !call.block
      source = owned(call.receiver, env).last if call.receiver
      bound = nil
      if args(call).one?
        type, bound = owned(args(call).first, env)
        type_mismatch(args(call).first, :int, type, context: 'rand bound') unless type == :int
      end
      random_dependencies
      if source
        return [:float, "(#{source}).float()"] unless bound
        return [:int, "{ let r2r_rng = #{source}; let r2r_bound = #{bound}; if r2r_bound <= 0 { panic!(\"{}rand bound must be positive\", #{runtime_site(call)}); } r2r_rng.integer(r2r_bound) }"]
      end
      return [:float, 'rand::thread_rng().gen::<f64>()'] unless bound
      [:int, "{ let r2r_bound = #{bound}; if r2r_bound <= 0 { panic!(\"{}rand bound must be positive\", #{runtime_site(call)}); } rand::thread_rng().gen_range(0..r2r_bound) }"]
    end

    def array_random(call, env)
      reject(call, "#{call.name} does not take a block") if call.block
      type, source = owned(call.receiver, env)
      return unless type.is_a?(Array) && type.first == :vec
      reject(call.receiver, "#{call.name} requires a fully typed Array") unless type.last
      values = args(call).dup
      keyword = values.pop if values.last.is_a?(Prism::KeywordHashNode)
      reject(call, "#{call.name} accepts #{call.name == :sample ? 'zero or one Integer count' : 'no positional arguments'} and optional random: rng") if values.size > (call.name == :sample ? 1 : 0)
      count = nil
      if values.one?
        count_type, count = owned(values.first, env)
        type_mismatch(values.first, :int, count_type, context: 'sample count') unless count_type == :int
      end
      rng = random_keyword(env, keyword)
      random_dependencies
      setup = rng ? "let r2r_rng = #{rng};" : 'let mut r2r_rng = rand::thread_rng();'
      chooser = rng ? 'r2r_rng.choose(&r2r_values)' : 'r2r_values.choose(&mut r2r_rng).cloned()'
      return [[:option, type.last], "{ let r2r_values = #{source}; #{setup} #{chooser} }"] if call.name == :sample && !count
      limit = count ? "let r2r_count = #{count}; if r2r_count < 0 { panic!(\"{}sample count cannot be negative\", #{runtime_site(call)}); }" : ''
      if count
        indices = rng ? 'r2r_rng.sample_indices(r2r_values.len(), r2r_take)' : 'rand::seq::index::sample(&mut r2r_rng, r2r_values.len(), r2r_take).into_vec()'
        return [type, "{ let r2r_values = #{source}; #{limit} #{setup} let r2r_take = usize::try_from(r2r_count).unwrap_or(usize::MAX).min(r2r_values.len()); if r2r_take == 0 { Vec::new() } else { #{indices}.into_iter().map(|r2r_index| r2r_values[r2r_index].clone()).collect::<Vec<_>>() } }"]
      end
      shuffle = rng ? 'r2r_rng.shuffle(&mut r2r_values)' : 'r2r_values.shuffle(&mut r2r_rng)'
      [type, "{ let mut r2r_values = #{source}; #{setup} #{shuffle}; r2r_values }"]
    end

    def random_keyword(env, keyword)
      return nil unless keyword
      reject(keyword, 'expected only random: rng') unless keyword.elements.one?
      pair = keyword.elements.first
      reject(keyword, 'expected only random: rng') unless pair.is_a?(Prism::AssocNode) && pair.key.is_a?(Prism::SymbolNode) && pair.key.unescaped == 'random'
      type, rng = owned(pair.value, env)
      type_mismatch(pair.value, :random, type, context: 'random: option') unless type == :random
      rng
    end
  end
end
