# Local coding agent in VS Code, for work with customer data

A setup script for Windows that makes the agent in VS Code work with a language model on your own laptop. The agent's commands run in the sandbox of VS Code, which limits the files and websites they can reach. It is made for data analysts who use Snowflake, Power BI, Python and Excel, and who may not send customer data to a cloud AI.

- **No cloud AI.** Your prompts, code and data go to a model on your laptop.
- **Data and internet are kept apart.** The agent can read a short list of websites, or your data folder, but not both. You can allow a few sites for work with data. A chat that has seen data never gets the other sites again.
- **You keep control of Git.** The agent edits files in the project you opened. It cannot commit or push, and asks you before it changes the settings of Git or your editor.
- **No Docker, no virtual machine and no program that keeps running** besides the model.

This is the branch `vscode`. The branch `main` does the same with OpenCode in a Docker sandbox. That one limits more, but needs downloads and rights that some companies block. The two are maintained separately.

> **This is a starting point, not a maintained product.** Clone it once, then [make your own internal version](#make-your-own-internal-version). There are no updates or support here, and no guarantee that it is safe enough for your data. Microsoft calls the Windows sandbox of VS Code experimental. Read [Security](#security) and its known limits, and ask your IT department before you use it at work.

## What it installs

| Part | What it does | Comes from |
| --- | --- | --- |
| [llama.cpp](https://github.com/ggml-org/llama.cpp) | Runs the model on Windows, on your graphics card and processor | GitHub |
| [Qwen4-35B-A3B](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF), with a [small add-on for other languages](https://huggingface.co/LPFchan/Qwen4-35B-A3B-Multilingual-Fix-LoRA) | The language model | Hugging Face |
| Data gate | A small VS Code extension that opens and closes the data folder and the internet for the agent | This repository (`gate/`) |
| [Matt Pocock's skills](https://github.com/mattpocock/skills) | Instructions for the agent, for example for finding bugs and reviewing code | GitHub |
| Python tools, such as pandas and DuckDB | Work with data | PyPI |

The agent itself is part of VS Code. Setup downloads the rest from their makers. Except for Data gate, none of them is in this repository, and each has its own license and terms. "The kit" in this text means the files in this repository.

## What you need

- Windows 11 version 25H2 with build 26200.9550 or later, 26H1 with build 28000.3086 or later, or a newer version. Older versions do not have the sandbox. Type `winver` in the Start menu to see yours.
- VS Code, at least the version in `team.env`. If your company allows only certain extensions, ask IT to allow `local-agent-kit.data-gate`.
- An NVIDIA graphics card. The settings use about 5.4 GB of its memory and are meant for a card with 8 GB, but **they were tested only on a desktop with an RTX 4090 and 64 GB of memory**. Most of the model stays in normal memory, so a laptop with less memory may be slow, or too small.
- About 45 GB of free disk space. The first run downloads about 37 GB.
- Git and an NVIDIA driver. Setup installs Python with winget if you do not have the version in `team.env`.

You do not need a GitHub account or a Copilot plan. **Stay signed out of GitHub in VS Code:** a user reported that [subagents used their paid Copilot plan](https://github.com/microsoft/vscode/issues/347018) instead of their own model, and then your text goes to the cloud.

## Use it

1. Clone the branch `vscode` of this repository, outside the folder with your projects, so that the agent cannot read or change its own setup. If you download it as a ZIP instead, open the ZIP's Properties and select **Unblock** before you extract it. Windows blocks the script otherwise.
2. Optional: put your own skills, rules and Tabular Editor in `extras`, see [Add skills, rules and Tabular Editor](#add-skills-rules-and-tabular-editor). You can also do this later.
3. Double-click `setup.cmd`. It opens `.env` in Notepad. Check the three folders, save it, and press Enter in the setup window.
4. Setup lists what it would change and waits for your `y`. It changes your VS Code settings, and makes a backup first.
5. In NVIDIA Control Panel, set **CUDA - Sysmem Fallback Policy** to **Prefer No Sysmem Fallback**. The script cannot do this.
6. Close all VS Code windows and open VS Code again.
7. Type `start-llm` in a new terminal. This starts the model, in a window that you can minimize.
8. Open a project in VS Code, not the whole `PROJECTS` folder, because that is read-only for the agent. Open the chat (`Ctrl+Alt+I`). Choose **Copilot** below the chat box, not **Local**: the kit does not protect that agent. Choose the model **Qwen4 local** in the chat box.
9. Ask: **use your powershell tool to run limits.cmd and show me the whole output**. This tests from inside the sandbox whether the limits work on your laptop. **Do not use real data if a line says FAIL.** Do this again after an update of VS Code or Windows.

## Make your own internal version

Do this before you add anything about your company, and before others use it.

1. In the clone, run `git remote remove origin`. Nothing can then be pushed to the public repository by accident, and later changes there cannot reach your laptop.
2. Create an empty private repository in your company's Git, and push the clone to it:
   ```
   git remote add origin ADDRESS
   git push -u origin vscode
   ```
3. Protect that branch and let someone review changes: whoever can change this repository can run programs on every laptop that updates from it.
4. Decide who looks after it. That person watches for new versions and security fixes of VS Code and llama.cpp. See [Change something for the team](#change-something-for-the-team).

## Update

Get the new files (`git pull`, or a new ZIP with your `.env` copied to it), then double-click `setup.cmd`. It lists what it would change and waits for your `y`. Your `.env`, projects, data and chats stay.

To bring a new public version into your internal version, read the changes, merge them, and test on one laptop before you push:
```
git fetch https://github.com/sychotixdev/local-coding-agent-sandbox.git vscode
git diff HEAD...FETCH_HEAD
git merge FETCH_HEAD
```

## Work on a project

1. Clone it into your `PROJECTS` folder and open it in VS Code. **Open only projects in that folder:** the lock on Git and editor settings is only sure to work there.
2. If the status bar says **Model off**, click it and choose **Start the model**, or type `start-llm`.
3. Open the chat and say what you want. The agent edits your files directly, and you see the changes in Source Control.
4. Review, commit and push as usual.

- The first answer in a new chat takes a few minutes on some laptops, because the model first reads the instructions of VS Code. After that it goes faster.
- Commit or stash your own work before a large task. Then the agent's changes are easy to tell apart and to discard.
- It can change only the project you opened. It can read everything else in `PROJECTS`, including uncommitted files.
- A project's own `.venv` is used for its code, whatever its Python version. The agent can install packages in it from PyPI while the data folder is closed, after you allow it to change the `.venv`.
- If a clone in `PROJECTS` has a password or token in its address, setup stops, and Data gate warns you about later ones.
- **Permissions:** the agent reads and edits files in the open project, and runs commands in the sandbox, without asking. Look at the result in Source Control. Leave the permissions on **Manual**, which Data gate sets as the default when VS Code starts. **Assisted** lets the local model judge its own actions, and **Allow all** adds little here.
- **Web pages:** the agent opens pages of the sites in `ALLOWED_SITES` without asking. VS Code asks about other sites, but the sandbox blocks them even when you allow it. Add a site to `ALLOWED_SITES` instead. While the data folder is open, `INTERNET_WITH_DATA` counts.
- **Temporary files:** the agent and its subagents have their own folder, `AGENT_DIR\temp`, which they use without asking. The temporary folder of Windows is refused, because other programs keep files there. VS Code asks about other files outside the project.
- **Folders with settings:** `.git`, `.vscode`, `.idea`, `.husky`, `.githooks`, `.venv` and `venv`, and the folder in Git's `core.hooksPath`, can start programs outside the sandbox, so they are read-only for the agent. It can still use the packages in `.venv`. You can change them as usual. When a task needs a change there, a window asks you. If you allow it, only that folder is unlocked, until the agent is done. VS Code may then also ask about each file.
- Skills start by themselves when they fit, or type `/` and the name, such as `/code-review`. Some of Matt Pocock's skills are left out (`SKIP_SKILLS` in `team.env`). Specs, tickets and maps that they write go in `.scratch` in the project. Subagents work, but share one model, so they do not save time.
- To add your own skills and rules, see [Add skills, rules and Tabular Editor](#add-skills-rules-and-tabular-editor).

## Work with data

The agent has no connection to Snowflake. You run the queries, and it works with what you export.

- **Table structure:** run `snowflake/export-schema.sql` in Snowflake, and keep the CSV files in a Git repository `snowflake-schema` in your `PROJECTS` folder. Copy `snowflake/relationships.md` there too, remove its example lines, and let the agent draft the rest. This way it does not guess names and joins.
- **Query results:** let the agent write the query. Type `data` in a terminal to open your data folder, save the result there, and ask your question. Delete the files when you are done.
- **Files the agent makes for you**, such as a list, workbook, chart or trained model: it saves them in your results folder. Type `results` in a terminal to open it. What you open on Windows is up to you: do not click **Enable Content** or update links in a workbook from the agent.

**You do not open or close anything yourself:**

1. When a task needs the data, the agent runs `open-data`. Its internet goes off, and then both folders open. This takes about 10 seconds, and counts for the agent in every VS Code window. Your own browser and terminal keep working normally.
2. When the agent has been idle for 15 minutes (`CLOSE_MINUTES` in `team.env`), the folders close, its temporary files are deleted, and its normal internet comes back. This waits until long commands are done, such as training a model, for up to 12 hours. It also happens when you start VS Code again, but not when you close one of several windows.
3. The chats that were used meanwhile are locked, also those that did not read the data. You can go on in them: the agent then opens the data again, without its normal internet. For work that needs the internet, start a new chat. It can only read the older ones while the data folder is open.

**The internet has two modes,** which you set in `team.env` or `.env`:

| Mode | Setting | Default |
| --- | --- | --- |
| Without customer data: the folders are closed | `INTERNET`, with the sites in `ALLOWED_SITES` | `limited` to those sites |
| With customer data: the folders are open | `INTERNET_WITH_DATA`, with the sites in `ALLOWED_SITES_WITH_DATA` | `off` |

**The agent can send customer data to every site in `ALLOWED_SITES_WITH_DATA`.** Only list sites where nobody outside your company can read what it sends. Run `setup.cmd` again after a change.

The status bar at the bottom of VS Code shows what the agent can use now, such as **Data closed · Internet limited · Model on**. Click it to close the data folder or to start the model. When you go on in a locked chat, a message explains why it has no normal internet.

To close the folders sooner, click the status bar or type `close-data` in a terminal. This stops commands of the agent that still run.

- VS Code may say **Sandboxing requires local network access** while the data is open. Ignore it. If you click it, Data gate turns the setting back within seconds.
- **Earlier chats:** ask for what you need, such as "look in our earlier chats how we joined the orders". Because they can have customer data, the agent first runs `open-data`, so this chat is then locked too, with the internet of `INTERNET_WITH_DATA`. It only searches the chats on this laptop.
- **Check of the files:** the agent first runs `data-check` on them. It finds double rows, days without rows, dates and names written in different ways, and joins that repeat rows. It cannot tell whether a number is right.
- **SQL check:** `check` and `sql-check` look at the syntax, and whether the tables and columns exist in your export of the table structure. They cannot tell whether the result is right.
- **Predicting something, such as churn:** say what you want to predict, from what, and from which date. Use only what was known before that date. A package such as OptBinning may need another Python version: give that project its own `.venv`, and install the packages before you use the data.
- Ask for totals before rows, and mask names and other personal data where you can.

## Give it your KPI definitions

With one file that says how each KPI is calculated, the agent does not have to guess what "net sales" means. It makes that file from what you already have. These files have names and formulas, not customer data, but read them before you share them.

1. Open your report in Power BI Desktop, go to **DAX query view**, and run `EVALUATE INFO.VIEW.MEASURES()`. Copy the result to Excel and save it as `measures.csv` in `snowflake-schema`.
2. Do the same with `EVALUATE INFO.VIEW.RELATIONSHIPS()`, and save it as `model-relationships.csv`.
3. Put your KPI dictionary and KPI template (Excel, Word or CSV) in the same folder. Do not put the report itself there: a `.pbix` file holds data.
4. Open `snowflake-schema` in VS Code, open the chat, and type `/kpi`. It matches the dictionary with the measures and writes `kpis.md`. It asks you about every KPI where they say something different.
5. For each KPI, run the query that it gives you for one closed month, and compare the result with the report. Tell the agent which are the same. Only those get the status "checked".
6. Test it: write down 10 real questions of which you know the answer, ask them in a new chat, and compare. Where it is wrong, correct `kpis.md` or `relationships.md`, not the question.

Start with the 5 to 10 KPIs that you use most. Run `/kpi` again when measures change: checked KPIs stay as they are.

## Add skills, rules and Tabular Editor

**For all your projects:** put the files in the folder `extras` of the kit, run `setup.cmd`, and start a new chat.

- **Skills:** put each skill, a folder with a `SKILL.md`, in `extras\skills`. You can also extract a whole download there, such as a ZIP from GitHub, but delete the skills you do not want. Yours win over a skill of the kit with the same name. Matt Pocock's engineering and productivity skills are already installed, except the ones in `SKIP_SKILLS` in `team.env`.
- **Rules:** put `.md` files in `extras\rules`, such as an `AGENTS.md` that counts everywhere. The agent reads them in every chat, so keep them short.
- **Tabular Editor CLI:** with it, the agent can check its own DAX: errors, missing columns and measures, and best practices. It cannot tell whether a number is right. Sign in at https://tabulareditor.com/download-tabular-editor-cli, download `te-win-x64.zip` and put it in `extras`, without extracting it. Do the same for a new version: the preview stops working on a date that its website gives. Save reports as a Power BI project (`.pbip`) with the model in TMDL format, and delete `cache.abf` in the `.pbi` folder of the model, because it holds data. Data gate warns you when it finds one.

**For one project:** put an `AGENTS.md` in the top folder of the project, and skills in `.github\skills\NAME\SKILL.md`. Everyone who clones the project gets them.

To share `extras` with the team, commit it in your [internal version](#make-your-own-internal-version). Git ignores the ZIP of Tabular Editor: read its license terms first, then add it with `git add -f`, and never push it to a public repository.

**Read a skill or `AGENTS.md` from the internet before you use it.** It tells the agent what to do, and a skill can contain scripts. The limits of the sandbox still count.

## Images

The agent can make charts and simple prototypes with code, such as matplotlib, SVG or HTML. To let it also see images, such as a screenshot that you attach:

1. Set `VISION=gpu` in `.env`. If the model server stops while it loads, use `VISION=cpu`, which is slower but needs no extra GPU memory.
2. Run `setup.cmd`, which downloads 0.9 GB more. Restart the model and VS Code.
3. Attach a PNG or JPEG in a new chat and ask what it shows.

**This is off by default, because it was not tested on a laptop yet.** When it works there, set it in `team.env` for everyone. An image of customer data counts as customer data: see the [known limits](#known-limits).

## Change something for the team

This is for your internal version.

| To change | Edit |
| --- | --- |
| Context size, versions, idle time, extra Python packages | `team.env`, or `.env` for one laptop |
| Images in the chat | `VISION` in `team.env`, or `.env` for one laptop. See [Images](#images) |
| Websites that the agent may use | `INTERNET` and `ALLOWED_SITES` in `team.env`. While the data folder is open: `INTERNET_WITH_DATA` and `ALLOWED_SITES_WITH_DATA` |
| Other model settings | `llm/presets.ini` |
| Which files are downloaded | `downloads.csv` |
| Rules for the agent | `agent/rules.md`. Every chat reads it, so keep it short |
| Skills of the kit | `agent/skills/<name>/SKILL.md`, which the agent reads only when it needs it |
| Extra skills and rules | [`extras`](#add-skills-rules-and-tabular-editor) |
| Tools of VS Code that the agent may use | `gate/tools.txt`. Some work outside the sandbox or can read other chats, so test before you add one |

Run `tests/test.ps1` and `node --test tests/gate.test.js tests/windows.test.js`, test the change on your own laptop, then push it. For Azure DevOps, `azure-pipelines.yml` runs both for every push once you create a pipeline for it.

- **New llama.cpp build:** change `LLAMA_BUILD` and the four `cuda` lines in `downloads.csv`. GitHub shows the size and SHA-256 of each file on the release page.
- **New model:** change `MODEL`, and the `model` lines and the `vision` line in `downloads.csv`. Hugging Face shows the size and SHA-256 on each file's page.
- **New skills version:** change `SKILLS_VERSION` and `SKILLS_COMMIT`.- **New Python tools:** change `TOOLS_DATE`.
- **New VS Code:** run `limits` again, and use the data folder once with made-up data. Data gate depends on settings and files of VS Code that can change.

## If it does not work

- **No model in the chat:** click the name of the model, then **Add Models**, once. This is a [known problem](https://github.com/microsoft/vscode/issues/350324) when you are signed out.
- **"400 Bad Request" for every question:** a [known problem](https://github.com/microsoft/vscode/issues/351405) when Windows uses a setup script for the company proxy. The setting `chat.agentHost.systemProxy.enabled` may help, but this was not tested. Otherwise wait for a fix, or ask IT.
- **The model does not answer:** look at the status bar. If it says **Model off**, type `start-llm`, and look at the window that opens.
- **"Sandboxing requires local network access":** VS Code shows this while the data folder is open. Ignore it. If you click **Enable Local Network Access**, Data gate turns it off again.
- **"The sandbox is off":** open the permissions menu below the chat and turn on **Sandbox**.
- **The data folder does not open or close:** look in `gate\log.txt` in your `AGENT_DIR`. If Data gate is missing under Extensions, run `setup.cmd` again.
- **A warning that temporary files could not be deleted:** close the program that uses them. Until then, the agent cannot use any tools.

## Remove it

1. Copy what you want to keep from your `AGENT_DIR`. Close the model.
2. **Do not use the agent in VS Code with customer data after this:** the limits are gone. Uninstall the extension **Data gate** in VS Code.
3. In the VS Code settings, remove what starts with `chat.agent.sandbox`, and the three settings with `customendpoint/Local/qwen4`. Or put back the backup, `settings.json.bak-DATE` in `%APPDATA%\Code\User`. Remove **Local** from `chatLanguageModels.json` there.
4. In `.copilot` in your user folder, delete `hooks\agent-kit.json`, `instructions\agent-kit*.instructions.md`, `instructions\tabular-editor.instructions.md` and the skills in `AGENT_DIR\.setup\skills.txt`.
5. Remove `AGENT_DIR\bin` from your user PATH (search Windows for "environment variables").
6. Delete the folders `AGENT_DIR` and `LLM_DIR`. Look first whether they hold anything of your own.

## Security

- **Sandbox:** VS Code starts the agent's commands and file tools in a restricted Windows process. They can write in the open project and the agent's temporary folder, and read `PROJECTS`, their own tools, Python and Git. The settings and caches of other developer tools are closed, because they can have tokens. Commands outside the sandbox are refused.
- **Internet:** only the sites in `ALLOWED_SITES` while the data folder is closed, and nothing while it is open, unless you list sites in `ALLOWED_SITES_WITH_DATA`. The company network and other programs on the laptop, including the model server, are blocked.
- **Data gate** runs in VS Code, outside the sandbox. It turns the internet off before it opens the data folder, and deletes temporary files before the normal internet comes back. Every second it puts back the settings of the sandbox when they were changed. The default permissions, the model and the approved sites are only set when VS Code starts. The agent can only ask it to open or close the folder, or to ask you to unlock a folder with settings.
- **Check before every tool:** `gate/check-tool.ps1` refuses every tool when the sandbox is off, tools that are not in `gate/tools.txt`, every tool in a locked chat while the data folder is closed, and all tools while it closes. Subagents are locked with their chat.
- **Git and editor settings, Git hooks and Python packages:** `.git`, `.vscode`, `.idea`, `.husky`, `.githooks`, `.venv` and `venv` of your projects, and a hooks folder that `.git\config` names, are read-only for the agent until you allow a change, because they can start programs outside the sandbox. This is a setting of the sandbox: the files themselves are not changed. Only folders that exist can be locked, so Data gate makes an empty `.vscode` in each Git project. Git ignores it.
- **Downloads:** the model and llama.cpp are checked against a SHA-256 in this repository, and the skills against a commit. Python tools are limited by date, not by checksum.

### Known limits

- **It was tested on one desktop, with made-up data,** signed out of GitHub and without a company proxy.
- **Review the agent's changes before you run, build or open them.** Files such as `package.json` and `conftest.py` can start programs outside the sandbox.
- **When you allow a change in `.venv`, you do not see what it is.** The window does not show the packages, and neither does Source Control. It is the same trust as running `pip install` yourself. The agent can make the first `.venv` of a project without asking, because only a folder that exists can be locked.
- **Folders with settings are only locked at the top of a project.** Do not open a subfolder as a project if the agent worked there, before you looked for a new `.vscode` or `.git` in it. In a project without Git, the agent can make a `.git` folder. Data gate warns you about that.
- **Look at what changed in a folder that you unlocked,** before you use Git or run a task. Source Control does not show changes in `.git`.
- **Project files count as safe.** When the agent writes customer data in a project, a later chat with internet can read it. Its rules forbid this, but nothing blocks it. Look at the changes after work with data. The same counts for data that you put in `PROJECTS` or paste in a chat yourself, and for `.pbix` files.
- **Sites in `ALLOWED_SITES` can also receive.** A misled agent could send project files there, but not files from the data folder. It could send those to sites in `ALLOWED_SITES_WITH_DATA`, which is empty by default.
- The check before every tool has a time limit. If it takes longer than two minutes, VS Code lets the tool go on, also in a locked chat.
- The sandbox does not hide the names of files in your user folder, and names of websites can still be looked up. With great effort, a misled agent could send a little data in such a name.
- After work with data, do not click links in the agent's answers, and do not open HTML files or Markdown previews it made before you have read them as text. A web address or picture can carry data out through your own browser or VS Code.
- The limits count only for the agent of VS Code. Other AI tools and extensions, such as Cline or Claude Code, can read your data and results folders and have internet. Do not use one there.
- VS Code keeps chats, also those with data, on your laptop until you delete them in the list of chats. VS Code itself still connects to Microsoft, also with telemetry off. What it sends was not checked.
- The agent can only start programs in the folders of Windows, Program Files, Python, Git and Node.js. Setup looks for the last three, so run it again after you install another Python. Other developer tools may not work, also because their caches are closed. If the agent needs one, add its folder to `readonlyPaths` in the VS Code setting `chat.agent.sandbox.fileSystem.userConfiguredPaths`. Data gate keeps what you add.
- The model server has no password. Other programs on the same laptop can use it. With `VISION` on, it also downloads an image when such a program sends it a web address. The agent's commands cannot reach the server.
