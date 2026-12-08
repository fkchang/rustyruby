module SystemList
  Result = Struct.new(:deploy, :elsewhere_note, :unrecognized_note, :spoken_note)

  def self.classify(title)
    return Result.new([], "", "", "") if title.include?("  deploy")

    unknown = if ENV["FAKE_NOTE_MODE"] == "long"
      "Unrecognized, NOT deployed (typo or new component? add to configuration.yml or deployed_elsewhere.yml): mystery"
    else
      "Unrecognized, NOT deployed: mystery"
    end
    systems = title.include?("worker x") ? ["admin", "billing-engine", "worker-x"] : ["admin", "billing-engine"]
    Result.new(systems,
      "Deployed elsewhere: labs (deployed separately)",
      unknown,
      "Deployed elsewhere: labs. Unrecognized, not deployed: mystery")
  end

  def self.cms_skipped?(title)
    title.include?("cms")
  end
end
