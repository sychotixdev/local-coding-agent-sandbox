# Tests the functions in setup.ps1 with made-up data. Uses a temporary folder and registry key, and removes both.
. "$PSScriptRoot\..\setup.ps1" -LoadOnly
$kit = Split-Path $PSScriptRoot
$tmp = Join-Path ([IO.Path]::GetTempPath()) "agent-kit test $PID"
New-Item -ItemType Directory $tmp | Out-Null
$script:failed = 0

function Check($name, $ok) {
  if ($ok) { Write-Host "ok    $name" } else { Write-Host "FAIL  $name" -ForegroundColor Red; $script:failed++ }
}
function Fails($name, $message, [scriptblock]$code) {
  $text = try { & $code | Out-Null; 'no error' } catch { "$_" }
  Check "$name ($text)" ($text -like "*$message*")
}
function New-Settings {
  $script:c = @{}
  Read-Settings "$kit\.env.example"
  Read-Settings "$kit\team.env"
  $c.DENY_DOMAINS = 'corp.example.com'
  $c.LLM_PATH = 'C:/llm'
  $c.DENY_TESTS = 'https://corp.example.com'
}
function Save($name, $text) { [IO.File]::WriteAllText("$tmp\$name", $text, $utf8); "$tmp\$name" }

# ---- The files in the kit ----
New-Settings
Fails 'default settings are valid' 'no error' { Test-Settings }
foreach ($f in Get-ChildItem "$kit\sandbox", "$kit\llm" -File) { Check "settings are filled in: $($f.Name)" ((Read-Template $f.FullName) -notmatch '{{') }
$json = Read-Template "$kit\sandbox\opencode.json" | ConvertFrom-Json
Check 'OpenCode gets the context size' ($json.providers.local.models.qwen4.limit.context -eq $c.CONTEXT)
Check 'notifications are off by default' ((Read-Template "$kit\sandbox\open.sh").Contains('{"attention":{"notifications":false}}'))
$c.NOTIFICATIONS = 'true'
Check 'notifications can be turned on' ((Read-Template "$kit\sandbox\open.sh").Contains('{"attention":{"notifications":true}}'))
New-Settings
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
foreach ($bad in @('AGENT_DIR', ''), @('AGENT_DIR', 'C:\'), @('LLM_DIR', 'llm'), @('PROJECTS', 'https://x/etl'), @('CONTEXT', '128K'), @('MEMORY', '6'), @('SANDBOX', 'my box'), @('OUTPUT', '999999'), @('NOTIFICATIONS', 'yes'), @('AZURE_LINUX', 'yes'), @('SPEC_TYPE', 'mtp'), @('RESULTS_DAYS', 'x')) {
  New-Settings; $c[$bad[0]] = $bad[1]
  Fails "wrong $($bad[0]) stops" $bad[0] { Test-Settings }
}

foreach ($good in '', 'scikit-learn', 'scikit-learn statsmodels==0.14.5 markitdown[pdf]') { New-Settings; $c.DATA_PACKAGES = $good; Fails "extra packages are allowed: $good" 'no error' { Test-Settings } }
foreach ($bad in 'a, b', 'a; rm', '$(x)', '--index-url') { New-Settings; $c.DATA_PACKAGES = $bad; Fails "wrong DATA_PACKAGES stops: $bad" 'DATA_PACKAGES' { Test-Settings } }
New-Settings; $c.DATA_PACKAGES = 'some-package'
Check 'extra packages are installed, and the agent is told' ((Read-Template "$kit\sandbox\build.sh") -match "xlsx\]' some-package\n" -and (Read-Template "$kit\sandbox\AGENTS.md") -match 'added to it: some-package')
New-Settings; $c.BASE_IMAGE = 'public.ecr.aws/docker/library/debian:trixie-slim'
Fails 'a base image without a checksum stops' 'BASE_IMAGE' { Test-Settings }
$c.BASE_IMAGE = [regex]::Match([IO.File]::ReadAllText("$kit\team.env"), '(?m)^#BASE_IMAGE=(\S+)').Groups[1].Value
Fails 'the base image in team.env is valid' 'no error' { Test-Settings }

# ---- presets.ini ----
New-Settings
$old = "version = 1`n`n[*]`nc = 1`nold = 1`n`n[qwen4]`nc = 1`n`n[mine]`nc = 5`n`n[gone]`nc = 6"
$c.REMOVE_PRESETS = 'gone'
$new = Merge-Presets $old "[*]`nc = 2`n`n[qwen4]`nc = 3"
Check 'team sections are replaced, own sections stay' ($new -match '\[mine\]\nc = 5' -and $new -match '\[qwen4\]\nc = 3' -and $new -notmatch 'old|gone')
Check 'merging twice changes nothing' ((Merge-Presets $new "[*]`nc = 2`n`n[qwen4]`nc = 3") -ceq $new)

# ---- Rules and projects ----
$realKit = $kit; $kit = $tmp
$c.DENY_DOMAINS = '**.corp.example.com, example.local'
Save 'rules.txt' "# note`n deny   10.0.0.0/8`nallow **:443 GET,HEAD /**`n" | Out-Null
$rules = Get-Rules
Check 'rules and domains' (($rules -join ';') -ceq 'deny 10.0.0.0/8;allow **:443 GET,HEAD /**;deny corp.example.com;deny **.corp.example.com;deny example.local;deny **.example.local')
$c.DENY_DOMAINS = ','
Check 'an empty domain list is allowed' (@(Get-Rules).Count -eq 2)
foreach ($bad in 'deny: 10.0.0.0/8', 'dney 10.0.0.0/8', 'allow **:443', 'deny') { Save 'rules.txt' $bad | Out-Null; Fails "wrong rule stops: $bad" 'not a rule' { Get-Rules } }
$kit = $realKit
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
New-Settings
foreach ($bad in 'C:\Users', $env:USERPROFILE) { $c.PROJECTS = $bad; Fails "personal files stay out: $(Split-Path $bad -Leaf)" 'may not be your user folder' { Test-Settings } }
New-Settings; $c.PROJECTS = 'C:\work'; $c.AGENT_DIR = 'C:\work\agent'
Fails 'the data folder stays out of the projects' 'may not be inside PROJECTS' { Test-Settings }
Fails 'errors hide passwords' '://***@' { Run cmd /c 'exit 1 & rem https://me:secret@x' }

# ---- Tabular Editor CLI is optional ----
$realGit = $env:GIT_CONFIG_GLOBAL
$env:GIT_CONFIG_GLOBAL = Save 'gitconfig' "[user]`n`tname = Test`n`temail = test@example.com`n"
$kit = "$tmp\kit"; $agent = "$tmp\agent"; $in = "$tmp\in"; $script:dry = $false
Copy-Item $realKit $kit -Recurse
Remove-Item "$kit\tabular-editor\*.gz"
git init -q "$in\files\mattpocock-skills"
git -C "$in\files\mattpocock-skills" -c commit.gpgsign=false commit -q --allow-empty -m x
$c.SKILLS_COMMIT = "$(git -C "$in\files\mattpocock-skills" rev-parse HEAD)"
$script:notes = @(); Set-Files 6>$null; $without = $files
Check 'the data folder is there' (Test-Path "$in\files\data\README.txt")
Check 'the results folder is there, outside the folder that the agent can always read' ((Test-Path "$agent\results\README.txt") -and !(Test-Path "$in\results"))
Check 'setup says when Tabular Editor is missing' ("$notes" -like '*te-linux-x64.tar.gz*')
$guides = @([regex]::Matches((Read-Text "$kit\agent\data-work.md"), '\*\*(\w+\.md)\*\*') | ForEach-Object { $_.Groups[1].Value } | Sort-Object)
Check 'every guide for the agent is named in data-work.md, and is there' ($guides -and "$guides" -eq "$((Get-ChildItem "$in\files\team\guides" -File).Name | Sort-Object)")
Check 'no Tabular Editor without its download' (!(Test-Path "$in\files\tabular-editor") -and (Test-Path "$in\files\team\working-rules.md"))
Save 'kit\tabular-editor\te-linux-x64.tar.gz' 'one' | Out-Null
Set-Files 6>$null; $with = $files
Check 'Tabular Editor is added, and the sandbox updated' ((Test-Path "$in\files\tabular-editor\rules.md") -and $with -ne $without)
$script:changes = 0; $script:notes = @(); Set-Files 6>$null
Check 'Tabular Editor is added once' ($changes -eq 0 -and !$notes -and $files -eq $with)
Save 'kit\tabular-editor\te-linux-x64.tar.gz' 'two' | Out-Null
Set-Files 6>$null
Check 'a new version is installed' ($files -ne $with -and (Read-Text "$in\files\tabular-editor\te-linux-x64.tar.gz") -eq 'two')
Remove-Item "$kit\tabular-editor\*.gz"
Set-Files 6>$null
Check 'Tabular Editor is removed again' (!(Test-Path "$in\files\tabular-editor") -and $files -eq $without)
$kit = $realKit; $env:GIT_CONFIG_GLOBAL = $realGit

# ---- Downloads ----
$llm = "$tmp\llm"; $c.LLM_SOURCE = ''; $c.CURL_OPTIONS = ''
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

# ---- sbx, with a stand-in that records what it is asked to do ----
function sbx {
  $script:calls += "$args"
  $global:LASTEXITCODE = 0
  if ("$args" -like '*settings ls*') { '[{"key":"telemetry.disabled","value":true},{"key":"model.server.enabled","value":false},{"key":"ssh.agentForwardingEnabled","value":false}]' }
  if ("$args" -like '*settings get feature.ssh*') { '{"enabled":' + $script:sshOn + ',"variant":""}' }
  if ("$args" -like '*policy ls*') { @{ rules = $script:policy } | ConvertTo-Json -Depth 5 }
}
function New-Rule($id, $decision, $where, $methods, $path, $scope = 'global') {
  $r = @{ id = $id; decision = $decision; scope = $scope; editable = $true; resource_type = 'network'; resources = @($where) }
  if ($methods) { $r.methods = @($methods -split ','); $r.http_targets = @(@{ path = $path }) }
  $r
}
$agent = "$tmp\agent"; $box = 'work'; $script:dry = $false; $script:changes = 0
$base = @(@{ id = 'default-deny-all'; decision = 'deny'; scope = 'global'; editable = $false; resource_type = 'network'; resources = @('**') })
$n = 0
$good = foreach ($rule in Get-Rules) { $k, $w, $m, $p = $rule -split ' '; $n++; New-Rule "r$n" $k $w $m $p }

$script:calls = @(); $script:policy = $base; $script:sshOn = 'false'
Set-Sbx 6>$null
Check 'ssh is turned on where Docker could not do it' ($calls -contains 'settings set feature.ssh true')
Check 'a clean laptop gets every rule' (@($calls -like 'policy deny*').Count + @($calls -like 'policy allow*').Count -eq @(Get-Rules).Count)
Check 'deny rules come first' ([array]::IndexOf($calls, @($calls -like 'policy allow*')[0]) -gt [array]::IndexOf($calls, @($calls -like 'policy deny*')[-1]))

$script:calls = @(); $script:policy = $base + $good; $script:sshOn = 'true'
Set-Sbx 6>$null
Check 'nothing to do when the rules are right' (!($calls -match 'policy (allow|deny|rm)|settings set|restart'))

$script:calls = @()
$script:policy = $base + $good + (New-Rule 'open1' 'allow' '**') + (New-Rule 'open2' 'allow' '**' $null $null 'sandbox:work') + (New-Rule 'other' 'allow' '**' $null $null 'sandbox:demo') + (New-Rule 'extra' 'deny' 'bad.example')
Set-Sbx 6>$null
Check 'rules opened by hand are removed' (@($calls -match 'policy rm').Count -eq 2 -and $calls -match 'open1' -and $calls -match 'open2 --force --sandbox work')

$script:policy = @(@{ id = 'default-allow-all'; decision = 'allow'; scope = 'global'; editable = $false; resource_type = 'network'; resources = @('**') })
Fails 'an open default stops' 'does not block by default' { Set-Sbx 6>$null }

# ---- The sandbox image: from Docker Hub, or built here ----
New-Settings; $projects = "$tmp\projects"; $kit = "$tmp\kit"
$script:calls = @(); New-Box @(Get-Image)
Check 'the image from Docker Hub is used as before' ("$($calls -match '^create')".Contains("$($c.SBX_IMAGE) $agent\start") -and !($calls -match 'template|--pull') -and (Read-Text "$agent\.setup\image.txt") -eq $c.SBX_IMAGE)
$c.BASE_IMAGE = 'public.ecr.aws/x@sha256:' + 'a' * 64; $name = Get-ImageName
Check 'the built image has a name of its own' ($name -match '^agent-base:[0-9a-f]{12}$' -and $name -eq (Get-ImageName))
# Azure Linux: the newest image, or the one from last time when Microsoft does not answer
function curl.exe { $global:LASTEXITCODE = 0; $script:answer }
$c.BASE_IMAGE = ''; $script:answer = 'Docker-Content-Digest: sha256:' + 'b' * 64
Set-AzureLinux
Check 'the newest Azure Linux is not used unless you ask for it' (!$c.BASE_IMAGE)
$c.AZURE_LINUX = 'true'; Set-AzureLinux
$azure = 'mcr.microsoft.com/azurelinux/base/core@sha256:' + 'b' * 64
Check 'AZURE_LINUX uses the newest image' ($c.BASE_IMAGE -eq $azure)
$script:answer = 'curl: (6) no such host'; $c.BASE_IMAGE = ''
Fails 'AZURE_LINUX stops when there is no image yet' 'mcr.microsoft.com' { Set-AzureLinux }
[IO.File]::WriteAllText("$agent\.setup\base.txt", $azure, $utf8)
Set-AzureLinux 6>$null
Check 'and otherwise goes on with the image from last time' ($c.BASE_IMAGE -eq $azure)
Remove-Item function:curl.exe
$c.BASE_IMAGE = 'public.ecr.aws/x@sha256:' + 'a' * 64
# A saved sandbox, as sbx writes it
New-Item -ItemType Directory "$tmp\saved\blobs" | Out-Null
Save 'saved\manifest.json' '[{"Config":"blobs/c","RepoTags":["x"],"Layers":["blobs/a","blobs/b"]}]' | Out-Null
Save 'saved\blobs\c' '{"architecture":"amd64","os":"linux","config":{"Cmd":["bash"]},"rootfs":{"type":"layers","diff_ids":["sha256:1","sha256:2"]}}' | Out-Null
Save 'saved\blobs\a' 'a' | Out-Null; Save 'saved\blobs\b' 'b' | Out-Null
$realSbx = ${function:sbx}; $tar = "$env:SystemRoot\System32\tar.exe"
function sbx {
  $script:calls += "$args"; $global:LASTEXITCODE = 0
  if ("$args" -like 'exec*' -and $script:broken) { $global:LASTEXITCODE = 1 }
  if ("$args" -like 'template save*') { & $tar -cf $args[-1] -C "$tmp\saved" manifest.json blobs }
  if ("$args" -like 'template load*') { New-Item -ItemType Directory -Force "$tmp\loaded" | Out-Null; & $tar -xf $args[-1] -C "$tmp\loaded" }
}
$script:broken = $true; $script:calls = @()
Fails 'a failed build says what the laptop must reach' 'public.ecr.aws' { New-Box @(Get-Image) }
Check 'the temporary sandbox is removed then, and nothing else is made' ($calls[-1] -eq 'rm agent-kit-build --force' -and !($calls -match '^create --clone|load'))
$script:broken = $false; $script:calls = @(); New-Box @(Get-Image) 6>$null
Check 'the built image is used without Docker Hub' (@($calls -like "create --clone * --pull never $agent\.setup\image $agent\start *").Count -eq 1 -and (Read-Text "$agent\.setup\image\spec.yaml") -like "*image: $name*")
$list = Read-Text "$tmp\loaded\manifest.json" | ConvertFrom-Json | ForEach-Object { $_ }
$config = Read-Text "$tmp\loaded\config.json" | ConvertFrom-Json
Check 'the built image starts as the user agent and keeps its layers' ($list.RepoTags -eq $name -and "$($list.Layers)" -eq 'a b' -and $config.config.User -eq 'agent' -and "$($config.config.Cmd)" -eq 'sleep infinity' -and @($config.rootfs.diff_ids).Count -eq 2)
Check 'the files of the build are removed' (!(Test-Path "$agent\.setup\build"))
${function:sbx} = $realSbx
$kit = $realKit; New-Settings

# ---- The results folder is connected once, also to a sandbox of an older version ----
$c.CPUS = '4'; $c.MEMORY = '6g'; $projects = "$tmp\projects"; $files = 'x'
New-Item -ItemType Directory -Force "$agent\.setup" | Out-Null
$projects | Set-Content "$agent\.setup\projects.txt"
function Get-Box { [pscustomobject]@{ id = 'x'; cpus = 4; memory = '6g'; mounts = $script:mounts } }
function Wait-Sessions { $script:calls += 'wait' }
function In-Box($command) { $script:calls += "in-box $command" }
$script:calls = @(); $script:mounts = @("$tmp\in:/in:ro", "${projects}:/projects")
Set-Box 6>$null
$at = [array]::IndexOf($calls, "mount work $agent\results:/results")
Check 'an existing sandbox gets the results folder, before its tools are updated' ($at -gt 0 -and $calls[$at - 1] -eq 'wait' -and $at -lt [array]::IndexOf($calls, 'in-box bash /in/setup/build.sh') -and !($calls -match 'umount|^rm'))
$script:calls = @(); $script:mounts += "$agent\results:/results"
Set-Box 6>$null
Check 'the results folder is connected once' (!$calls)
$script:calls = @(); $script:mounts = @("C:\old agent\results:/results")
Set-Box 6>$null
Check 'another results folder is disconnected first' (($calls -match 'mount') -join ';' -eq "umount work C:\old agent\results:/results;mount work $agent\results:/results")

# ---- winget is needed only when sbx is missing or old ----
function Get-CimInstance { [pscustomobject]@{ InstallState = 1 } }
$script:dry = $true
function Has($program) { $program -notin 'sbx', 'winget' }
Fails 'no winget and no sbx stops' 'no winget' { Set-Windows 6>$null }
function Has($program) { $program -ne 'winget' }
Fails 'no winget is fine when sbx is there' 'no error' { Set-Windows 6>$null }

# ---- The command opencode, with a made-up PATH ----
function code { 'sst-dev.opencode' }
function Has($program) { $true }
$script:dry = $false; $script:notes = @()
$envKey = "HKCU:\Software\agent-kit-test-$PID"
New-Item $envKey | Out-Null
Set-ItemProperty $envKey Path '%USERPROFILE%\bin;C:\tools' -Type ExpandString
Set-Command 6>$null
Check 'PATH gets one entry and keeps the rest' ((Get-Item $envKey).GetValue('Path', '', 'DoNotExpandEnvironmentNames') -eq "$agent\bin;%USERPROFILE%\bin;C:\tools")
Check 'the command data opens the data folder' ((Read-Text "$agent\bin\data.cmd") -like '*in\files\data*')
Check 'the command results opens the results folder' ((Read-Text "$agent\bin\results.cmd") -like '*..\results*')
Check 'the command knows the folders' ((Read-Text "$agent\bin\agent.json" | ConvertFrom-Json).shared -eq $in)
$script:changes = 0; Set-Command 6>$null
Check 'the command is set up once' ($changes -eq 0)
Remove-Item $envKey
# With an accent and a space, which cmd and Git write in different ways
$odd = "$tmp\Jos$([char]0xE9) x"
New-Item -ItemType Directory "$odd\bin" | Out-Null
Copy-Item "$agent\bin\*" "$odd\bin"
Move-Item "$tmp\projects" "$odd\projects"
[IO.File]::WriteAllText("$odd\bin\agent.json", (@{ box = 'work'; projects = "$odd\projects"; llm = 'x'; shared = "$odd\in"; dataDays = 7; results = "$odd\results"; resultsDays = 90 } | ConvertTo-Json), $utf8)
function Open-In($folder) { Push-Location $folder; try { cmd /c "$odd\bin\opencode.cmd" 2>&1 | Out-String } finally { Pop-Location } }
git init -q "$tmp\elsewhere"
Check 'the agent stays out of other folders' ((Open-In "$tmp\elsewhere") -like '*only works on projects in*')
git -C "$odd\projects\etl" remote set-url origin 'https://me:secret@x/etl'
Check 'the agent explains that a folder is no clone' ((Open-In "$odd\bin") -like '*folder of a Git clone*')
New-Item -ItemType Directory "$odd\projects\tree" | Out-Null
[IO.File]::WriteAllText("$odd\projects\tree\.git", "gitdir: $odd\projects\etl\.git".Replace('\', '/'), $utf8)
Check 'the agent does not open a worktree' ((Open-In "$odd\projects\tree") -like '*worktree or submodule*')
Check 'the agent does not open a clone with a password' ((Open-In "$odd\projects\etl") -like '*contains a password or token*')

Remove-Item $tmp -Recurse -Force
if ($failed) { Write-Host "`n$failed tests failed." -ForegroundColor Red; exit 1 }
Write-Host "`nAll tests passed." -ForegroundColor Green
exit 0
