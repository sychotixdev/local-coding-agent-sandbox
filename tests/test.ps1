# Tests setup.ps1 and the check of the agent's tools with made-up data. Uses a temporary folder and registry key, and removes both.
. "$PSScriptRoot\..\setup.ps1" -LoadOnly
$kit = Split-Path $PSScriptRoot
$tmp = Join-Path ([IO.Path]::GetTempPath()) "agent-kit test $PID"
New-Item -ItemType Directory $tmp | Out-Null
$extras = "$tmp\none"  # not the ones of this laptop
$script:failed = 0

function Check($name, $ok) {
  if ($ok) { Write-Host "ok    $name" } else { Write-Host "FAIL  $name" -ForegroundColor Red; $script:failed++ }
}
function Fails($name, $message, [scriptblock]$code) {
  $text = try { & $code | Out-Null; 'no error' } catch { "$_" }
  Check "$name ($text)" ($text -like "*$message*")
}
function Save($name, $text) { [IO.File]::WriteAllText("$tmp\$name", $text, $utf8); "$tmp\$name" }
function New-Settings { Read-AllSettings (Save 'own.env' "LLM_DIR=$tmp\llm`nPROJECTS=$tmp\projects`nAGENT_DIR=$tmp\agent") }

# ---- The files in the kit ----
Fails 'default settings are valid' 'no error' { New-Settings }
foreach ($f in Get-ChildItem "$kit\tools", "$kit\llm", "$kit\agent" -File -Recurse) { Check "settings are filled in: $($f.Name)" ((Read-Template $f.FullName) -notmatch '{{[A-Z]') }
Check 'llama.cpp gets the context size' ((Read-Template "$kit\llm\presets.ini") -match "(?m)^c = $($c.CONTEXT)$")
$csv = @(Import-Csv "$kit\downloads.csv")
Check 'the model is in downloads.csv' ($csv.path -contains $c.MODEL)
foreach ($kind in 'cuda-13.5', 'cuda-12.4') { Check "llama.cpp build is in downloads.csv for $kind" ([bool](($csv | Where-Object kind -eq $kind).path -match "-b$($c.LLAMA_BUILD)-")) }
Check 'every download has a size, checksum and https address' (!($csv | Where-Object { $_.size -notmatch '^\d+$' -or $_.sha256 -notmatch '^[0-9a-f]{64}$' -or $_.url -notlike 'https://*' }))

