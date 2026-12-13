rust_import "itoa::VaultMath", as: :VaultMath

# VaultMath is our local Rust function in the trusted plugin, not an itoa API.
# fn r2r_vault_double(entry: i64) -> i64 { entry * 2 }
describe "Vault code arithmetic" do
  it "doubles the entry in Rust" do
    _(VaultMath.double(21)).must_equal 42
  end

  it "preserves zero" do
    _(VaultMath.double(0)).must_equal 0
  end
end
