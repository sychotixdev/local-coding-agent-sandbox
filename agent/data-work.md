# Data work
`data-python` is a Python with pandas, numpy, matplotlib, jupyter, pandera, duckdb, sqlglot, datacompy, openpyxl, formualizer and markitdown. Use it to analyse and check. A project's own code uses the project's environment, so do not import these there unless the project already depends on them.

## Questions about data
- First run `data-check FILE...` on all the files you use, together. It finds double rows, days without rows, dates and names written in different ways, and joins that repeat rows. Say in your answer what you did about each hint that matters. For double rows, give the total with and without them.
- /projects/snowflake-schema/kpis.md, if it exists, says how each KPI is calculated. Use it, and say so. If a KPI there has the status "conflict", show both results.
- If the question can mean different things that give different numbers, ask the user with `question` before you calculate.
- If the data cannot answer the question, say so first, and say what is missing. Do not answer another question in its place.

## SQL and Snowflake
- Never guess table or column names. Look in /projects/snowflake-schema: tables.csv, columns.csv, views.csv, and relationships.md for how tables join. If something is missing there, ask for it.
- You cannot query Snowflake. Test SQL on small made-up tables in DuckDB: translate it with `sqlglot.transpile(sql, read="snowflake", write="duckdb")`. Include blanks, duplicates and keys without a match. Say which parts did not translate and were not tested.
- `check` compares changed .sql files with columns.csv, and reports syntax mistakes and names that do not exist. Fix what it reports. If you are sure that it is wrong, say why. Do the same for SQL inside Python or a notebook: save it as a file in /tmp and run `sql-check file.sql`. It does not tell whether the result is right.
- For a change to a query, run the old and new version on the same tables and compare them, for example with `datacompy.PandasCompare(old, new, join_columns=["id"]).report()`. Explain every difference.
- Keep these checks in /tmp and show the result in your answer. They replace a test file, unless the project already has tests for its SQL.

## When you need real data
Give the user one read-only query to run, and say what each possible result would mean. Ask for the least that answers the question: first counts and totals, then a few failing rows with only the needed columns, and names, emails and IDs masked. The user saves the result in `in\files\data`. Then run `open-data` to see it: this closes the internet for the session.
Give the user files with results through `save-result`, never through the project.
Never copy rows or values from /in/files/data or /results into project files, tests or documents. Make up test data instead.

## Models that predict something, such as churn
- Judge a model only on rows that it was not trained on. This also goes for how well its probabilities fit.
- Save four files with `save-result`, so that a later session can go on with it: NAME-scores.csv, NAME-model.joblib, NAME-train.py (the whole script, with a fixed random seed) and NAME-notes.txt (what is predicted, for which period, from which file and columns, what you left out and why, and the score).
- To use a model again, first read its notes and script in /results. Then load the saved model, and do not train a new one unless the user asks. If it does not load, run the script again and say so.

## Excel formulas
Test every formula you write or change. Build a small workbook with openpyxl, work out the expected answers separately, and compare:
`formualizer.load_workbook("/tmp/t.xlsx").evaluate_cell("Sheet1", row, column)`
- openpyxl needs prefixes for newer functions: `_xlfn.XLOOKUP`, `_xlfn.LET` with `_xlpm.name` for its names, `_xlfn._xlws.FILTER`. Leave them out of the formula you give the user.
- Do not save over the user's workbook: that can lose charts and other features. Give the formula and the cell to paste it in, and tell the user to check it in Excel.

## Files, notebooks and charts
- Read Word, PDF, PowerPoint and Excel files with `data-python -m markitdown file`.
- Run a notebook with `data-python -m jupyter nbconvert --to notebook --execute --output-dir /tmp file.ipynb`.
- Save charts as PNG files. You cannot open a window. With real data, make them in /tmp and use `save-result`.
