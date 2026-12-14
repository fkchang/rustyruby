CREATE TABLE tasks (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    status TEXT NOT NULL,
    search_title TEXT NOT NULL
);
-- #[toasty::breakpoint]
INSERT INTO tasks (id, title, status, search_title) VALUES
    (11, 'Sketch the task board', 'Done', 'sketch the task board'),
    (23, 'Review keyboard shortcuts', 'In progress', 'review keyboard shortcuts'),
    (38, 'Test live search', 'In progress', 'test live search'),
    (42, 'Write the search guide', 'To do', 'write the search guide'),
    (57, 'Review labels & contrast', 'To do', 'review labels & contrast');
