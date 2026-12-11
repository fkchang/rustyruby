module GpuiSpike
  module Resources
    def resource_fields
      @resources.keys.map do |name|
        "resource_#{name}: LatestRows, task_#{name}: Option<Task<()>>,"
      end.join
    end

    def resource_initializers
      @resources.keys.map do |name|
        "resource_#{name}: LatestRows::default(), task_#{name}: None,"
      end.join
    end

    def resource_refresh
      @resources.map do |name, node|
        _, opts = options(node, 1, ['watch'], block: true)
        fail_at(node, 'resource requires watch: state') unless opts['watch']
        watched = symbol(opts['watch'])
        state!(node, watched, :string)
        callback = @compiler.typed_callback(node, arguments: [:string], returns: [:vec, :string])
        selection = @selections[name]
        reconcile = if selection
          "if !this.resource_#{name}.value.contains(&this.model.s_#{selection}) { this.model.s_#{selection}.clear(); }"
        end
        <<~RUST
          if let Some(revision) = self.resource_#{name}.begin(self.model.s_#{watched}.clone()) {
            self.task_#{name} = None;
            let input = self.model.s_#{watched}.clone();
            self.task_#{name} = Some(cx.spawn(async move |this, cx| {
              cx.background_executor().timer(std::time::Duration::from_millis(150)).await;
              let rows = cx.background_spawn(async move { (#{callback})(input) }).await;
              let _ = this.update(cx, |this, cx| {
                if this.resource_#{name}.finish(revision, rows) { #{reconcile} cx.notify(); }
              });
            }));
          }
        RUST
      end.join
    end
  end
end
