# Run: bin/ruby2rust run --plugin experiments/mass_deploy/bindings/timed_batch.rb experiments/mass_deploy/app.rb
# This sample simulates a deployment. Labs has its own deployment workflow.
batch 'Mass Deploy (TEST MODE)' do
  plan do
    sequential do
      phase 'admin', seconds: 2
    end
    parallel do
      phase 'billing-engine', seconds: 3
      phase 'marketing', seconds: 4
    end
  end

  view do
    note 'Labs deployed separately'
    table 'Service', 'Status', 'Elapsed'
    statuses 'pending', 'deploying', 'done'
    spinner 'Deploying'
    confirm 'Deploy all services?'
    success 'Deployment complete'
    cancelled 'Deployment cancelled'
  end

  keys do
    on_key 'y', :start
    on_key 'n', :cancel
    on_key 'q', :quit
  end
end
