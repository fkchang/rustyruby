# Virtual record list

This adapter delegates row layout and scrolling to GPUI Kit's VirtualList.
It accepts a row count and a renderer for a requested range. The host supplies
the matching records and selection state. The adapter retains separate scroll
positions for the unfiltered list and current search.

Run `rustyrb component check .` from this directory. Its native test scrolls
through 10,000 rows and checks the rendered range and retained offset.
