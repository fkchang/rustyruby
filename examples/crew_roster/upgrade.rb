# Explicit one-time upgrade for the original four-column native Crew Roster.
# This migration describes a historical schema, independent of future fields.
require "open3"

abort "Usage: ruby #{$PROGRAM_NAME} EXISTING_CREW.sqlite" unless ARGV.one?
path = File.expand_path(ARGV.first)
abort "Missing database: #{path}" unless File.file?(path)

sql = <<~SQL
  BEGIN IMMEDIATE;
  CREATE TEMP TABLE check_roster (
    valid INTEGER NOT NULL CONSTRAINT expected_four_column_crew_members CHECK (valid = 1)
  );
  INSERT INTO check_roster SELECT
    EXISTS (SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = 'crew_members')
    AND count(*) = 4 AND sum(hidden) = 0 AND sum(
      (name = 'id' AND upper(type) = 'INTEGER' AND pk = 1) OR
      (name IN ('name', 'role') AND upper(type) = 'TEXT' AND "notnull" AND pk = 0) OR
      (name = 'hours' AND upper(type) = 'INTEGER' AND "notnull" AND pk = 0)
    ) = 4
  FROM pragma_table_xinfo('crew_members');
  ALTER TABLE crew_members ADD COLUMN department TEXT NOT NULL DEFAULT 'Unassigned';
  COMMIT;
SQL
_, error, status = Open3.capture3("sqlite3", "-batch", "-bail", "-init", File::NULL, path, stdin_data: sql)
unless status.success?
  abort "Expected a four-column Crew Roster. No upgrade applied." if error.include?("expected_four_column_crew_members")
  abort error
end
puts "Added department to #{path}. Existing members start in Unassigned."
