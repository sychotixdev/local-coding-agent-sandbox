---
name: sql-snowflake
description: Write, change or check SQL for Snowflake, also inside Python or a notebook, or give the user a query to run.
---
# SQL and Snowflake
The user runs every query in Snowflake.

1. **Names** come from {{PROJECTS}}\snowflake-schema: tables.csv, columns.csv, views.csv, and relationships.md for how tables join. If something is missing there, ask for it.
2. **Write** the query to its file.
3. **Check** it: `check` finds syntax mistakes in changed .sql files, and names that are not in columns.csv. For SQL inside Python or a notebook, save it as a file in {{AGENT_DIR}}\temp and run `sql-check file.sql`. Fix what it reports, or say why it is wrong.
4. A new query is now done. Say in one line that it was checked for syntax and names, and that the result was not tested.

**Changed an existing query?** Also run the old and new version in DuckDB on the same few made-up rows, and explain every difference. Do the same when the user asks for a test of a new query. Translate with `sqlglot.transpile(sql, read="snowflake", write="duckdb")`, and say which parts did not translate. Keep this in {{AGENT_DIR}}\temp, unless the project already has tests for its SQL.

## A query to get data from the user
Give one read-only query, and say what each possible result would mean. Ask for the least that answers the question: first counts and totals, then a few failing rows with only the needed columns, and names, emails and IDs masked. The user saves the result in {{AGENT_DIR}}\data. Then run `open-data` to see it.
