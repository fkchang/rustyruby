require_relative "../experiments/mass_deploy/verify_mass_deploy"

MassDeployChecks.verify if $PROGRAM_NAME == __FILE__
