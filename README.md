# Local coding agent for work with customer data

A setup script for Windows that installs a coding agent whose language model runs on your own laptop. The agent works in a sandbox: a small virtual machine that sees only the folders you choose, with strict network rules. It is made for data analysts who use Snowflake, Power BI, Python and Excel, and who may not send customer data to a cloud AI.

- **No cloud AI.** Your prompts, code and data go to a model on your laptop.
- **Data and internet are kept apart.** The agent can read websites, until it opens your data folder. From then on that session has no internet. There are two exceptions: short questions that you approve one by one, and Python packages.
- **You keep control of Git.** The agent edits files in the project you opened. It cannot commit, push, or change the settings of Git and your editor.

> **This is a starting point, not a maintained product.** Clone it once, then [make your own internal version](#make-your-own-internal-version). There are no updates or support here, and no guarantee that it is safe enough for your data. Read [Security](#security) and its known limits, and ask your IT department before you use it at work.

## What it installs

| Part | What it does | Comes from |
| --- | --- | --- |
| [llama.cpp](https://github.com/ggml-org/llama.cpp) | Runs the model on Windows, on your graphics card and processor | GitHub |
| [Qwen4-35B-A3B](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF), with a [small add-on for other languages](https://huggingface.co/LPFchan/Qwen4-35B-A3B-Multilingual-Fix-LoRA) | The language model | Hugging Face |
| [Docker Sandboxes](https://docs.docker.com/sandboxes/) | The virtual machine and its network rules. It works without a Docker account | winget |
| [OpenCode](https://github.com/anomalyco/opencode) | The agent, in the sandbox, and its extension for VS Code | npm and the VS Code Marketplace |
| [Matt Pocock's skills](https://github.com/mattpocock/skills) | Instructions for the agent, for example for finding bugs and reviewing code | GitHub |
| Python tools, such as pandas and DuckDB | Work with data, in the sandbox | PyPI |

Setup downloads these from their makers. None of them is in this repository, and each has its own license and terms. "The kit" in this text means the files in this repository.

## What you need

- Windows 11, with rights to turn on a Windows feature and to install Docker Sandboxes, or someone in IT who can.
- An NVIDIA graphics card. The settings use about 5.4 GB of its memory and are meant for a card with 8 GB, but **they were tested only on a desktop with an RTX 4090 and 64 GB of memory**. Most of the model stays in normal memory, so a laptop with less memory may be slow, or too small.
- About 45 GB of free disk space. The first run downloads about 37 GB.
- Git (with your name and email set), VS Code, OpenSSH Client and an NVIDIA driver.
- winget. Without it, first install the MSI of the version in `team.env` from https://github.com/docker/sbx-releases/releases.

**If you already use Docker Sandboxes:** its settings and network rules count for all your sandboxes. Setup turns off its telemetry, model server and SSH agent forwarding, and offers to remove general `allow` rules that are not in the kit. It shows every change first.

## Use it

If your company has internal websites, list their domains in `DENY_DOMAINS` in `.env`, which stays out of Git. You can do this later.

1. Clone this repository, outside the folder with your projects, so that the agent cannot read or change its own setup. If you download it as a ZIP instead, open the ZIP's Properties and select **Unblock** before you extract it. Windows blocks the script otherwise.
2. Double-click `setup.cmd`. It opens `.env` in Notepad. Fill it in, save it, and press Enter in the setup window.
3. Setup lists what it would change and waits for your `y`.
4. If it had to turn on the Windows feature HypervisorPlatform, it asks you to restart Windows. Then double-click `setup.cmd` again. It continues where it stopped.
5. In NVIDIA Control Panel, set **CUDA - Sysmem Fallback Policy** to **Prefer No Sysmem Fallback**. The script cannot do this.
6. In VS Code, press `Ctrl+Shift+P`, choose **Preferences: Open User Settings (JSON)** and add these two lines:
   ```
   "git.autoRepositoryDetection": false,
   "python.testing.autoTestDiscoverOnSaveEnabled": false
   ```
   With the first, VS Code no longer opens Git repositories in subfolders by itself. The repository of the folder you open still works. The script reminds you while this one is missing. With the second, saving a file no longer makes VS Code run test files such as `conftest.py` on Windows, before you have read them. It can still run them when you open a project that has pytest turned on, or refresh the tests.
7. Close VS Code completely and open it again, so that it finds the new command `opencode`.

To update, see [Update](#update).

## Make your own internal version

Do this before you add anything about your company, and before others use it.

1. In the clone, run `git remote remove origin`. Nothing can then be pushed to the public repository by accident, and later changes there cannot reach your laptop.
2. Create an empty private repository in your company's Git, and push the clone to it:
   ```
   git remote add origin ADDRESS
   git push -u origin main
   ```
3. Put your internal domains in `DENY_DOMAINS` in `team.env`, so that they count for everyone.
4. Protect the main branch and let someone review changes: whoever can change this repository can run programs on every laptop that updates from it.
5. Decide who looks after it. That person watches for new versions and security fixes of Docker Sandboxes, OpenCode and llama.cpp. See [Change something for the team](#change-something-for-the-team).

## Update

Close OpenCode, get the new files, then double-click `setup.cmd`. It lists what it would change and waits for your `y`. Your `.env`, projects, data and chats stay.

- **From your internal version, or a clone that is still linked to the public repository:** `git pull`.
- **From a ZIP file:** unblock and extract the new one in a new folder. Copy `.env`, `rules.local.txt` and your Tabular Editor download to it, and make your other changes again.
- **To bring a new public version into your internal version:** read the changes, merge them, and test on one laptop before you push. Conflicts are most likely in `team.env`.
  ```
  git fetch https://github.com/sychotixdev/local-coding-agent-sandbox.git main
  git diff HEAD...FETCH_HEAD
  git merge FETCH_HEAD
  ```

**To go back to a version without the results folder,** first disconnect that folder. The older version does not hide it, so sessions with internet could read it. Fill in your `SANDBOX` and `AGENT_DIR`: `sbx umount work "C:\agent\results:/results"`. The files stay on your laptop.

## Work on a project

1. Clone it into your `PROJECTS` folder, any way you like, and open it in VS Code.
2. Click the OpenCode button at the top right of the editor, or type `opencode` in the terminal. This starts the model if needed.
3. Say what you want. The agent edits your files directly, and you see the changes in Source Control as it works.
4. Review, commit and push as usual.

Notifications are off. To let VS Code show one when the agent is done or has a question and you are not in its terminal, set `NOTIFICATIONS=true` in `.env` and run `setup.cmd`. The window that asks you to approve a web question always opens.

To point the agent at some lines, select them and press `Ctrl+Alt+K`. It does not see your selection otherwise. Type `/exit` when you are done. If you close the window instead, the agent stops within a minute.

- Commit or stash your own work before a large task. Then the agent's changes are easy to tell apart and to discard.
- When you close the agent, it lists new and changed files that can start programs on Windows by themselves, such as `package.json` and `conftest.py`. Read those before you commit.
- The agent cannot commit, push, switch branches, or change `.git`, `.vscode` and `.idea`. It tells you when a task needs that.
- It can change only the project you opened. It can read everything else in `PROJECTS`, including uncommitted files.
- It has its own Python environment, outside your project. Your `.venv` is not used.
- If a clone has a password or token in its address, `opencode` and setup stop.
- It does not work in Git worktrees and submodules. Open the main clone.
- It can search the documentation of Snowflake, DuckDB, pandas, Python, DAX, Power BI and Power Query, and Stack Overflow and Wikipedia. It can also open other websites, but it has no general search engine.
- Your own rules (`.md` files) and skills go in `in\files\agent` and `in\files\agent\skills` in your `AGENT_DIR`. They count only on your laptop, and setup leaves them alone.

## Work with data

The agent has no connection to Snowflake. You run the queries, and it works with what you export.

- **Table structure:** run `snowflake/export-schema.sql` in Snowflake, and keep the CSV files in a Git repository `snowflake-schema` in your `PROJECTS` folder. Copy `snowflake/relationships.md` there too, remove its example lines, and let the agent draft the rest. This way it does not guess names and joins.
- **Query results:** let the agent write the query. Type `data` in a terminal to open your data folder (`in\files\data` in your `AGENT_DIR`), save the result there, and tell the agent it is there. The agent opens the folder with `open-data`. From then on that session, including its subagents, has no internet. Delete the files when you are done.
- **Files the agent makes for you:** ask for a list, workbook, chart or trained model, and the agent saves it in your results folder, outside your projects and Git. Type `results` in a terminal to open that folder (`results` in your `AGENT_DIR`, with a folder per project). Later sessions can use these files again: say "use the scores from last month". The agent then opens the data folder first, which closes the internet. Saving under the same name moves the older version to `_old`, and only you can delete files. It takes almost every kind of file, up to 200 MB. **Files that can run code or open web addresses are not blocked.** You get a warning when you close the agent, and what you open on Windows is up to you. For example, do not load a `.joblib` or `.pkl` model from the agent in Python on Windows: only let the agent use it. Opening the data takes longer with large results, because they are read again every time: about 25 seconds for a CSV file of 36 MB. So delete what you no longer need.
- **A model that predicts something, such as churn:** see [Train a model](#train-a-model).
- **Check of the files:** the agent first runs `data-check` on them. It finds double rows, days without rows, dates and names written in different ways, and joins that repeat rows. It cannot tell whether a number is right.
- **Vague questions:** the agent asks you first when a question about data can mean different things, such as "our best customers". So look at its terminal now and then, or turn on notifications.
- **Web questions once the data is open:** the agent can send a short question to a helper that has internet but sees no data, projects or conversation. A window on Windows shows you the exact question first. **Do not send it if it says anything about a customer.** Questions with values from the data, long numbers, email addresses, codes or unusual characters are refused before you see them.
- **Python packages once the data is open:** the agent can still install them. They come through a program that the agent cannot change. It only passes on names of packages that exist on PyPI, and no other text.
- **SQL check:** when the agent changes a `.sql` file, it checks the syntax, and whether the tables and columns exist in your export of the table structure. So export that again when tables change. It does not check files with templates, such as dbt models, or whether the result is right.
- **Earlier sessions:** a conversation that saw data is kept for 30 days, apart from the others and per project. It is not in the session list of OpenCode. Say "continue what we did yesterday with the data", and the agent opens the data folder and reads it, which closes the internet again. Other conversations work as usual. To delete them all: `ssh work.sbx rm -r gate/sessions` (`work` is your `SANDBOX`). Rebuilding the sandbox deletes them too.
- **After the session:** temporary files are removed. Every project file that changed while the data was open is listed, first those in which values from the data were found, with line numbers. Check them, and remove customer data before you commit. Until then, new sessions in every project start without internet. When they are fine, type `ok` when `opencode` asks. This also counts for your own changes in that time, and for files that you committed.
- **Files that cannot be searched,** such as ZIP files, pictures, and Excel files with a password, are left out, and the agent tells you. So are files that take longer than 3 minutes or half the sandbox's memory to read: export fewer rows then. CSV, Excel, Word, PowerPoint, PDF and text files work. A scanned PDF opens, but its text is not recognised in questions.
- Ask for totals before rows, and mask names and other personal data where you can. Close other agent sessions first: the data does not open while one is running.
- **Tools:** pandas, numpy, matplotlib, jupyter, pandera, duckdb, sqlglot, datacompy, openpyxl, formualizer, markitdown and scikit-learn, as the command `data-python` in the sandbox. To add a package, put its name in `DATA_PACKAGES` in `team.env` and run `setup.cmd`. Your chats stay. Packages that the agent installs itself are for one project. They are gone when the sandbox is rebuilt, and those installed after `open-data` when that session ends. It tests SQL in DuckDB and Excel formulas in Formualizer. Neither is the real program, so check the final result in Snowflake or Excel.

### Train a model

1. Open a project and type `opencode`. Say what you want to predict, and from what:
   > Build a churn model. Churn means no order in the 90 days after 1 September. Use only what was known before that date. First write the Snowflake query for me.

   The date matters most. A model that has seen something from after the customer left looks very good, and is useless.
2. Run the query, save the result in your data folder (type `data`), and tell the agent that it is there.
3. The agent trains the model, tests it on customers that it kept apart, and tells you how good it is. This takes 10 minutes or more, because the model on your laptop writes slowly. Ask for changes in the same chat.
4. Type `results`. You find the scores, the model, the script and a note about how it was made.
5. Next month, save new data and say: "Score the new customers with last month's churn model."

## Give it your KPI definitions

With one file that says how each KPI is calculated, the agent does not have to guess what "net sales" means. It makes that file from what you already have. These files have names and formulas, not customer data, but read them before you share them.

1. Open your report in Power BI Desktop, go to **DAX query view**, and run `EVALUATE INFO.VIEW.MEASURES()`. Copy the result to Excel and save it as `measures.csv` in `snowflake-schema`.
2. Do the same with `EVALUATE INFO.VIEW.RELATIONSHIPS()`, and save it as `model-relationships.csv`.
3. Put your KPI dictionary and KPI template (Excel, Word or CSV) in the same folder. Do not put the report itself there: a `.pbix` file holds data.
4. Open `snowflake-schema` in VS Code, start `opencode`, and type `/kpi`. It matches the dictionary with the measures and writes `kpis.md`. It asks you about every KPI where they say something different.
5. For each KPI, run the query that it gives you for one closed month, and compare the result with the report. Tell the agent which are the same. Only those get the status "checked".
6. Test it: write down 10 real questions of which you know the answer, ask them in a new session, and compare. Where it is wrong, correct `kpis.md` or `relationships.md`, not the question.

Start with the 5 to 10 KPIs that you use most. Run `/kpi` again when measures change: checked KPIs stay as they are.

## Check Power BI models (optional)

With Tabular Editor CLI, the agent can check its own DAX: errors, missing columns and measures, and best practices. It cannot tell whether a number is right.

1. Sign in at https://tabulareditor.com/download-tabular-editor-cli and download `te-linux-x64.tar.gz`. Read the license terms before you share the file with the team.
2. Put it in `tabular-editor\` and run `setup.cmd`. To share it with the team, add it with `git add -f` and push it to your internal version, never to a public repository. Do the same for a new version.
3. Save reports as a Power BI project (`.pbip`) with the model in TMDL format. A `.pbix` file cannot be checked.
4. **Data in the report:** `cache.abf` in the project's `.pbi` folder, and every `.pbix` file, hold the data of the report. While one of these is in `PROJECTS` or `in\files`, the agent works without internet, as after `open-data`, and `opencode` tells you why. This also happens within seconds when you save or refresh a report during a session. To get internet back, close the agent and Power BI Desktop, delete `cache.abf` (the project then opens without data until you refresh it), and start again.

In December 2026, its current version was a preview that **stops working after 28 February 2027**. After that date the agent says that the model it changed was not checked, and everything else keeps working. Delete the file and run setup to remove it.

## Share files

Files you put in `in\files` in your `AGENT_DIR` appear in the sandbox as `/in/files`, read-only. The agent can read them while it has internet, so files with customer data go only in `in\files\data`.

## Change something for the team

This is for your internal version.

| To change | Edit |
| --- | --- |
| Context size, versions, sandbox size | `team.env` |
| Faster answers, for about 1.4 GB more GPU memory | `SPEC_TYPE` in `team.env`, or in `.env` to try it |
| Other model settings | `llm/presets.ini` |
| Which files are downloaded | `downloads.csv` |
| What the sandbox may reach | `rules.txt`, and `DENY_DOMAINS` in `team.env` |
| Rules and skills for the agent | `agent/` (skills in `agent/skills/<name>/SKILL.md`) |
| When people are reminded of old exports and results | `DATA_DAYS` and `RESULTS_DAYS` in `team.env` |
| Extra Python packages for data work | `DATA_PACKAGES` in `team.env`, or in `.env` for one laptop |
| How the agent works with data | `agent/data-work.md`, which every session reads, and the standard tools in `sandbox/build.sh` |
| How it works with SQL, Excel and models that predict something | `agent/guides/`. The agent reads one only when it needs it, because long rules make it slower. A new guide needs a line in `agent/data-work.md` |
| The sandbox image, if Docker Hub is blocked | `AZURE_LINUX` or `BASE_IMAGE` in `team.env`, and `image/`, see [below](#if-docker-hub-is-blocked) |
| How the agent checks Power BI models | `tabular-editor/rules.md` |
| OpenCode settings | `sandbox/opencode.json` |

Run `tests/test.ps1`, test the change on your own laptop, then push it. The tests use temporary files and remove them again. For Azure DevOps, `azure-pipelines.yml` runs them for every push once you create a pipeline for it.

- **New llama.cpp build:** change `LLAMA_BUILD` and the four `cuda` lines in `downloads.csv`. GitHub shows the size and SHA-256 of each file on the release page.
- **New model:** change `MODEL` and the `model` lines in `downloads.csv`. Hugging Face shows the size and SHA-256 on each file's page.
- **New OpenCode:** change `OPENCODE_VERSION` and `OPENCODE_SHA256`.
- **New skills version:** change `SKILLS_VERSION` and `SKILLS_COMMIT`.
- **New Python tools:** change `TOOLS_DATE`.
- **New sandbox image:** `sbx create` with `shell` as the image shows the checksum of the current one. Put it in `SBX_IMAGE`. Setup then offers to rebuild each sandbox. If setup builds the image, see [below](#if-docker-hub-is-blocked).

## If Docker Hub is blocked

The sandbox normally starts from an image on Docker Hub. If your company blocks that, setup can build the image on the laptop. It downloads a small Linux image and installs the tools in a temporary sandbox. This takes a few minutes at most, and needs no Docker Desktop, WSL or Docker account. Ask your IT department whether this is allowed.

There are two ways. Both pass the same checks of the limits:

| Setting | Image | Comes from | Its packages come from |
| --- | --- | --- | --- |
| `AZURE_LINUX=true` | The newest Azure Linux 3.0 | `mcr.microsoft.com` (Microsoft), and the server that it sends downloads to (under `data.mcr.microsoft.com`) | `packages.microsoft.com` |
| `BASE_IMAGE=...` | The Debian 13 image with that checksum | `public.ecr.aws` (Amazon), and the server that it sends downloads to (in December 2026 `d2glxqk2uabbnd.cloudfront.net`) | `deb.debian.org` |

1. Fill in one of these in `team.env`, or in `.env` for one laptop. For Debian, `team.env` has the address ready.
2. Run `setup.cmd`. If you already have a sandbox, it offers to rebuild it. That deletes the chats with the agent.

The laptop must be able to reach the servers of that image and `pypi.org`, besides the other downloads of the kit. If you closed the web in `rules.txt`, allow GET for these there. Docker Sandboxes itself still tries to reach Docker, but works without an answer.

**Security updates of the image** come only when the sandbox is rebuilt:

- **Azure Linux:** every time you run `setup.cmd`, it looks for a newer image, and offers to rebuild the sandbox when there is one. Microsoft makes a new one about every week or two. Press Enter instead of typing `yes` to keep your sandbox and chats, and do it another time. So run setup at least every month.
- **Debian:** every month, put the newest checksum of the image in `BASE_IMAGE`. Setup then offers to rebuild each sandbox. This shows the checksum in PowerShell:

```
$t = (Invoke-RestMethod 'https://public.ecr.aws/token/?scope=repository:docker/library/debian:pull').token
(Invoke-WebRequest -UseBasicParsing -Method Head -Headers @{ Authorization = "Bearer $t"; Accept = 'application/vnd.oci.image.index.v1+json' } https://public.ecr.aws/v2/docker/library/debian/manifests/trixie-slim).Headers['Docker-Content-Digest']
```

This was tested with Docker Sandboxes 0.57.0. It uses a small file in a format that Docker is replacing (`image/spec.yaml`), so test it before you change `SBX_VERSION`.

## What it leaves alone

- In `presets.ini` it replaces only the sections in `llm/presets.ini` (`[*]` and `[qwen4]`). Your other sections stay. List a section in `REMOVE_PRESETS` to remove it for everyone.
- It makes a backup before it changes `presets.ini` or `start-llm.cmd`.
- It keeps the previous llama.cpp in `llama.cpp.old`, and never deletes old model files.
- It removes sandbox `allow` rules that are not in the kit, after asking. To keep one, put it in `rules.local.txt` next to `rules.txt`. Extra `deny` rules stay.
- It asks again before it rebuilds a sandbox. That deletes the chats with the agent, not your projects.

## Remove it

1. Copy what you want to keep from your `AGENT_DIR`, and close the agent and the model server.
2. Run `sbx rm work` (`work` is your `SANDBOX`). This deletes the sandbox and all chats with the agent. Your projects stay.
3. Uninstall the OpenCode extension in VS Code. If you use Docker Sandboxes for nothing else, uninstall that in Windows too.
4. Remove `AGENT_DIR\bin` from your user PATH (search Windows for "environment variables").
5. Delete the folders `AGENT_DIR` and `LLM_DIR`. Look first whether they hold anything of your own.

If you keep Docker Sandboxes, its settings and rules stay as setup left them. See `sbx settings ls` and `sbx policy ls`.

## Security

- **Default:** the sandbox blocks all network traffic. `rules.txt` opens two paths of the model server on the laptop, and reading (GET, HEAD) over HTTPS. Private address ranges and `DENY_DOMAINS` are blocked.
- **Files:** the sandbox sees `in` (read-only) and `PROJECTS`. It gets your Git name and email, but no passwords, tokens or SSH keys, unless they are in those projects or files.
- **Edits:** inside the sandbox, OpenCode runs in a second lock (`sandbox/open.sh`, using bubblewrap) that lets it change only the project you opened. Other projects, `.git`, `.vscode`, `.idea` and the folder with Git hooks are read-only, and so are `.husky`, `.githooks`, `.devcontainer`, `.vs`, `.venv` and `venv` if they exist, and it has no administrator rights and no Docker in the sandbox. Git and editor settings are locked because they can start programs on Windows, outside the sandbox.
- **Results:** the agent sees a read-only copy of the results of its own project, and only once the data is open. It saves with the command `save-result`, which hands the file to `gate.py`. That refuses names that Windows or another program acts on by itself. You get a warning about files that can run code or open web addresses, such as models, HTML files, and Excel or CSV files with formulas or links that open something. It does not block them.
- **Network:** that lock has no network of its own. Everything goes through `sandbox/gate.py`, which runs outside the lock, so the agent cannot change it. It closes the web when the data is opened. DNS, UDP and IPv6 do not work in the lock, and a filter in the kernel also closes VM sockets, a direct line to the Docker Sandboxes program on Windows.
- **Terminal:** `sandbox/terminal.py` passes on only the terminal commands that OpenCode needs. You can copy from OpenCode as usual. Text from the agent cannot read your clipboard, or show a link that hides its address: with one click, such a link could send customer data out.
- **Downloads:** the model, llama.cpp and OpenCode are checked against a SHA-256 in this repository, the skills against a commit, and the image against its digest, or the image it is built from. With `AZURE_LINUX`, that is the checksum that Microsoft's server gives when you run setup. Linux packages in a built image are checked against the signature of Debian or Microsoft. Python tools are limited by date, not by checksum. Docker Sandboxes comes from winget.
- **On Windows:** setup puts `AGENT_DIR\bin` first in your PATH. The command `opencode` there starts the agent in the sandbox. If you had installed OpenCode on Windows yourself, that command no longer starts it.
- **Admin rights:** needed only to turn on HypervisorPlatform, and by the Docker Sandboxes installer if Windows asks.
- **Model server:** `gate.py` passes on only text, and only to the models in `sandbox/opencode.json`. Other fields are left out, because the model server can also open web addresses, from Windows. A setting that OpenCode must send needs to be in `MODEL_FIELDS` there. Once the data is open, every prompt starts with a secret code, so that a later session cannot find it in the memory for saved prompts. The first answer after that takes longer.
- **Checks:** every time you run setup, it tests these limits from inside the sandbox and says FAIL if one does not hold.

### Zscaler and other company proxies

This was not tested behind a company proxy.

- The sandbox has no network of its own. Its web traffic leaves through the Docker Sandboxes program on Windows, which uses the Windows proxy settings. Docker calls its proxy support experimental.
- Traffic to the model server stays on the laptop.
- The sandbox's HTTPS traffic is opened by Docker Sandboxes to check the rules, and then sent on. The sandbox therefore sees Docker's certificate, not the company's. Windows must trust the company's certificate.
- Zscaler Private Access gives internal sites an address in 100.64.0.0/10 by default. `rules.txt` blocks that range.

### Known limits

- **Review the agent's changes before you run, build or open them in another tool on Windows.** Code, build scripts and new files are not locked. Single files cannot be locked, because Windows ignores capitals: `.PRE-COMMIT-config.yaml` is the same file. So files such as `.pre-commit-config.yaml`, `package.json` and `conftest.py` are only listed when you close the agent, and VS Code extensions can run some before that. Files in `node_modules` are not listed.
- The lock on the project is set inside the sandbox by `open.sh`. The sandbox itself can write to all of `PROJECTS`. Someone who opens a shell in it, without `open.sh`, is not locked.
- Reading any website also makes it possible to send data out inside a web address. If that is not acceptable, replace `allow **:443 GET,HEAD /**` in `rules.txt` with the sites you need. A session that has opened the data folder has no internet, except for questions you approve.
- The check on questions and files finds values from the data, not descriptions such as "the largest bakery in the north", initials, or words that stand for letters. You are the last check. With great effort, a misled agent could also signal something by which packages it installs, which is limited in number but not impossible. Project files are compared with names, emails and long numbers. A single amount, a first name or a value in code is not recognised, so look at the listed files yourself before you type `ok`.
- After a session with data, do not click links in the agent's answers, and do not open HTML files or Markdown previews it made before you have read them as text. A web address or picture can carry data out through your own browser or VS Code.
- Other programs on the laptop are not limited. Another AI tool on Windows, such as Claude Code or Copilot, can read your data and results folders and has internet. Do not use one there.
- The warnings about files in the results folder can miss something. Do not click **Enable Content** or update links in an Excel file that the agent made.
- Values in earlier results are recognised in questions and project files only when they are in a CSV, Excel, Parquet or JSON file. Those in other files, such as a picture, a text file or a trained model, are not.
- This covers only data in `in\files\data`, and Power BI files. Other customer data that you put in `PROJECTS` yourself, such as an Excel or CSV file, or paste into the chat, can be read by a session with internet.
- When you save a Power BI report during a session with internet, it takes at least 5 seconds before the internet closes. A Power BI file inside a ZIP file or the Git history is not noticed.
- Behind a proxy that looks up names itself, the private address ranges are checked by name only. Until `DENY_DOMAINS` lists them, internal websites may be readable. Setup shows a note while the list is empty.
- The model server has no password. Other programs on the same laptop can use it.
