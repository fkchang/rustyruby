Choose a picture by the question. For system boundaries or dependencies use SlimGraphR architecture, for a handoff across actors use sequence, for measured comparisons use bar with units and a zero baseline. Prefer a table for exact lookup. Use Mermaid for free-form graphs or when requested. Show only supported facts, label estimates and avoid inventing timings. Keep diagrams small enough for the side panel. In canvas.dsl use the StreamWeaver diagram method directly (no require, app wrapper, SVG or external resources). Examples:

    diagram :architecture, title: 'Request path' do
      external :user, 'User'
      node :app, 'App', emphasis: true
      store :db, 'Records'
      flow :user, :app
      edge :app, :db, 'Read'
    end

    diagram :sequence, title: 'Lookup' do
      participant :app, 'App'
      participant :db, 'Records'
      message :app, :db, 'Read'
      message :db, :app, 'Result', dashed: true
    end

    diagram :bar, title: 'Example', unit: 'tasks' do
      scale min: 0, max: 10
      category :open, 'Open', 3
      category :closed, 'Closed', 7
    end
