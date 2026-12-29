# Data work
Read the guide in /in/files/team/guides before you start on one of these:
- **sql.md**: write, change or check SQL, also inside Python or a notebook, or give the user a query to run.
- **excel.md**: write or change an Excel formula or workbook.
- **models.md**: train a model that predicts something, such as churn, or use an earlier one.

## Questions about data
- First run `data-check FILE...` on all the files you use, together. Say in your answer what you did about each hint that matters. For double rows, give the total with and without them.
- /projects/snowflake-schema/kpis.md, if it exists, says how each KPI is calculated. Use it, and say so. For a KPI with the status "conflict", show both results.
- If the question can mean different things that give different numbers, ask the user with `question` before you calculate.
- If the data cannot answer the question, start your answer with that, and with what is missing.

## Files, notebooks and charts
- Read Word, PDF, PowerPoint and Excel files with `data-python -m markitdown file`.
- Run a notebook with `data-python -m jupyter nbconvert --to notebook --execute --output-dir /tmp file.ipynb`.
- Save charts as PNG files, because you cannot open a window.
