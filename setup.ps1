# Sets up or updates the local model and its sandbox. Safe to run again. README.md explains it.
# It first shows what it would change, and changes nothing until you agree.
param([switch]$LoadOnly)  # only load the functions, for tests\test.ps1
$ErrorActionPreference = 'Stop'
trap { Write-Host "`nStopped: $_" -ForegroundColor Red; exit 1 }
$kit = $PSScriptRoot
$envKey = 'HKCU:\Environment'
$utf8 = New-Object Text.UTF8Encoding $false
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }  # keeps accents in names

# ---- Helpers ----
function Step($title) { Write-Host "`n== $title" -ForegroundColor Cyan }

# Lists a change; carries it out only after the user has agreed.
function Change($what, [scriptblock]$action) {
  $script:changes++
  Write-Host "  - $what"
  if (!$script:dry) { & $action }
}

# Runs a program and stops if it fails.
function Run {
  $exe = $args[0]
  $rest = @($args | Select-Object -Skip 1)
  & $exe @rest
  if ($LASTEXITCODE) { throw "This failed: $args" -replace '://[^/@\s]+@', '://***@' }
}

# Runs a program and returns everything it prints. Check $LASTEXITCODE for failure.
function Ask-Program {
  $ErrorActionPreference = 'Continue'
  $exe = $args[0]
  $rest = @($args | Select-Object -Skip 1)
  try { (& $exe @rest 2>&1 | ForEach-Object { "$_" }) -join "`n" }
  catch { $global:LASTEXITCODE = 1; "$_" }
}

# Runs a program that prints JSON and returns the objects. Ignores warnings around it.
function Ask-Json {
  $ErrorActionPreference = 'Continue'
  $exe = $args[0]
  $rest = @($args | Select-Object -Skip 1)
  $text = try { (& $exe @rest 2>$null) -join "`n" } catch { $global:LASTEXITCODE = 1 }
  if (!$LASTEXITCODE -and $text) { $text | ConvertFrom-Json | ForEach-Object { $_ } }
}

function Has($program) { [bool](Get-Command $program -ErrorAction SilentlyContinue) }

# Reads NAME=value lines. Quotes and notes after the value are dropped.
function Read-Settings($file, [switch]$Known) {
  foreach ($line in [IO.File]::ReadAllLines($file)) {
    if ($line -match '^\s*(#|$)') { continue }
    if ($line -notmatch '^\s*(\w+)\s*=(.*)$') { throw "$(Split-Path $file -Leaf) has a line that is not NAME=value: $line" }
    $key = $matches[1]
    $value = ($matches[2] -replace '\s+#.*$', '').Trim().Trim('"', "'").Trim()
    if ($Known -and !$script:c.ContainsKey($key)) { throw "Unknown setting in $(Split-Path $file -Leaf): $key" }
    $script:c[$key] = $value
  }
}

