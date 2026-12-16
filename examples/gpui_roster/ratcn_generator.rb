require "erb"

module CrewRosterRatcn
  def self.render(resource)
    fields = resource.fields
    computed = resource.computed_fields
    names = (fields + computed).map(&:name)
    model = resource.model
    members = ([:id] + names).map(&:inspect).join(", ")
    metadata = fields.map { |field| [field.name, field.type] }
    policy = resource.actions
    raise ArgumentError, "deletion requires confirmation" if policy.include?(:delete) && !resource.confirm?(:delete)
    sql = policy.to_h { |action| [action, resource.sql_for(action)] }
    template = File.read(File.join(__dir__, "ratcn_app.rb.erb"))
    app = ERB.new(template, trim_mode: "-").result_with_hash(fields: fields, computed: computed, model: model,
      create: policy.include?(:create), update: policy.include?(:update), delete: policy.include?(:delete),
      confirm_delete: resource.confirm?(:delete))
    {
      "schema.rb" => resource.schema_rb,
      "sample_crew.csv" => resource.csv,
      "app.rb" => app,
      "crew_member.rb" => "# Generated from the shared Crew Roster resource.\n#{model} = Data.define(#{members})\n",
      "gems/crew_roster_store/rustyruby/fields.rb" =>
        "# Generated from the shared Crew Roster resource.\nmodule CrewRosterFields\n  TABLE = #{resource.table.inspect}\n  FIELDS = #{metadata.inspect}.freeze\n  SQL = #{sql.inspect}.freeze\nend\n"
    }
  end
end
