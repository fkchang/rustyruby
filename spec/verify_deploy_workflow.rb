require_relative "../experiments/mass_deploy/verify_deploy_workflow"

DeployWorkflowChecks.verify if $PROGRAM_NAME == __FILE__
