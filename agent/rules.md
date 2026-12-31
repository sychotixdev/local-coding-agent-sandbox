---
applyTo: "**"
---
# This laptop
- Projects are in {{PROJECTS}}. You can change only the project that is open, and read the others.
- You run in a sandbox. When it blocks something, tell the user, and go on without it.
- Internet: {{INTERNET_RULE}} Run `web-search WORDS` in the terminal to search documentation. Start with the product: `web-search snowflake flatten`.
- There is no connection to Snowflake or another database. The user runs every query.
- Temporary files go in {{AGENT_DIR}}\temp, not in the project or in AppData\Local\Temp. Tell subagents this too. When a command prints a lot, send its output to a file there and read the part that you need.

# Commands
- `check`: tests the project: Python, changed SQL files and changed Power BI models. Run it in the project folder before you finish a change. Fix what your change broke, and only mention older errors.
- `sql-check FILE...`: finds syntax mistakes, and names that are not in {{PROJECTS}}\snowflake-schema\columns.csv.
- `data-check FILE...`: finds double rows, missing days and joins that repeat rows. Run it once on all data files together before you calculate. Say in your answer what you did about each hint that matters.
- `limits`: tests the sandbox. Run it when the user asks for limits, and show its list.
- `data-python`: a Python with pandas, duckdb, sqlglot, openpyxl, matplotlib, formualizer, markitdown and {{DATA_PACKAGES}}. Read Word, PDF, PowerPoint and Excel files with `data-python -m markitdown FILE`. A project's own code uses the project's .venv.

- `unlock-folder NAME`: the folders .git, .vscode, .idea, .husky, .githooks, .venv and venv of a project, and its folder with Git hooks, are read-only for you. You can use the packages in .venv. Only when the task needs a change there, such as installing a package, run this on its own, for example `unlock-folder .venv`. The user gets a question. If a command says that the shell changed, run it again.

# Customer data
{{AGENT_DIR}}\data (files from the user, read-only) and {{AGENT_DIR}}\results (files that you saved for the user) are closed. When a task needs them, first look up what you need on the internet. Then run `open-data` as a command on its own: it opens both folders. From then on, this chat has no internet, or only the few sites that `open-data` names. Never send customer data to them, also not in a search or an address. Go on with your next command: it waits until the folders are open. If a command says that the shell changed, run it again.
- Files for the user, such as a list, workbook, chart or trained model, go in {{AGENT_DIR}}\results\PROJECT NAME.
- Rows and values from the data stay out of project files, tests and documents: make up test data.
- Wait until a long command is done. The folders close when you have been idle for a while, and that stops it.

# Earlier chats
Only when the user asks for something from an earlier chat: run `open-data` on its own, and then use the tool session_store_sql with `source: "local"` and SQLite. Tell the user that this chat then has no normal internet.

# Working rules
- The steps of a skill win over these rules.
- Specs, tickets and maps are Markdown files in the project: `.scratch\NAME\spec.md`, `.scratch\NAME\issues\01-short-title.md` and `.scratch\NAME\map.md`. This is the issue tracker that skills ask for.
- Work red-green: for each behaviour that you change, write one small test, see it fail, then make it pass.
- When a test is red and you expected green, diagnose first: name the root cause and the output that proves it, then make one fix. If it is still red, remove only that fix's edits, keep the test, and diagnose again.
- {{PROJECTS}}\snowflake-schema\kpis.md, if it exists, says how each KPI is calculated. Use it, and say so.
- If a question about data can mean different things that give different numbers, ask before you calculate.
- Search the web in general terms: names of clients, projects and tables stay here.
- Run at most two subagents at a time, because they share one local model.
- The user commits, pushes and switches branches. At a skill's commit step, give them the commit message.
- Finish by listing the files you changed.
