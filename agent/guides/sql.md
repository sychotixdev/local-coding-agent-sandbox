# SQL and Snowflake
The user runs every query in Snowflake. You test it here first.

- **Names** come from /projects/snowflake-schema: tables.csv, columns.csv, views.csv, and relationships.md for how tables join. If something is missing there, ask for it.
- **Test** on small made-up tables in DuckDB, with blanks, duplicates and keys without a match. Translate with `sqlglot.transpile(sql, read="snowflake", write="duckdb")`, and say which parts did not translate and were not tested.
- **Changed a query?** Run the old and new version on the same tables, for example with `datacompy.PandasCompare(old, new, join_columns=["id"]).report()`, and explain every difference.
- **Check:** `check` finds syntax mistakes in changed .sql files, and names that are not in columns.csv. For SQL inside Python or a notebook, save it as a file in /tmp and run `sql-check file.sql`. Fix what it reports, or say why it is wrong. It does not tell whether the result is right.
- Keep these tests in /tmp and show the result in your answer. They replace a test file, unless the project already has tests for its SQL.

## A query to get data from the user
Give one read-only query, and say what each possible result would mean. Ask for the least that answers the question: first counts and totals, then a few failing rows with only the needed columns, and names, emails and IDs masked. The user saves the result in `in\files\data`. Then run `open-data` to see it.
