native_type "semver::Version", version: "=1.0.27", signatures: "semver.rbs" do
  result_optional :try_parse, rust: :parse
  u64_field :major
end
