# Generated from the shared resource.
module CrewRosterFields
  TABLE = "crew_members"
  SAMPLE_FILE = "sample_crew.csv"
  RECORD_LABEL = "crew member"
  COLLECTION_LABEL = "roster"
  FIELDS = [[:name, :string], [:role, :string], [:department, :string], [:hours, :integer]].freeze
  SQL = {create: "INSERT INTO \"crew_members\" (\"name\", \"role\", \"department\", \"hours\") VALUES (?, ?, ?, ?)", read: "SELECT \"id\", \"name\", \"role\", \"department\", \"hours\" FROM \"crew_members\" ORDER BY \"id\"", update: "UPDATE \"crew_members\" SET \"name\" = ?, \"role\" = ?, \"department\" = ?, \"hours\" = ? WHERE \"id\" = ? AND \"name\" COLLATE BINARY = ? AND \"role\" COLLATE BINARY = ? AND \"department\" COLLATE BINARY = ? AND \"hours\" = ?", delete: "DELETE FROM \"crew_members\" WHERE \"id\" = ? AND \"name\" COLLATE BINARY = ? AND \"role\" COLLATE BINARY = ? AND \"department\" COLLATE BINARY = ? AND \"hours\" = ?"}.freeze
  REPORT = true
end
