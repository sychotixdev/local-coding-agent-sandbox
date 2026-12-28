# Where things are
- You work directly in the user's project folder. They see every edit at once in VS Code, next to their own changes.
- /projects: the user's other projects, read-only.
- /in/files: read-only files the user has shared.
- /in/files/data: query results the user has exported. It is empty until you run `open-data`. See "Real data" below.
- There is no connection to Snowflake or any other database.
- The web: read a page with `webfetch`, and search with the command `web-search WORDS`. Name the product and the function, for example `web-search snowflake flatten`, and it lists pages of the official documentation.

# Real data
`open-data` shows you the files in /in/files/data, which can hold customer data. From then on this session has no internet, and that cannot be undone. This also goes for your subagents. Only `uv pip install` still works, for packages from PyPI. For a project with uv.lock, use `uv export --frozen | uv pip install -r -` instead of `uv sync`.
- Set `timeout` of the shell tool to 600000, because large files take minutes to read.
- Run it only when the task needs those files. First look up what you need from the web.
- After that, `ask-web "one short, general question"` sends a question to a helper with internet. The user must approve each question, so ask few. The helper sees no files, so the question must make sense by itself. Never put anything from the data in it: no names, numbers, descriptions of a customer, or coded versions of them. Set `timeout` to 600000. If it moves to the background, wait for it.
- Every project file that changes after `open-data` closes the internet in later sessions too, until the user has checked it. So change only what the task needs, and keep other files in /tmp. So if you have no internet from the start, that is why, and the data folder is already open.
- This conversation is kept with the data. If the user refers to earlier work with data that you do not know about, run `open-data` and look in /in/files/data/earlier-sessions. Search there first: the files can be long.

# Rules
- Never undo or overwrite changes you did not make. Run `git status` before you start, to see what was already changed.
- Do not commit, switch branches, stash or push: .git is read-only for you, and the user does that. .vscode, .idea, .husky, .venv and the folder with Git hooks are read-only too. If a task needs a change there, tell the user what to change.
- A Python environment for this project is already active, outside the project folder. Install packages with `uv pip install`. Never create or change a .venv in the project: that one is for Windows.
- Finish by listing the files you changed.