function Test-Settings {
  foreach ($key in 'LLM_DIR', 'AGENT_DIR', 'PROJECTS') {
    if ($c[$key] -notmatch '^[A-Za-z]:\\[^\\/:*?"<>|''][^/:*?"<>|'']*$') { throw "$key in .env must be a folder such as C:\agent. Now: '$($c[$key])'" }
  }
  if ("$env:USERPROFILE\" -like "$($c.PROJECTS.TrimEnd('\'))\*") { throw 'PROJECTS may not be your user folder or a folder above it. The agent could then read your personal files and keys.' }
  if ("$($c.AGENT_DIR.TrimEnd('\'))\" -like "$($c.PROJECTS.TrimEnd('\'))\*") { throw 'AGENT_DIR may not be inside PROJECTS. The agent could then read your data folder while it has internet.' }
  foreach ($key in 'CONTEXT', 'CPU_MOE', 'UBATCH', 'OUTPUT', 'CACHE_RAM', 'LLAMA_BUILD', 'CPUS', 'DATA_DAYS', 'RESULTS_DAYS') {
    if ($c[$key] -notmatch '^\d+$') { throw "$key must be a whole number. Now: '$($c[$key])'" }
  }
  foreach ($name in -split $c.DATA_PACKAGES | Where-Object { $_ }) {
    if ($name -notmatch '^[A-Za-z0-9][\w.-]*(\[[\w,.-]+\])?(==[\w.]+)?$') { throw "DATA_PACKAGES must be names of Python packages with spaces between them, such as: scikit-learn statsmodels==0.14.5. Now: '$($c.DATA_PACKAGES)'" }
  }
  if ([int]$c.OUTPUT -ge [int]$c.CONTEXT) { throw 'OUTPUT must be smaller than CONTEXT.' }
  if ($c.MEMORY -notmatch '^\d+g$') { throw "MEMORY must look like 6g. Now: '$($c.MEMORY)'" }
  if ($c.SANDBOX -notmatch '^[a-z0-9][a-z0-9-]*[a-z0-9]$') { throw "SANDBOX may only have small letters, digits and dashes. Now: '$($c.SANDBOX)'" }
  if ($c.NOTIFICATIONS -cnotin 'true', 'false') { throw "NOTIFICATIONS must be true or false, in small letters. Now: '$($c.NOTIFICATIONS)'" }
  if ($c.AZURE_LINUX -cnotin 'true', 'false') { throw "AZURE_LINUX must be true or false, in small letters. Now: '$($c.AZURE_LINUX)'" }
  if ($c.SPEC_TYPE -cnotin 'none', 'draft-mtp') { throw "SPEC_TYPE must be none or draft-mtp. Now: '$($c.SPEC_TYPE)'" }
  if ($c.BASE_IMAGE -and $c.BASE_IMAGE -notmatch '^[\w.-]+\.[a-z]+/[\w./-]+@sha256:[0-9a-f]{64}$') { throw "BASE_IMAGE must be an address with a checksum, such as public.ecr.aws/docker/library/debian@sha256:... Now: '$($c.BASE_IMAGE)'" }
  if ($c.LLM_SOURCE -and !(Test-Path $c.LLM_SOURCE)) { throw "LLM_SOURCE does not exist: $($c.LLM_SOURCE)" }
}

# Reads a kit file and fills in the {{SETTING}} places.
function Read-Template($file) {
  $text = [IO.File]::ReadAllText($file) -replace '\r', ''
  foreach ($key in [regex]::Matches($text, '{{(\w+)}}') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique) {
    if (!$c.ContainsKey($key)) { throw "$file uses {{$key}}, which is not in team.env." }
    $text = $text.Replace("{{$key}}", $c[$key])
  }
  $text
}

function Read-Text($file) {
  if (Test-Path $file) { [IO.File]::ReadAllText($file) -replace '\r', '' } else { '' }
}

# Replaces a file on this laptop if the content differs. Keeps a backup and shows the difference.
function Update-File($file, $new) {
  $old = Read-Text $file
  if ($old.Trim() -ceq $new.Trim()) { return }
  $what = if ($old) { "Update $file (backup: $(Split-Path $file -Leaf).bak-$stamp)" } else { "Create $file" }
  Change $what {
    New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null
    if ($old) { Copy-Item $file "$file.bak-$stamp" }
    [IO.File]::WriteAllText($file, ($new.Trim() + "`n").Replace("`n", "`r`n"), $utf8)
  }
  if ($old -and $script:dry) {
    Compare-Object -CaseSensitive ($old.Trim() -split "`n") ($new.Trim() -split "`n") | ForEach-Object {
      $sign = if ($_.SideIndicator -eq '=>') { '+' } else { '-' }
      if ($_.InputObject.Trim()) { Write-Host "      $sign $($_.InputObject)" -ForegroundColor DarkGray }
    }
  }
}

# The kit replaces the presets.ini sections it defines and keeps all others.
function Merge-Presets($old, $new) {
  $sections = [ordered]@{}
  foreach ($text in $new, $old) {
    foreach ($part in [regex]::Split($text, '(?m)^(?=\[)')) {
      if ($part -match '^\[([^\]]+)\]' -and !$sections.Contains($matches[1])) { $sections[$matches[1]] = $part.Trim() }
    }
  }
  foreach ($name in -split $c.REMOVE_PRESETS) { $sections.Remove($name) }
  "version = 1`n`n" + ($sections.Values -join "`n`n")
}

function Mark-Path($item) { "$llm\.setup\$(Split-Path $item.path -Leaf).ok" }
function Mark-Text($item, $file) { "$($item.sha256) $((Get-Item $file).LastWriteTimeUtc.Ticks)" }

function Get-Size($bytes) { if ($bytes -ge 1e8) { '{0:n1} GB' -f ($bytes / 1e9) } else { '{0:n0} MB' -f ($bytes / 1e6) } }

function Test-Hash($item, $file) { (Get-FileHash $file -Algorithm SHA256).Hash -eq $item.sha256 }

# True if the file is present and was checked before.
function Test-Ready($item, $file) {
  (Test-Path $file) -and (Read-Text (Mark-Path $item)).Trim() -eq (Mark-Text $item $file)
}

function Save-Mark($item, $file) {
  New-Item -ItemType Directory -Force "$llm\.setup" | Out-Null
  Set-Content (Mark-Path $item) (Mark-Text $item $file)
}

# Copies or downloads a file, continuing an interrupted download, and checks it.
function Get-Item-Checked($item, $file) {
  $part = "$file.part"
  $name = Split-Path $file -Leaf
  New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null
  $local = if ($c.LLM_SOURCE) { Get-ChildItem $c.LLM_SOURCE -Recurse -File -Filter $name | Where-Object Length -eq $item.size | Select-Object -First 1 }
  if ($local) { Copy-Item $local.FullName $part -Force }
  else {
    if ((Test-Path $part) -and (Get-Item $part).Length -gt $item.size) { Remove-Item $part }
    if (!(Test-Path $part) -or (Get-Item $part).Length -lt $item.size) {
      $options = @(-split $c.CURL_OPTIONS)
      curl.exe -fL --retry 5 -C - @options -o $part $item.url
      if ($LASTEXITCODE) { throw "Could not download $name (curl error $LASTEXITCODE). Run setup again to continue the download. Behind the company proxy, fill in CURL_OPTIONS in .env. Or download it in your browser and put its folder in LLM_SOURCE. Address: $($item.url)" }
    }
    if ((Get-Item $part).Length -ne $item.size) {
      Remove-Item $part
      throw "$name has the wrong size. A proxy may have sent a login page instead. Check CURL_OPTIONS in .env."
    }
  }
  if (!(Test-Hash $item $part)) {
    Remove-Item $part
    throw "$name does not match its checksum, so it was not used. Run setup again. If it happens twice, do not use the file."
  }
  Move-Item $part $file -Force
  Save-Mark $item $file
}

# Stops if the disk is too full. A partly downloaded file counts as space already used.
function Assert-Space($items, $folder) {
  $need = 5GB
  foreach ($item in $items) {
    $part = "$folder\$($item.path.Replace('/', '\')).part"
    $need += [long]$item.size - $(if (Test-Path $part) { (Get-Item $part).Length } else { 0 })
  }
  $free = ([IO.DriveInfo]$folder.Substring(0, 2)).AvailableFreeSpace
  if ($free -lt $need) { throw ('Not enough disk space on {0} {1:n0} GB needed, {2:n0} GB free.' -f $folder.Substring(0, 2), ($need / 1GB), ($free / 1GB)) }
}

function Get-Server { Get-Process llama-server -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$llm\llama.cpp\*" } }

function Get-Box {
  if (!(Has sbx)) { return }
  Ask-Json sbx --no-input ls --json | Where-Object name -eq $box
}

# -n: without it, ssh can take over the keyboard input and wait forever.
function In-Box($command) { Run ssh -n "$box.sbx" $command }

function Update-Path {
  $env:Path += ';' + [Environment]::GetEnvironmentVariable('Path', 'User') + ';' + [Environment]::GetEnvironmentVariable('Path', 'Machine')
}

# ---- Steps ----
function Set-Windows {
  Step 'Windows and programs'
  $feature = Get-CimInstance Win32_OptionalFeature -Filter "Name='HypervisorPlatform'"
  if ($feature.InstallState -ne 1) {
    Change 'Turn on the Windows feature HypervisorPlatform (needs an admin, then a restart)' {
      $code = 'try { Enable-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform -All -NoRestart -ErrorAction Stop } catch { exit 1 }'
      $admin = try { Start-Process powershell -Verb RunAs -Wait -PassThru "-NoProfile -Command $code" } catch { }
      if (!$admin -or $admin.ExitCode) { throw 'The Windows feature HypervisorPlatform was not turned on. Ask IT to turn it on, then run setup again.' }
      Write-Host "`nNext step: restart Windows, then run setup again. It continues where it stopped." -ForegroundColor Yellow
      exit
    }
  }
  $old = (Has sbx) -and (Ask-Program sbx version) -match 'v(\d+\.\d+\.\d+)' -and [version]$matches[1] -lt [version]$c.SBX_VERSION
  if (($old -or !(Has sbx)) -and !(Has winget)) { throw "Windows has no winget here, so setup cannot install Docker Sandboxes. Install version $($c.SBX_VERSION) yourself or ask IT, then run setup again. See README.md." }
  if (!(Has sbx)) {
    Change "Install Docker Sandboxes $($c.SBX_VERSION)" { Run winget install -h -e --id Docker.sbx --version $c.SBX_VERSION; Update-Path }
  } elseif ($old) {
    Change "Update Docker Sandboxes to $($c.SBX_VERSION)" { Run winget upgrade -h -e --id Docker.sbx --version $c.SBX_VERSION }
  }
}

function Set-Model {
  Step 'Model server'
  $wanted = @(Import-Csv "$kit\downloads.csv" | Where-Object kind -eq 'model')
  if ($wanted.path -notcontains $c.MODEL) { throw "MODEL in team.env is not in downloads.csv: $($c.MODEL)" }
  $missing = @()
  foreach ($item in $wanted) {
    $file = "$llm\models\$($item.path.Replace('/', '\'))"
    if (Test-Ready $item $file) { continue }
    $name = Split-Path $file -Leaf
    # A file that was checked before, against another checksum, is an older team version.
    $known = (Test-Path $file) -and (Read-Text (Mark-Path $item)).Trim().EndsWith(" $((Get-Item $file).LastWriteTimeUtc.Ticks)")
    if ((Test-Path $file) -and !$known) {
      Change ('Check the existing file {0}. If it is not the team''s version, that one is downloaded ({1}) and the old one is kept' -f $name, (Get-Size $item.size)) {
        if (Test-Hash $item $file) { Save-Mark $item $file }
        else {
          Write-Host "    It differs from the team's version. It is kept as $name.old-$stamp"
          Assert-Space $item "$llm\models"
          Rename-Item $file "$name.old-$stamp"
          Get-Item-Checked $item $file
        }
      }
    } else { $missing += $item }
  }

  $exe = "$llm\llama.cpp\llama-server.exe"
  $build = if ((Test-Path $exe) -and (Ask-Program $exe --version) -match 'build (\d+)|version: (\d+) \(') { "$($matches[1])$($matches[2])" } else { 'none' }
  $zips = @()
  if ($build -ne $c.LLAMA_BUILD) {
    if ((Ask-Program nvidia-smi) -notmatch 'CUDA[^:|]*Version: (\d+)') { throw 'nvidia-smi does not work. Install the NVIDIA driver first.' }
    $kind = if ([int]$matches[1] -ge 13) { 'cuda-13.5' } else { 'cuda-12.4' }
    $zips = @(Import-Csv "$kit\downloads.csv" | Where-Object kind -eq $kind)
    if (!($zips.path -match "-b$($c.LLAMA_BUILD)-")) { throw "downloads.csv has no $kind files for llama.cpp build $($c.LLAMA_BUILD)." }
  }

  if ($missing) { Assert-Space $missing "$llm\models" }
  if ($zips) { Assert-Space $zips "$llm\.setup" }

  foreach ($item in $missing) {
    Change ('Get {0} ({1})' -f (Split-Path $item.path -Leaf), (Get-Size $item.size)) { Get-Item-Checked $item "$llm\models\$($item.path.Replace('/', '\'))" }
  }
  if ($zips) {
    $old = if (Test-Path "$llm\llama.cpp") { ". The old one ($build) is kept in llama.cpp.old" }
    Change "Install llama.cpp build $($c.LLAMA_BUILD) for $kind ($(Get-Size ($zips | Measure-Object size -Sum).Sum))$old" {
      $new = "$llm\llama.cpp.new"
      if (Test-Path $new) { Remove-Item $new -Recurse -Force }
      New-Item -ItemType Directory -Force $new, "$llm\.setup" | Out-Null
      foreach ($item in $zips) {
        $zip = "$llm\.setup\$($item.path)"
        if (!(Test-Ready $item $zip)) { Get-Item-Checked $item $zip }
        Run "$env:SystemRoot\System32\tar.exe" -xf $zip -C $new
      }
      if ((Ask-Program "$new\llama-server.exe" --version) -notmatch $c.LLAMA_BUILD) { throw "The new llama.cpp does not start. If Windows blocked it, ask IT to allow $llm\llama.cpp\llama-server.exe." }
      while (Get-Server) { Read-Host '    The model server is running. Close its window, then press Enter' | Out-Null; Start-Sleep 1 }
      if (Test-Path "$llm\llama.cpp") {
        if (Test-Path "$llm\llama.cpp.old") { Remove-Item "$llm\llama.cpp.old" -Recurse -Force }
        Rename-Item "$llm\llama.cpp" llama.cpp.old
      }
      Rename-Item $new llama.cpp
      foreach ($item in $zips) { Remove-Item "$llm\.setup\$($item.path)*" }
    }
  }

  $before = $script:changes
  Update-File "$llm\presets.ini" (Merge-Presets (Read-Text "$llm\presets.ini") (Read-Template "$kit\llm\presets.ini"))
  Update-File "$llm\start-llm.cmd" (Read-Template "$kit\llm\start-llm.cmd")
  if ($script:changes -gt $before -and (Get-Server)) { $script:notes += 'Restart the model server to use its new settings.' }
}

# "corp.example.com" and "**.corp.example.com" both mean the domain and everything under it.
function Get-Domains {
  $c.DENY_DOMAINS -split ',' | ForEach-Object { $_.Trim() -replace '^\*+\.', '' } | Where-Object { $_ } | Select-Object -Unique
}

function Get-Rules {
  $rules = @()
  foreach ($name in 'rules.txt', 'rules.local.txt') {
    if (!(Test-Path "$kit\$name")) { continue }
    foreach ($line in [IO.File]::ReadAllLines("$kit\$name")) {
      $line = $line.Trim() -replace '\s+', ' '
      if (!$line -or $line.StartsWith('#')) { continue }
      if ($line -cnotmatch '^(allow \S+ [A-Z,]+ /\S*|deny \S+)$') { throw "$name has a line that is not a rule: $line" }
      $rules += $line
    }
  }
  foreach ($d in Get-Domains) {
    if ($d -notmatch '^[\w-]+(\.[\w-]+)+$') { throw "This is not a domain name: $d" }
    $rules += "deny $d", "deny **.$d"
  }
  $rules | Select-Object -Unique
}

function Get-RuleKey($r) {
  $where = $r.resources -join ','
  if ($r.methods) { "$($r.decision) $where $($r.methods -join ',') $($r.http_targets.path -join ',')" } else { "$($r.decision) $where" }
}

function Set-Sbx {
  Step 'Sandbox settings and rules'
  $wanted = Get-Rules
  $mine = "$agent\.setup\rules.txt"
  if (!(Get-Domains)) { $script:notes += 'DENY_DOMAINS is empty. If your company proxy looks up names itself, the agent may be able to read internal websites. Add your internal domains when you know them.' }
  $ready = Has sbx
  if ($ready) { Ask-Program sbx --no-input ls | Out-Null; $ready = !$LASTEXITCODE }
  if (!$ready) {
    # sbx refuses some other settings until this one is active, so it restarts twice.
    Change 'Allow sbx to work without a Docker account' {
      Run sbx settings set feature.optional-login true
      Run sbx daemon restart
    }
  }
  # Docker normally turns this on over the internet. Where Docker Hub is blocked, it stays off.
  if ((Has sbx) -and (Ask-Program sbx --no-input settings get feature.ssh) -notmatch '"enabled":\s*true') {
    Change 'Turn on ssh in sbx and restart it' {
      Run sbx settings set feature.ssh true
      Run sbx daemon restart
    }
  }
  $settings = @{}
  if (Has sbx) {
    foreach ($s in (Ask-Json sbx settings ls --json)) { $settings[$s.key] = "$($s.value)".ToLower() }
  }
  $goal = [ordered]@{ 'telemetry.disabled' = 'true'; 'model.server.enabled' = 'false'; 'ssh.agentForwardingEnabled' = 'false' }
  $wrong = @($goal.Keys | Where-Object { $settings[$_] -ne $goal[$_] })
  if ($wrong) {
    Change "Change sbx settings and restart sbx: $($wrong -join ', ')" {
      foreach ($s in $wrong) { Run sbx settings set $s $goal[$s] }
      Run sbx settings set feature.ssh true  # or ssh can stay off after a restart, until sbx has asked Docker
      Run sbx daemon restart
    }
  }
  if ((Read-Text "$env:USERPROFILE\.ssh\config") -notmatch 'Docker Sandboxes') { Change 'Let ssh and Git find the sandbox' { Run sbx setup ssh } }

  $policy = if (Has sbx) { Ask-Json sbx --no-input policy ls --json }
  $have = @{}
  if ($policy) {
    $all = @($policy.rules)
    if ($all.id -notcontains 'default-deny-all') { throw 'sbx does not block by default on this laptop. Look at "sbx policy ls". "sbx policy reset" deletes all rules, after which setup can start clean.' }
    foreach ($r in $all | Where-Object { $_.editable -and $_.scope -eq 'global' }) { $have[(Get-RuleKey $r)] = $r.id }
  } else { Change 'Block all network traffic by default' { Run sbx policy init deny-all } }

  $applied = @((Read-Text $mine) -split "`n" | Where-Object { $_ })
  # Deny rules first, so that nothing is open for a moment without them.
  foreach ($rule in @($wanted -like 'deny*') + @($wanted -like 'allow*')) {
    if ($have.ContainsKey($rule)) { continue }
    Change "Add rule: $rule" {
      $kind, $where, $methods, $path = $rule -split ' '
      if ($kind -eq 'deny') { Run sbx policy deny network $where }
      else { Run sbx policy allow network $where --method $methods --path $path }
    }
  }
  # Anything opened outside the kit is closed again. Extra deny rules are left alone.
  foreach ($r in $all | Where-Object { $_.editable -and $_.scope -in 'global', "sandbox:$box" }) {
    $key = Get-RuleKey $r
    $scope = if ($r.scope -ne 'global') { @('--sandbox', $box) } else { @() }
    if (!$scope -and $wanted -contains $key) { continue }
    if ($r.decision -eq 'allow' -and $r.resource_type -notlike 'filesystem*') {
      if ($scope -and $wanted -contains $key) { continue }
      Change "Remove rule that is not in the kit: $key$(if ($scope) { " (only for $box)" }). To keep it, answer n and add it to rules.local.txt" { Run sbx policy rm network --id $r.id --force @scope }
    } elseif (!$scope -and $applied -contains $key) {
      Change "Remove rule: $key" { Run sbx policy rm network --id $r.id --force }
    }
  }
  if (!$script:dry) {
    New-Item -ItemType Directory -Force "$agent\.setup" | Out-Null
    [IO.File]::WriteAllText($mine, ($wanted -join "`n"), $utf8)
  }
}

# Git may not know the company's proxy or certificate. The second try uses the certificates of Windows.
# The agent also works without the skills, so a failure does not stop setup.
function Get-Skills {
  foreach ($backend in @(), @('-c', 'http.sslBackend=schannel')) {
    $text = Ask-Program git -c advice.detachedHead=false @backend @args
    if (!$LASTEXITCODE) { return $true }
  }
  $script:notes += "The skills could not be downloaded, so the agent works without them. If Git needs the company proxy: git config --global http.proxy http://host:port. Then run setup again. Git said: $text"
  $false
}

function Set-Files {
  Step 'Shared folder'
  $new = @{}
  foreach ($f in Get-ChildItem "$kit\sandbox" -File) { $new[$f.Name] = Read-Template $f.FullName }
  $who = foreach ($key in 'name', 'email') {
    $value = "$(git config --global "user.$key")"
    if (!$value) { throw "Set your Git $key first: git config --global user.$key ""...""" }
    "`t$key = ""$value"""
  }
  $new['gitconfig'] = "[user]`n$($who -join "`n")`n[safe]`n`tdirectory = *`n[core]`n`tautocrlf = $(if ("$(git config --global core.autocrlf)$(git config --system core.autocrlf)" -like 'true*') { 'true' } else { 'input' })`n"
  $changed = @($new.Keys | Sort-Object | Where-Object { (Read-Text "$in\setup\$_") -cne $new[$_] })
  if ($changed) {
    Change "Update the sandbox settings in $in\setup: $($changed -join ', ')" {
      New-Item -ItemType Directory -Force "$in\setup" | Out-Null
      foreach ($name in $changed) { [IO.File]::WriteAllText("$in\setup\$name", $new[$name], $utf8) }
    }
  }
  $script:files = ($new.Keys | Sort-Object | ForEach-Object { $new[$_] }) -join "`n"

  Update-File "$in\files\data\README.txt" "Put query results here. The agent opens them with open-data, and has no internet after that. Delete them when you are done.`n"

  # Outside the folder in, because the agent can always read that one
  Update-File "$agent\results\README.txt" "The agent saves files for you here, in a folder per project. They can hold customer data. The agent sees them only after open-data, without internet. Opening them on Windows is up to you: read the warnings that you get when you close the agent. Older versions are in _old. Delete what you no longer need.`n"

  # The team folder mirrors the kit, so files removed from the kit disappear here too.
  # Tabular Editor CLI is optional: its folder counts only once someone has added the download.
  $list = { param($root) if (Test-Path $root) { Get-ChildItem $root -Recurse -File | ForEach-Object { $_.FullName.Substring($root.Length) + (Get-FileHash $_.FullName).Hash } } }
  $te = "$kit\tabular-editor\te-linux-x64.tar.gz"
  $folders = @(, @('agent', 'team', "the team's rules and skills"))
  if (Test-Path $te) {
    $folders += , @('tabular-editor', 'tabular-editor', 'Tabular Editor CLI')
    $script:files += (Get-FileHash $te).Hash  # a new version must be installed in the sandbox
  } else {
    $script:notes += "Tabular Editor CLI is not installed, so the agent cannot check Power BI models. It is optional: put te-linux-x64.tar.gz in $kit\tabular-editor and run setup again."
    if (Test-Path "$in\files\tabular-editor") { Change 'Remove Tabular Editor CLI' { Remove-Item "$in\files\tabular-editor" -Recurse -Force } }
  }
  foreach ($folder in $folders) {
    $from = "$kit\$($folder[0])"; $to = "$in\files\$($folder[1])"
    if ("$(& $list $from)" -eq "$(& $list $to)") { continue }
    Change "Update $($folder[2]) in $to" {
      robocopy $from $to /MIR /NJH /NJS /NFL /NDL | Out-Null
      if ($LASTEXITCODE -ge 8) { throw "Could not copy the folder $from." }
    }
  }
  $skills = "$in\files\mattpocock-skills"
  # A tag can be moved, so the commit is what counts.
  $check = {
    if ((Ask-Program git -C $skills rev-parse HEAD).Trim() -ne $c.SKILLS_COMMIT) { throw "The skills $($c.SKILLS_VERSION) are not commit $($c.SKILLS_COMMIT). Check SKILLS_COMMIT in team.env, and do not use the skills until it is clear why. They are in $skills" }
  }
  if (!(Test-Path $skills)) {
    Change "Download Matt Pocock's skills $($c.SKILLS_VERSION)" {
      if (Get-Skills clone -q --depth 1 --branch $c.SKILLS_VERSION https://github.com/mattpocock/skills $skills) { & $check }
    }
  } elseif ((Ask-Program git -C $skills rev-parse HEAD).Trim() -ne $c.SKILLS_COMMIT) {
    Change "Update Matt Pocock's skills to $($c.SKILLS_VERSION)" {
      if (Get-Skills -C $skills fetch -q --depth 1 origin tag $c.SKILLS_VERSION) {
        Run git -C $skills -c advice.detachedHead=false checkout -q --force $c.SKILLS_VERSION
        & $check
      }
    }
  }
}

# The agent can read everything in the PROJECTS folder, so none may hold a password.
function Test-Clones {
  # Clones can be in subfolders, such as one per client.
  $folders = @(Get-ChildItem $projects -Directory -Recurse -Depth 2 -ErrorAction SilentlyContinue | Where-Object { Test-Path "$($_.FullName)\.git\config" })
  foreach ($folder in $folders) {
    if ((Read-Text "$($folder.FullName)\.git\config") -match '://[^/@\s]*:[^/@\s]*@|://[^/@\s]{40,}@|extraheader') {
      throw "$($folder.FullName)\.git\config contains a password or token, which the agent could read. Remove it from the address with 'git remote set-url', and let Git ask for your login."
    }
  }
}

# With AZURE_LINUX, setup builds the image from the newest Azure Linux 3.0. Looks up its checksum, so that all steps use the same one.
function Set-AzureLinux {
  if ($c.AZURE_LINUX -ne 'true') { return }
  $name = 'azurelinux/base/core'
  $options = @(-split $c.CURL_OPTIONS)
  $answer = Ask-Program curl.exe -sSfI -m 30 @options -H 'Accept: application/vnd.docker.distribution.manifest.list.v2+json' "https://mcr.microsoft.com/v2/$name/manifests/3.0"
  if ($answer -match '(?im)^docker-content-digest:\s*(sha256:[0-9a-f]{64})\s*$') { $c.BASE_IMAGE = "mcr.microsoft.com/$name@$($matches[1])"; return }
  $before = (Read-Text "$agent\.setup\base.txt").Trim()
  if ($before -notlike "mcr.microsoft.com/$name@*") { throw "Could not look up the newest Azure Linux image. This laptop must be able to reach mcr.microsoft.com. Behind the company proxy, fill in CURL_OPTIONS in .env. The answer was: $answer" }
  $c.BASE_IMAGE = $before
  Write-Host 'Could not check for a newer Azure Linux image, so setup goes on with the one from last time.' -ForegroundColor Yellow
}

# The name of the image. It changes when the base or the tools in it change, so that setup offers to rebuild.
function Get-ImageName {
  if (!$c.BASE_IMAGE) { return $c.SBX_IMAGE }
  $sha = [Security.Cryptography.SHA256]::Create()
  $hash = [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($c.BASE_IMAGE + (Read-Text "$kit\image\install.sh"))))
  "agent-base:$($hash.Replace('-', '').Substring(0, 12).ToLower())"
}

function Save-Spec($folder, $image) {
  New-Item -ItemType Directory -Force $folder | Out-Null
  [IO.File]::WriteAllText("$folder\spec.yaml", (Read-Text "$kit\image\spec.yaml").Replace('image: IMAGE', "image: $image"), $utf8)
}

# Builds the image without Docker Hub or Docker Desktop: installs the tools in a temporary sandbox, and saves that.
function New-Image($name) {
  $work = "$agent\.setup\build"; $temp = 'agent-kit-build'
  $tar = "$env:SystemRoot\System32\tar.exe"
  if (Test-Path $work) { Remove-Item $work -Recurse -Force }
  Ask-Program sbx rm $temp --force | Out-Null  # left behind if setup was stopped
  Save-Spec "$work\spec" $c.BASE_IMAGE
  New-Item -ItemType Directory "$work\files", "$work\saved", "$work\image" | Out-Null
  [IO.File]::WriteAllText("$work\files\install.sh", (Read-Text "$kit\image\install.sh"), $utf8)
  try {
    Run sbx create --name $temp --cpus $c.CPUS --memory $c.MEMORY "$work\spec" "$work\files"
    Run sbx exec $temp sh install.sh
    Run sbx stop $temp
    Run sbx template save $temp "$name-build" --output "$work\saved.tar"
  } catch { throw "The sandbox image could not be built. This laptop must be able to reach $(($c.BASE_IMAGE -split '/')[0]), pypi.org, and deb.debian.org (for Debian) or packages.microsoft.com (for Azure Linux). The lines above say what went wrong. $_" }
  finally { Ask-Program sbx rm $temp --force | Out-Null }
  Ask-Program sbx template rm "$name-build" --force | Out-Null

  # A saved sandbox starts as root and stops at once. So write the settings of the image again.
  Run $tar -xf "$work\saved.tar" -C "$work\saved"
  $list = Read-Text "$work\saved\manifest.json" | ConvertFrom-Json | ForEach-Object { $_ }
  $config = Read-Text "$work\saved\$($list.Config)" | ConvertFrom-Json
  $config.config = [ordered]@{
    User = 'agent'; WorkingDir = '/home/agent/workspace'; Cmd = @('sleep', 'infinity')
    Env = @('BASH_ENV=/etc/sandbox-persistent.sh', 'LANG=C.UTF-8', 'PATH=/home/agent/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin')
  }
  $layers = @(foreach ($layer in $list.Layers) { Split-Path $layer -Leaf; Move-Item "$work\saved\$layer" "$work\image" })
  [IO.File]::WriteAllText("$work\image\config.json", ($config | ConvertTo-Json -Depth 20 -Compress), $utf8)
  [IO.File]::WriteAllText("$work\image\manifest.json", (ConvertTo-Json -Depth 5 -Compress @(@{ Config = 'config.json'; RepoTags = @($name); Layers = $layers })), $utf8)
  Run $tar -cf "$work\image.tar" -C "$work\image" manifest.json config.json @layers
  Run sbx template load "$work\image.tar"
  Remove-Item $work -Recurse -Force
}

# Returns what sbx create needs to use the image.
function Get-Image {
  if (!$c.BASE_IMAGE) { return $c.SBX_IMAGE }
  $name = Get-ImageName
  New-Image $name | Out-Host
  Save-Spec "$agent\.setup\image" $name
  '--pull', 'never', "$agent\.setup\image"
}

function New-Box($image) {
  New-Item -ItemType Directory -Force $projects, "$in\files", "$agent\results", "$agent\start" | Out-Null
  Ask-Program git -C "$agent\start" rev-parse --verify HEAD | Out-Null
  if ($LASTEXITCODE -or !(Test-Path "$agent\start\.git")) {
    Run git init -q "$agent\start"
    Run git -C "$agent\start" -c commit.gpgsign=false commit -q --allow-empty -m start
  }
  $script:created = $true
  Run sbx create --clone --name $box --cpus $c.CPUS --memory $c.MEMORY @image "$agent\start" "${in}:/in:ro"
  Run sbx mount $box "${projects}:/projects"  # not in the line above: only a later mount can be changed
  Run sbx mount $box "$agent\results:/results"
  New-Item -ItemType Directory -Force "$agent\.setup" | Out-Null
  [IO.File]::WriteAllText("$agent\.setup\projects.txt", $projects, $utf8)
  [IO.File]::WriteAllText("$agent\.setup\image.txt", (Get-ImageName), $utf8)
  [IO.File]::WriteAllText("$agent\.setup\base.txt", $c.BASE_IMAGE, $utf8)
}

# Tools and checks cannot be changed or run while the agent works.
function Wait-Sessions {
  while ($true) {
    ssh -n "$box.sbx" 'mkdir -p ~/gate && flock ~/gate/door flock -n -E 9 ~/gate/lock true'
    if ($LASTEXITCODE -ne 9) { return }
    Read-Host '    OpenCode is open. Close it with /exit, also in other windows, then press Enter' | Out-Null
  }
}

function Set-Box {
  Step 'Sandbox'
  $now = Get-Box
  if (!$now) {
    Change "Create the sandbox $box ($($c.CPUS) CPUs, $($c.MEMORY) memory)$(if ($c.BASE_IMAGE) { '. First build its image' })" { New-Box @(Get-Image) }
  }
  $image = (Read-Text "$agent\.setup\image.txt").Trim()
  $why = @()
  if ($now -and ("$($now.cpus)" -ne $c.CPUS -or $now.memory -ne $c.MEMORY)) { $why += "$($now.cpus) CPUs and $($now.memory) become $($c.CPUS) and $($c.MEMORY)" }
  if ($now -and $image -and $image -ne (Get-ImageName)) { $why += 'there is a new sandbox image' }
  if ($why) {
    Change "Rebuild the sandbox: $($why -join ', and '). You are asked again first" {
      Write-Host '    Rebuilding deletes all chats with the agent. Your projects stay as they are.' -ForegroundColor Yellow
      if ((Read-Host '    Type yes to delete and rebuild, or press Enter to keep the sandbox') -eq 'yes') {
        $new = @(Get-Image)  # first, so that the old sandbox stays when this fails
        Run sbx stop $box
        Run sbx rm $box --force
        New-Box $new
        if ($image -like 'agent-base:*' -and $image -ne (Get-ImageName)) { Ask-Program sbx template rm $image --force | Out-Null }
      } else { $script:notes += 'The sandbox was kept as it was.' }
    }
  }

  # Connect the results folder. Set-Files comes before this: open.sh of an older version would show it to sessions with internet.
  # The next step comes after it, because that starts the lock.
  $current = Get-Box
  $mounted = @($current.mounts) -match ':/results(:rw)?$' -replace ':/results(:rw)?$', ''
  if ($current -and "$mounted" -ne "$agent\results") {
    Change "Let the agent save files for you in $agent\results" {
      Wait-Sessions
      if ($mounted) { Run sbx umount $box "${mounted}:/results" }
      Run sbx mount $box "$agent\results:/results"
    }
  }

  # Remember which sandbox got which files and projects.
  $state = "$agent\.setup\built.txt"
  $id = "$((Get-Box).id)"
  $sha = [Security.Cryptography.SHA256]::Create()
  $key = "$id " + [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($script:files)))
  if (!$id -or (Read-Text $state).Trim() -ne $key) {
    Change "Install or update the tools and settings in the sandbox (OpenCode $($c.OPENCODE_VERSION))" {
      Wait-Sessions
      In-Box 'bash /in/setup/build.sh'
      [IO.File]::WriteAllText($state, $key, $utf8)
    }
  }

  # Give the agent the right folder, also after PROJECTS was changed.
  $state = "$agent\.setup\projects.txt"
  $before = (Read-Text $state).Trim()
  if ($script:created) { $before = $projects }
  if ($now -and $before -ne $projects) {
    Change "Let the agent work in $projects$(if ($before) { " instead of $before" })" {
      New-Item -ItemType Directory -Force $projects | Out-Null
      if ($before) { Run sbx umount $box "${before}:/projects" }
      Run sbx mount $box "${projects}:/projects"
    }
  }
  if (!$script:dry) { [IO.File]::WriteAllText($state, $projects, $utf8) }

  Test-Clones
}

# Makes "opencode" on Windows open the agent in the sandbox. The VS Code extension runs that command.
function Set-Command {
  Step 'VS Code'
  # A .cmd file cannot hold accents reliably, so the folders are in a file of their own.
  $settings = [ordered]@{ box = $box; projects = $projects; llm = $llm; shared = $in; dataDays = [int]$c.DATA_DAYS; results = "$agent\results"; resultsDays = [int]$c.RESULTS_DAYS }
  $new = [ordered]@{
    'agent.ps1' = Read-Text "$kit\agent.ps1"
    'agent.json' = $settings | ConvertTo-Json
    'opencode.cmd' = '@powershell -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0agent.ps1"'
    'data.cmd' = "@explorer ""%~dp0..\in\files\data""`n@exit /b 0"
    'results.cmd' = "@explorer ""%~dp0..\results""`n@exit /b 0"
  }
  $changed = @($new.Keys | Where-Object { (Read-Text "$agent\bin\$_").Trim() -cne ($new[$_] -replace '\r', '').Trim() })
  if ($changed) {
    Change "Make the commands opencode (starts the agent), data (opens your data folder) and results (opens the files the agent saved) in $agent\bin" {
      New-Item -ItemType Directory -Force "$agent\bin" | Out-Null
      foreach ($name in $changed) { [IO.File]::WriteAllText("$agent\bin\$name", (($new[$name] -replace '\r', '').Trim() + "`n").Replace("`n", "`r`n"), $utf8) }
    }
  }
  # Read without filling in names such as %USERPROFILE%, so that they stay as they are.
  $path = "$((Get-Item $envKey).GetValue('Path', '', 'DoNotExpandEnvironmentNames'))"
  if ($path.Split(';')[0] -ne "$agent\bin") {
    Change "Put $agent\bin first in your PATH" {
      $rest = $path.Split(';') | Where-Object { $_ -and $_ -ne "$agent\bin" }
      Set-ItemProperty $envKey Path (@("$agent\bin") + $rest -join ';') -Type ExpandString
      [Environment]::SetEnvironmentVariable('AGENT_KIT_REFRESH', $null, 'User')  # tells Windows that PATH changed
      $script:notes += 'Close all VS Code windows and open VS Code again, so that it finds the command opencode.'
    }
  }
  $other = "$([Environment]::GetEnvironmentVariable('Path', 'Machine'))".Split(';') | Where-Object { $_ -and (Get-ChildItem "$_\opencode.*" -ErrorAction SilentlyContinue) }
  if ($other) { $script:notes += "Another OpenCode in $other comes first and runs outside the sandbox. Uninstall it." }

  if (!(Has 'code')) { $script:notes += 'VS Code was not found. The agent also works from any terminal: opencode'; return }
  # Otherwise VS Code opens a Git repository that the agent made in a subfolder, and its settings can start programs.
  if ((Read-Text "$env:APPDATA\Code\User\settings.json") -notmatch '(?m)^[^/\r\n]*"git\.autoRepositoryDetection"\s*:\s*false') {
    $script:notes += 'Set "git.autoRepositoryDetection": false in your VS Code user settings. Otherwise VS Code opens Git repositories in subfolders by itself, also one that the agent made, and that can start programs on Windows.'
  }
  if ((Ask-Program code --list-extensions) -notmatch '(?m)^sst-dev\.opencode$') {
    Change 'Install the OpenCode extension in VS Code' {
      Ask-Program code --install-extension sst-dev.opencode | Out-Null
      if ($LASTEXITCODE) { $script:notes += 'The OpenCode extension could not be installed. Install it in VS Code, or type opencode in the terminal.' }
    }
  }
}

function Test-Limits {
  Step 'Check the limits'
  Wait-Sessions
  ssh -n "$box.sbx" 'bash /in/setup/limits.sh'
  if ($LASTEXITCODE) { throw 'A check above says FAIL. Do not use real data in the sandbox until it is solved.' }
}

function Show-Notes { foreach ($note in $script:notes) { Write-Host "Note: $note" -ForegroundColor Yellow } }

function Invoke-Setup {
  $script:changes = 0; $script:notes = @(); $script:created = $false
  Set-Windows
  Set-Model
  Set-Sbx
  Set-Files
  Set-Box
  Set-Command
}

# ---- Main ----
if ($LoadOnly) { return }
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') { throw 'PowerShell is restricted on this laptop (language mode), so setup cannot run. Ask IT to allow this script.' }
if (!(Test-Path "$kit\.env")) {
  Copy-Item "$kit\.env.example" "$kit\.env"
  Start-Process notepad "$kit\.env"
  Read-Host 'Check the settings in Notepad and save them. Then press Enter here' | Out-Null
}
$c = @{}
Read-Settings "$kit\.env.example"
Read-Settings "$kit\team.env"
$domains = $c.DENY_DOMAINS
Read-Settings "$kit\.env" -Known
$c.DENY_DOMAINS = "$domains,$($c.DENY_DOMAINS)"  # .env adds to the team's list, so nobody can drop it by accident
Test-Settings
$c.DENY_TESTS = (Get-Domains | ForEach-Object { "https://$_ https://setup-test.$_" }) -join ' '
$llm = $c.LLM_DIR.TrimEnd('\')
$agent = $c.AGENT_DIR.TrimEnd('\')
$in = "$agent\in"
$projects = $c.PROJECTS.TrimEnd('\')
$box = $c.SANDBOX
$c.LLM_PATH = $llm.Replace('\', '/')
foreach ($name in 'git', 'ssh') { if (!(Has $name)) { throw "Install $name first." } }
Update-Path

Write-Host 'Looking at this laptop. Nothing is changed yet.'
Set-AzureLinux
$dry = $true
Invoke-Setup
if (!$changes) {
  Test-Limits
  Show-Notes
  Write-Host "`nEverything is up to date." -ForegroundColor Green
  exit
}
if ((Read-Host "`nMake these $changes changes? Type y to continue") -ne 'y') { Write-Host 'Nothing was changed.'; exit }
$dry = $false
Invoke-Setup
Test-Limits
Show-Notes
Write-Host "`nDone. Open a project in VS Code and click the OpenCode button at the top right, or type opencode in its terminal." -ForegroundColor Green