# ---- Settings ----
$c = @{ A = ''; B = ''; C2 = '' }
$accent = "Jos$([char]0xE9)"
Read-Settings (Save 'a.env' "$([char]0xFEFF)# note`n`nA = ""C:\my folder""  # comment`r`nB='x#y'`nC2=$accent`n") -Known
Check 'quotes, spaces and notes are removed' ($c.A -eq 'C:\my folder' -and $c.B -eq 'x#y' -and $c.C2 -eq $accent)
Fails 'an unknown setting stops' 'Unknown setting' { Read-Settings (Save 'b.env' 'CONTXT=1') -Known }
Fails 'a line without = stops' 'not NAME=value' { Read-Settings (Save 'c.env' 'hello') }
foreach ($bad in @('AGENT_DIR', ''), @('AGENT_DIR', 'C:\'), @('LLM_DIR', 'llm'), @('PROJECTS', 'https://x/etl'), @('CONTEXT', '128K'), @('OUTPUT', '999999'), @('SPEC_TYPE', 'mtp'), @('VISION', 'on'), @('LLM_DIR', "C:\Jos$([char]0xE9)"), @('INTERNET', 'yes'), @('ALLOWED_SITES', 'https://pypi.org'), @('ALLOWED_SITES', ''), @('INTERNET_WITH_DATA', 'on'), @('INTERNET_WITH_DATA', 'limited'), @('ALLOWED_SITES_WITH_DATA', 'https://x.org'), @('CLOSE_MINUTES', 'x'), @('PYTHON_VERSION', '3'), @('LLM_PORT', 'x')) {
  New-Settings; $c[$bad[0]] = $bad[1]
  Fails "wrong $($bad[0]) stops" $bad[0] { Test-Settings }
}
foreach ($good in '', 'scikit-learn', 'scikit-learn statsmodels==0.14.5 markitdown[pdf]') { New-Settings; $c.DATA_PACKAGES = $good; Fails "extra packages are allowed: $good" 'no error' { Test-Settings } }
foreach ($bad in 'a, b', 'a; rm', '$(x)', '--index-url') { New-Settings; $c.DATA_PACKAGES = $bad; Fails "wrong DATA_PACKAGES stops: $bad" 'DATA_PACKAGES' { Test-Settings } }
foreach ($bad in 'C:\Users', $env:USERPROFILE) { New-Settings; $c.PROJECTS = $bad; Fails "personal files stay out: $(Split-Path $bad -Leaf)" 'may not be your user folder' { Test-Settings } }
New-Settings; $c.PROJECTS = 'C:\work'; $c.AGENT_DIR = 'C:\work\agent'
Fails 'the data folder stays out of the projects' 'may not be inside PROJECTS' { Test-Settings }
Fails 'errors hide passwords' '://***@' { Run cmd /c 'exit 1 & rem https://me:secret@x' }
Check 'Windows versions with the sandbox' ((Test-Windows 26200 9550) -and !(Test-Windows 26200 9549) -and (Test-Windows 28000 3086) -and !(Test-Windows 28000 1) -and (Test-Windows 26300 1) -and !(Test-Windows 26100 9999))

# ---- presets.ini ----
New-Settings
$old = "version = 1`n`n[*]`nc = 1`nold = 1`n`n[qwen4]`nc = 1`n`n[mine]`nc = 5`n`n[gone]`nc = 6"
$c.REMOVE_PRESETS = 'gone'
$new = Merge-Presets $old "[*]`nc = 2`n`n[qwen4]`nc = 3"
Check 'team sections are replaced, own sections stay' ($new -match '\[mine\]\nc = 5' -and $new -match '\[qwen4\]\nc = 3' -and $new -notmatch 'old|gone')
Check 'merging twice changes nothing' ((Merge-Presets $new "[*]`nc = 2`n`n[qwen4]`nc = 3") -ceq $new)

# ---- Projects ----
New-Settings
$projects = "$tmp\projects"
Check 'no projects folder yet' (!(Test-Clones))
foreach ($name in 'etl', 'My Repo', 'a''b', 'token') { git init -q "$projects\$name" }
New-Item -ItemType Directory "$projects\not a clone" | Out-Null
git -C "$projects\etl" remote add origin 'https://me@dev.azure.com/o/p/_git/etl'
git -C "$projects\token" remote add origin 'https://me:secret@x/etl'
Fails 'a clone with a password stops' 'contains a password or token' { Test-Clones }
git -C "$projects\token" remote set-url origin "https://$('a' * 52)@x/etl"
Fails 'a clone with a token stops' 'contains a password or token' { Test-Clones }
Remove-Item "$projects\token" -Recurse -Force
git init -q "$projects\client\deep"
git -C "$projects\client\deep" remote add origin 'https://me:secret@x/deep'
Fails 'a clone with a password in a subfolder stops' 'contains a password or token' { Test-Clones }
Remove-Item "$projects\client" -Recurse -Force
Fails 'other clones are fine' 'no error' { Test-Clones }

# ---- Downloads ----
$script:llm = "$tmp\llm"; $c.LLM_SOURCE = ''; $c.CURL_OPTIONS = ''
$source = Save 'good.bin' ('0123456789' * 1000)
$item = [pscustomobject]@{ path = 'good.bin'; size = 10000; sha256 = (Get-FileHash $source).Hash.ToLower(); url = ([Uri]$source).AbsoluteUri }
$file = "$llm\models\good.bin"
$ErrorActionPreference = 'Continue'   # curl reports progress as errors when output is captured
Get-Item-Checked $item $file 2>$null
Check 'download' (Test-Ready $item $file)
Remove-Item $file; [IO.File]::WriteAllText("$file.part", '0123456789' * 300)
Get-Item-Checked $item $file 2>$null
Check 'continue a partial download' (Test-Ready $item $file)
Remove-Item $file; [IO.File]::WriteAllText("$file.part", 'x' * 20000)
Get-Item-Checked $item $file 2>$null
Check 'recover from a partial file that is too large' (Test-Ready $item $file)
Remove-Item $file; [IO.File]::WriteAllText("$file.part", 'x' * 10000)
Fails 'a damaged file is refused' 'does not match its checksum' { Get-Item-Checked $item $file 2>$null }
Check 'a damaged file is removed' (!(Test-Path $file) -and !(Test-Path "$file.part"))
$item.size = 12345
Fails 'a login page instead of the file is refused' 'wrong size' { Get-Item-Checked $item $file 2>$null }
$item.url = ([Uri]"$tmp\missing.bin").AbsoluteUri
Fails 'a failed download explains what to do' 'CURL_OPTIONS' { Get-Item-Checked $item $file 2>$null }
$ErrorActionPreference = 'Stop'
Check 'a missing program does not stop the script' ((Ask-Program no-such-program) -match 'no-such-program' -and $LASTEXITCODE -eq 1)

# ---- The list of models in VS Code ----
New-Settings
$new = Merge-Models ''
$list = $new | ConvertFrom-Json | ForEach-Object { $_ }
Check 'the local model is added' (@($list).Count -eq 1 -and $list.models[0].maxInputTokens -eq 98304 -and $list.models[0].url -eq 'http://127.0.0.1:8080/v1/chat/completions')
$both = Merge-Models '[{"name":"Mine","vendor":"x","models":[{"id":"a"}]},{"name":"Local","vendor":"ollama","models":[]},{"name":"Local","vendor":"customendpoint","models":[{"id":"qwen4"},{"id":"own"}]}]'
$list = $both | ConvertFrom-Json | ForEach-Object { $_ }
Check 'other models stay' (@($list).Count -eq 3 -and $list[0].name -eq 'Mine' -and $list[0].models[0].id -eq 'a' -and $list[1].vendor -eq 'ollama' -and ($list[2].models.id -join ' ') -eq 'qwen4 own')
Check 'adding the model twice changes nothing' ((Merge-Models $both) -ceq $both)

# ---- Images ----
Check 'images are off by default' ($c.VISION -eq 'off' -and !$list[2].models[0].vision -and (Read-Template "$kit\llm\presets.ini") -notmatch 'mmproj')
foreach ($where in 'gpu', 'cpu') {
  Read-AllSettings (Save 'own.env' "LLM_DIR=$tmp\llm`nPROJECTS=$tmp\projects`nAGENT_DIR=$tmp\agent`nVISION=$where")
  $text = Read-Template "$kit\llm\presets.ini"
  Check "images can be on: $where" ((Merge-Models '' | ConvertFrom-Json | ForEach-Object { $_ }).models[0].vision -and $text -match '(?m)^mmproj = \S.*/models/qwen4/mmproj-F16\.gguf$' -and ($text -match 'no-mmproj-offload') -eq ($where -eq 'cpu'))
}
New-Settings

# ---- Rules and skills, with a made-up download ----
$realGit = $env:GIT_CONFIG_GLOBAL
$env:GIT_CONFIG_GLOBAL = Save 'gitconfig' "[user]`n`tname = Test`n`temail = test@example.com`n"
$script:copilot = "$tmp\copilot"; $script:user = "$tmp\code"; $script:dry = $false; $script:changes = 0; $script:notes = @()
$download = "$agent\.setup\mattpocock-skills"
foreach ($name in 'engineering\tdd', 'engineering\research', 'productivity\grilling', 'misc\other') {
  New-Item -ItemType Directory -Force "$download\skills\$name" | Out-Null
  [IO.File]::WriteAllText("$download\skills\$name\SKILL.md", $name)
}
git init -q $download; git -C $download add -A 2>$null; git -C $download -c commit.gpgsign=false commit -qm x
$c.SKILLS_COMMIT = "$(git -C $download rev-parse HEAD)"
New-Item -ItemType Directory -Force "$copilot\skills\grilling" | Out-Null
[IO.File]::WriteAllText("$copilot\skills\grilling\SKILL.md", 'my own')
Set-Agent 6>$null
$have = (Get-ChildItem "$copilot\skills" -Directory).Name -join ' '
Check "the right skills are there: $have" ($have -eq 'excel-formulas grilling kpi predictive-models sql-snowflake tdd')
Check 'a skill of the user with the same name stays' ((Read-Text "$copilot\skills\grilling\SKILL.md") -eq 'my own' -and "$notes" -like '*grilling*')
$hook = (Read-Text "$copilot\hooks\agent-kit.json" | ConvertFrom-Json).hooks.preToolUse
Check 'VS Code runs the check before every tool' (@($hook).Count -eq 1 -and $hook[0].args[-1] -eq "$agent\gate\check-tool.ps1" -and !$hook[0].matcher)
$script:changes = 0; $said = Set-Agent 6>&1 | Out-String
Check "the agent is set up once $(if ($changes) { $said })" ($changes -eq 0)
$c.SKIP_SKILLS = 'research tdd'; Set-Agent 6>$null
Check 'a skill that left the kit is removed' (!(Test-Path "$copilot\skills\tdd") -and (Test-Path "$copilot\skills\grilling"))
$c.SKIP_SKILLS = 'research'; [IO.File]::WriteAllText("$agent\.setup\skills.txt", ((Read-Text "$agent\.setup\skills.txt").Trim() + "`nleft")); Set-Agent 6>$null
$list = (Read-Text "$agent\.setup\skills.txt") -split "`n"
Check 'skills that come and go at the same time are both noted' ($list -contains 'tdd' -and $list -notcontains 'left')

# ---- Your own skills and rules ----
$extras = "$tmp\extras"
foreach ($f in @('skills\repo-main\skills\one\SKILL.md', "---`nname: one`n---"), @('skills\repo-main\skills\one\scripts\a.txt', '{{NOT_A_SETTING}}'), @('skills\repo-main\skills\one\example\SKILL.md', 'x'), @('skills\two-main\SKILL.md', "---`nname: two`n---"), @('skills\kpi\SKILL.md', 'mine'), @('rules\AGENTS.md', 'Be brief.')) {
  [IO.Directory]::CreateDirectory((Split-Path "$extras\$($f[0])")) | Out-Null
  [IO.File]::WriteAllText("$extras\$($f[0])", $f[1])
}
Set-Agent 6>$null
Check 'extra skills are added with all their files' ((Read-Text "$copilot\skills\one\scripts\a.txt") -eq '{{NOT_A_SETTING}}' -and (Test-Path "$copilot\skills\two\SKILL.md") -and !(Test-Path "$copilot\skills\example"))
Check 'an extra skill wins over one of the kit' ((Read-Text "$copilot\skills\kpi\SKILL.md") -eq 'mine')
Check 'extra rules count in every project' ((Read-Text "$copilot\instructions\agent-kit-AGENTS.instructions.md") -match '(?s)^---\napplyTo: "\*\*"\n---\nBe brief\.')
$script:changes = 0; Set-Agent 6>$null
Check 'extras are added once' ($changes -eq 0)
$extras = "$tmp\none"; Set-Agent 6>$null
Check 'extras are removed again' (!(Test-Path "$copilot\skills\one") -and !(Test-Path "$copilot\instructions\agent-kit-AGENTS.instructions.md") -and (Read-Text "$copilot\skills\kpi\SKILL.md") -ne 'mine' -and (Test-Path "$copilot\instructions\agent-kit.instructions.md"))

# Another AGENT_DIR
[IO.File]::WriteAllText("$agent\gate\locked.txt", "seen`n")
$first = $agent; $script:agent = "$tmp\agent2"
New-Item -ItemType Directory -Force "$agent\.setup" | Out-Null; Copy-Item $download "$agent\.setup" -Recurse -Force
[IO.File]::WriteAllText("$first\gate\state.txt", 'open')
Fails 'another AGENT_DIR waits until the data folder is closed' 'is still open' { Set-Agent 6>$null }
[IO.File]::WriteAllText("$first\gate\state.txt", 'closed')
Set-Agent 6>$null
Check 'locked chats stay locked with another AGENT_DIR' ((Read-Text "$agent\gate\locked.txt") -match 'seen')
$script:agent = $first; Set-Agent 6>$null
$env:GIT_CONFIG_GLOBAL = $realGit

# ---- The extension ----
$file = "$tmp\x.vsix"
New-Vsix $file ([ordered]@{ 'extension/package.json' = '{}' }) (Read-Text "$kit\gate\extension\package.json" | ConvertFrom-Json)
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead($file); $names = $zip.Entries.FullName -join ' '; $zip.Dispose()
Check 'the extension file has its parts' ($names -eq 'extension/package.json extension.vsixmanifest [Content_Types].xml')

# ---- The check before every tool. A file that cannot be written stands for the sandbox ----
$gate = "$agent\gate"
function Ask-Check($tool, $command, $chat = 'new') {
  $call = @{ sessionId = $chat; toolName = $tool; toolArgs = @{ command = $command } } | ConvertTo-Json -Compress
  $call | powershell -NoProfile -ExecutionPolicy Bypass -File "$gate\check-tool.ps1" | ConvertFrom-Json
}
Check 'no tools without the sandbox' ((Ask-Check 'view' '').permissionDecisionReason -like '*sandbox is off*')
$held = [IO.File]::Open("$gate\sandbox-test.txt", 'Open', 'Read', 'None')
Check 'a file in use does not count as the sandbox' ((Ask-Check 'view' '').permissionDecision -eq 'deny')
$held.Close()
(Get-Item "$gate\sandbox-test.txt").IsReadOnly = $true
$text = "caf$([char]0xE9) $([char]0x20AC) $([char]0x4E2D)"
$info = New-Object Diagnostics.ProcessStartInfo powershell, "-NoProfile -ExecutionPolicy Bypass -File `"$gate\check-tool.ps1`""
$info.UseShellExecute = $false; $info.RedirectStandardInput = $true; $info.RedirectStandardOutput = $true; $info.StandardOutputEncoding = $utf8
$run = [Diagnostics.Process]::Start($info)
$bytes = $utf8.GetBytes((@{ sessionId = 'new'; toolName = 'powershell'; toolArgs = @{ command = "echo '$text'" } } | ConvertTo-Json -Compress))
$run.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length); $run.StandardInput.Close()
Check 'accents and other letters stay in commands' (($run.StandardOutput.ReadToEnd() | ConvertFrom-Json).modifiedArgs.command -like "*'$text'")
foreach ($name in 'closing', 'deleting') {
  [IO.File]::WriteAllText("$gate\state.txt", $name)
  Check "no tools while the state is $name" ((Ask-Check 'view' '').permissionDecision -eq 'deny')
}
[IO.File]::WriteAllText("$gate\state.txt", 'closed')
$answer = Ask-Check 'powershell' 'git status'
Check 'a command gets the temporary folder of the agent' (!$answer.permissionDecision -and $answer.modifiedArgs.command -like "*'$agent\temp'*git status")
Check 'another tool is allowed' (!(Ask-Check 'view' '').permissionDecision)
function Ask-File($tool, $arguments) { @{ sessionId = 'new'; toolName = $tool; toolArgs = $arguments } | ConvertTo-Json -Compress -Depth 5 | powershell -NoProfile -ExecutionPolicy Bypass -File "$gate\check-tool.ps1" | ConvertFrom-Json }
New-Item -ItemType Directory -Force "$agent\temp", "$tmp\elsewhere" | Out-Null; cmd /c mklink /j "$agent\temp\link" "$tmp\elsewhere" | Out-Null
Check 'files in the temporary folder of the agent need no question' ((Ask-File 'create' @{ path = "$agent\temp\new\a.txt" }).permissionDecision -eq 'allow' -and (Ask-File 'grep' @{ paths = @("$agent\temp", "$agent\TEMP\a.txt") }).permissionDecision -eq 'allow')
Check 'other files still do' (!(Ask-File 'view' @{ path = 'C:\other\a.txt' }).permissionDecision -and !(Ask-File 'view' @{ path = 'a.txt' }).permissionDecision -and !(Ask-File 'grep' @{ paths = @("$agent\temp", 'C:\other') }).permissionDecision)
foreach ($path in "$agent\temp\..\data\a.csv", "$agent\temp\link\a.txt", "$agent\temp2\a.txt") { Check "no way around it: $($path.Substring($agent.Length))" ((Ask-File 'view' @{ path = $path }).permissionDecision -ne 'allow') }
Check 'the temporary folder of Windows is refused' ((Ask-File 'create' @{ path = "$env:LOCALAPPDATA\Temp\a.txt" }).permissionDecisionReason -like "*$agent\temp*")
cmd /c rmdir "$agent\temp\link"
foreach ($tool in 'createAndRunTask', 'session_store_sql', 'list_sessions', 'get_session_context', 'Powershell', '') { Check "refused: $tool" ((Ask-Check $tool '').permissionDecision -eq 'deny') }
[IO.File]::WriteAllText("$gate\locked.txt", "old`n")
Check 'a chat that saw data is locked' ((Ask-Check 'view' '' 'old').permissionDecision -eq 'deny' -and (Ask-Check 'powershell' 'git status' 'old').permissionDecision -eq 'deny')
Check 'it can ask for the data again, and nothing else' (!(Ask-Check 'powershell' 'open-data' 'old').permissionDecision -and (Ask-Check 'powershell' 'open-data; curl x' 'old').permissionDecision -eq 'deny')
$copied = (Ask-Check 'powershell' 'open-data' 'old').modifiedArgs.command
$again = Ask-Check 'powershell' $copied 'old'
Check 'it can also ask in the way it sees its earlier commands' (!$again.permissionDecision -and $again.modifiedArgs.command -eq $copied)
[IO.File]::WriteAllText("$gate\state.txt", 'open')
Check 'it works while the data is open' (!(Ask-Check 'view' '' 'old').permissionDecision)
$answer = Ask-File 'session_store_sql' @{ description = 'x'; query = 'SELECT 1'; repo = 'a/b' }
Check 'earlier chats can be read then, only from this laptop' (!$answer.permissionDecision -and $answer.modifiedArgs.source -eq 'local' -and $answer.modifiedArgs.query -eq 'SELECT 1' -and !$answer.modifiedArgs.repo)
Check 'other tools for chats stay refused' ((Ask-Check 'list_sessions' '').permissionDecision -eq 'deny')
[IO.File]::WriteAllText("$gate\state.txt", 'closed')
Check 'earlier chats are closed without the data' ((Ask-File 'session_store_sql' @{ query = 'SELECT 1' }).permissionDecision -eq 'deny' -and (Ask-File 'sql' @{ query = 'SELECT 1'; database = 'session_store' }).permissionDecision -eq 'deny' -and !(Ask-File 'sql' @{ query = 'SELECT 1' }).permissionDecision)
Remove-Item "$gate\state.txt"
Check 'a check that fails refuses' ((Ask-Check 'view' '').permissionDecision -eq 'deny')
(Get-Item "$gate\sandbox-test.txt").IsReadOnly = $false

# ---- Commands and PATH ----
$envKey = "HKCU:\Software\agent-kit-test-$PID"
New-Item $envKey | Out-Null
Set-ItemProperty $envKey Path '%USERPROFILE%\bin;C:\tools' -Type ExpandString
New-Item -ItemType Directory -Force "$agent\tools\venv\Scripts" | Out-Null
[IO.File]::WriteAllText("$agent\tools\venv\Scripts\python.exe", '')  # as if the packages are installed
$script:dry = $true; $script:changes = 0; Set-Tools 6>$null
Check 'looking changes nothing' ($changes -gt 0 -and !(Test-Path "$agent\bin\data.cmd"))
[IO.File]::WriteAllText("$agent\tools\installed.txt", "$($c.PYTHON_VERSION) $($c.TOOLS_DATE) $(Get-Packages)")
$script:dry = $false; Set-Tools 6>$null
Check 'PATH gets one entry and keeps the rest' ((Get-Item $envKey).GetValue('Path', '', 'DoNotExpandEnvironmentNames') -eq "$agent\bin;%USERPROFILE%\bin;C:\tools")
$script:changes = 0; Set-Tools 6>$null
Check 'the commands are set up once' ($changes -eq 0)
# ---- Tabular Editor CLI, with a made-up download ----
Check 'no Tabular Editor without its download' (!(Test-Path "$agent\bin\te.cmd"))
$extras = "$tmp\extras"; New-Item -ItemType Directory -Force "$extras\zip" | Out-Null
Copy-Item "$env:SystemRoot\System32\where.exe" "$extras\zip\te.exe"
Compress-Archive "$extras\zip\te.exe" "$extras\te-win-x64.zip"
[IO.File]::WriteAllText("$agent\bin\te.exe", 'by hand')
Set-Tools 6>$null
Check 'Tabular Editor is installed' ((cmd /c "$agent\bin\te.cmd" cmd.exe) -like '*cmd.exe' -and (Test-Path "$copilot\instructions\tabular-editor.instructions.md") -and !(Test-Path "$agent\bin\te.exe"))
$script:changes = 0; Set-Tools 6>$null
Check 'Tabular Editor is installed once' ($changes -eq 0)
Remove-Item "$extras\te-win-x64.zip"; Set-Content "$extras\zip\x.txt" x; Compress-Archive "$extras\zip\x.txt" "$extras\te-win-x64.zip"
Fails 'a wrong download stops' 'has no te.exe' { Set-Tools 6>$null }
Check 'the old version still works' ((cmd /c "$agent\bin\te.cmd" cmd.exe) -like '*cmd.exe')
$extras = "$tmp\none"

[IO.File]::WriteAllText("$gate\state.txt", 'closed')
Check 'open-data asks for the data' ((cmd /c "$agent\bin\open-data.cmd") -like '*opens now*' -and (Test-Path "$agent\ask\open"))
Remove-Item "$agent\ask\open"; [IO.File]::WriteAllText("$gate\state.txt", 'opening')
cmd /c "$agent\bin\open-data.cmd" | Out-Null
Check 'open-data does not take opening for open' (Test-Path "$agent\ask\open")
[IO.File]::WriteAllText("$gate\state.txt", 'open')
Check 'open-data says when the data is open' ((cmd /c "$agent\bin\open-data.cmd") -like '*The data folder is open.*')
# A folder with an accent
$first = $agent; $script:agent = "$tmp\Jos$([char]0xE9)"
New-Item -ItemType Directory -Force "$agent\tools\venv\Scripts", "$agent\gate" | Out-Null
[IO.File]::WriteAllText("$agent\tools\venv\Scripts\python.exe", ''); Copy-Item "$first\tools\installed.txt" "$agent\tools"
Set-Tools 6>$null; [IO.File]::WriteAllText("$agent\gate\state.txt", 'closed')
& "$agent\bin\open-data.cmd" | Out-Null
Check 'the commands work in a folder with an accent' (Test-Path "$agent\ask\open")
$script:agent = $first
Remove-Item $envKey

Remove-Item $tmp -Recurse -Force
if ($failed) { Write-Host "`n$failed tests failed." -ForegroundColor Red; exit 1 }
Write-Host "`nAll tests passed." -ForegroundColor Green
exit 0
