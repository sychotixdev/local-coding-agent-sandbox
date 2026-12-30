# VS Code runs this before every tool that the agent uses, inside the agent's sandbox. It refuses:
# - every tool, when the sandbox is off
# - tools that are not in tools.txt, because some work outside the sandbox or can read other chats
# - reading earlier chats, unless the data folder is open, because they can have customer data
# - every tool in a chat that has seen customer data, unless the data folder is open. Then INTERNET_WITH_DATA counts
# - files in the temporary folder of Windows. The agent has its own, which it may use without a question
# - every tool while the data folder closes, because temporary files can still have customer data
$ErrorActionPreference = 'Stop'
function Answer($answer) {
  $bytes = (New-Object Text.UTF8Encoding $false).GetBytes((ConvertTo-Json -Compress -Depth 20 $answer))  # keeps accents
  $out = [Console]::OpenStandardOutput(); $out.Write($bytes, 0, $bytes.Length); $out.Flush()
  exit
}
function Refuse($why) { Answer @{ permissionDecision = 'deny'; permissionDecisionReason = $why } }
try {
  $gate = $PSScriptRoot
  [Console]::InputEncoding = New-Object Text.UTF8Encoding $false
  $call = [Console]::In.ReadToEnd() | ConvertFrom-Json
  $arguments = if ($call.toolArgs -is [string]) { $call.toolArgs | ConvertFrom-Json } else { $call.toolArgs }

  # The agent has its own folder for temporary files, which is emptied when the data folder closes.
  # It sees this line in its earlier commands and copies it, so leave out copies.
  $line = "`$env:TEMP = `$env:TMP = '$(Join-Path (Split-Path $gate) 'temp')'`n"
  $command = "$($arguments.command)".Replace("`r", '').Replace($line, '')

  # Only "access denied" shows that the sandbox is on. With another error, such as a file in use, the tool is refused below.
  $sandbox = try { [IO.File]::Open("$gate\sandbox-test.txt", 'Open', 'Write', 'ReadWrite, Delete').Close(); $false } catch [UnauthorizedAccessException] { $true }
  if (!$sandbox) { Refuse 'The sandbox is off, so the agent may not use tools. Tell the user to turn on Sandbox in the permissions menu of this chat.' }

  # Some versions of VS Code read earlier chats with the tool sql and another database than its own
  $past = $call.toolName -ceq 'session_store_sql' -or ($call.toolName -ceq 'sql' -and "$($arguments.database)" -notin '', 'session')
  if (!$past -and [IO.File]::ReadAllLines("$gate\tools.txt") -cnotcontains $call.toolName) { Refuse "The tool $($call.toolName) is not allowed here, because it can work outside the sandbox or read other chats. Use the terminal or another tool." }

  # The data folder or another folder opens now. Wait for it, because VS Code stops what runs while the sandbox changes.
  for ($i = 0; $i -lt 50; $i++) {
    $state = [IO.File]::ReadAllText("$gate\state.txt").Trim()
    $recent = @("$gate\unlocking.txt", "$(Split-Path $gate)\ask\open" | Where-Object { ([DateTime]::UtcNow - [IO.File]::GetLastWriteTimeUtc($_)).TotalSeconds -lt 30 })
    if ($state -ne 'opening' -and !$recent) { break }
    Start-Sleep -Milliseconds 500
  }
  if ($state -in 'closing', 'deleting') { Refuse 'The data folder is closing. Try again in 10 seconds. If this stays, tell the user to look at the warning in VS Code: a program may still use a temporary file.' }
  $asks = $call.toolName -eq 'powershell' -and $command.Trim() -match '^open-data(\.cmd)?$'
  if ($state -ne 'open' -and !$asks -and [IO.File]::ReadAllLines("$gate\locked.txt") -contains $call.sessionId) {
    Refuse 'This chat has seen customer data, so it can only work while the data folder is open. Run open-data as a command on its own, and then go on. For work that needs the internet, ask the user to start a new chat.'
  }

  if ($past) {
    if ($state -ne 'open') { Refuse 'Earlier chats can have customer data, so you can only read them while the data folder is open. If the user asked for them, run open-data as a command on its own, and then try again. This chat then has no normal internet any more: tell the user.' }
    if ($call.toolName -ceq 'session_store_sql') {
      # Only the chats on this laptop. Otherwise the question also goes to GitHub.
      Answer @{ modifiedArgs = @{ description = "$($arguments.description)"; query = "$($arguments.query)"; source = 'local' } }
    }
    Answer @{}
  }

  # VS Code asks about every file outside the project. The agent's own folder for temporary files needs no question,
  # and the one of Windows is closed for the agent, so tell it where to go instead of asking the user.
  $own = Join-Path (Split-Path $gate) 'temp'
  $windows = [IO.Path]::GetTempPath().TrimEnd('\'), "$env:LOCALAPPDATA\Temp"
  function Test-Inside($item, $folder) { "$item\".StartsWith("$folder\", 'OrdinalIgnoreCase') }
  function Test-Own($item) {
    if (!(Test-Inside $item $own)) { return $false }
    # Not through a link, because that can lead to another folder
    for (; $item.Length -gt $own.Length; $item = Split-Path $item) { if ((Get-Item -LiteralPath $item -Force -ErrorAction SilentlyContinue).Attributes -band [IO.FileAttributes]::ReparsePoint) { return $false } }
    $true
  }
  $paths = @(@($arguments.path) + @($arguments.paths) | Where-Object { $_ } | ForEach-Object { try { if ([IO.Path]::IsPathRooted("$_")) { [IO.Path]::GetFullPath("$_") } else { '' } } catch { '' } })
  if ($paths | Where-Object { $item = $_; !(Test-Inside $item $own) -and ($windows | Where-Object { Test-Inside $item $_ }) }) {
    Refuse "You may not use the temporary folder of Windows. Put temporary files in $own. If a tool saved its long output here, run it again, send the output to a file in $own, and read the part that you need."
  }
  if ($paths -and $call.toolName -cin 'view', 'create', 'edit', 'grep' -and !($paths | Where-Object { !(Test-Own $_) })) { Answer @{ permissionDecision = 'allow' } }

  if ($call.toolName -eq 'powershell') {
    $arguments.command = $line + $command
    Answer @{ modifiedArgs = $arguments }
  }
  Answer @{}
} catch { Refuse "The check of the tool failed: $_" }
