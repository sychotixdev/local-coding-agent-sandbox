# Opens the agent on the project you are in. setup.ps1 copies this to AGENT_DIR\bin and makes it
# the command "opencode", which is also what the OpenCode extension in VS Code runs.
$ErrorActionPreference = 'Stop'
trap { Write-Host "$_" -ForegroundColor Red; exit 1 }
$settings = [IO.File]::ReadAllText("$PSScriptRoot\agent.json") | ConvertFrom-Json
$Box = $settings.box; $Projects = $settings.projects; $Llm = $settings.llm; $Shared = $settings.shared; $DataDays = $settings.dataDays; $Results = $settings.results; $ResultsDays = $settings.resultsDays

$encoding = [Console]::OutputEncoding
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }  # Git writes accents in UTF-8
$root = "$(cmd /c 'git rev-parse --show-toplevel 2>&1')"
$failed = $LASTEXITCODE
try { [Console]::OutputEncoding = $encoding } catch { }
if ($failed) { throw $(if ($root -like '*not a git repository*') { 'Open the folder of a Git clone first.' } else { "Git cannot read this folder: $root" }) }
$root = $root.Replace('/', '\')
if ($root -notlike "$([WildcardPattern]::Escape($Projects))\*") { throw "The agent only works on projects in $Projects. Clone this one there, or change PROJECTS in .env and run setup.cmd." }
$path = $root.Substring($Projects.Length + 1).Replace('\', '/')
if ($path -notmatch '^[\w .%/-]+$') { throw "The folder name $path has special characters. Rename it first." }
if (!(Test-Path "$root\.git" -PathType Container)) { throw 'This is a Git worktree or submodule. Open the main clone instead.' }
if ((Test-Path "$root\.git\config") -and [IO.File]::ReadAllText("$root\.git\config") -match '://[^/@\s]*:[^/@\s]*@|://[^/@\s]{40,}@|extraheader') { throw "The address of this clone contains a password or token, which the agent could read. Change it with 'git remote set-url', and let Git ask for your login." }

# The sandbox does not start when a folder that it uses is gone.
New-Item -ItemType Directory -Force $Results | Out-Null

# The names of the models, or nothing if no program answers
function Get-Models {
  $request = [Net.WebRequest]::Create('http://127.0.0.1:8080/v1/models')
  $request.Proxy = $null; $request.Timeout = 5000
  try { (New-Object IO.StreamReader $request.GetResponse().GetResponseStream()).ReadToEnd() }
  catch [Net.WebException] { if ($_.Exception.Status -ne 'ConnectFailure') { "$($_.Exception.Message)" } }
}
$models = Get-Models
if (!$models) {
  Write-Host 'Starting the model. Your first answer takes a minute longer.'
  Start-Process "$Llm\start-llm.cmd" -WindowStyle Minimized
  for ($i = 0; !$models -and $i -lt 60; $i++) { Start-Sleep 1; $models = Get-Models }
  if (!$models) { throw "The model server did not start. Look in its window in the taskbar, or at the end of $Llm\logs\llama-server.log." }
}
if ($models -notlike '*qwen4*') { throw "Another program uses port 8080, so the model cannot start. Close that program first. It answered: $($models.Substring(0, [Math]::Min(100, $models.Length)))" }
New-Item -ItemType Directory -Force "$Shared\files\data" | Out-Null
$old = @(Get-ChildItem "$Shared\files\data" -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -ne "$Shared\files\data\README.txt" -and $_.CreationTime -lt (Get-Date).AddDays(-$DataDays) }).Count
if ($old) { Write-Host "Your data folder has $old file(s) older than $DataDays days. Type data to open it, and delete what you no longer need." -ForegroundColor Yellow }
$old = @(Get-ChildItem $Results -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -ne "$Results\README.txt" -and $_.LastWriteTime -lt (Get-Date).AddDays(-$ResultsDays) }).Count
if ($old) { Write-Host "Your results folder has $old file(s) older than $ResultsDays days. Type results to open it, and delete what you no longer need." -ForegroundColor Yellow }
# The sandbox cannot see that this window is closed. It stops the agent when this file no longer changes.
$alive = "$Shared\alive\$PID"
New-Item -ItemType Directory -Force "$Shared\alive" | Out-Null
Get-ChildItem "$Shared\alive" | Where-Object LastWriteTime -lt (Get-Date).AddDays(-1) | Remove-Item
$beat = [powershell]::Create().AddScript({ param($file) while ($true) { [IO.File]::WriteAllText($file, [DateTime]::Now.Ticks); Start-Sleep 5 } }).AddArgument($alive)
$beat.BeginInvoke() | Out-Null
# Once the agent has opened the data folder, you approve every question it wants to look up.
$ask = [powershell]::Create().AddScript({
  param($Box, $id)
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $start = New-Object Diagnostics.ProcessStartInfo ssh, "-T $Box.sbx bash /in/setup/approve.sh $id"
  $start.UseShellExecute = $false; $start.CreateNoWindow = $true
  $start.RedirectStandardInput = $true; $start.RedirectStandardOutput = $true
  $start.StandardOutputEncoding = [Text.Encoding]::UTF8
  $ssh = [Diagnostics.Process]::Start($start)
  while ($null -ne ($question = $ssh.StandardOutput.ReadLine())) {
    # The window can open while you type. So no letter answers it, and Enter, Space and Esc mean no.
    $window = New-Object Windows.Forms.Form -Property @{ Text = 'Send this question to the web?'; TopMost = $true; StartPosition = 'CenterScreen'; AutoSize = $true; AutoSizeMode = 'GrowAndShrink'; FormBorderStyle = 'FixedDialog'; MinimizeBox = $false; MaximizeBox = $false; Padding = '16, 16, 16, 16'; Font = New-Object Drawing.Font('Segoe UI', 11) }
    $rows = New-Object Windows.Forms.FlowLayoutPanel -Property @{ FlowDirection = 'TopDown'; WrapContents = $false; AutoSize = $true; Dock = 'Fill' }
    foreach ($text in 'The agent has seen the data in your data folder. It wants to look this up:', $question, 'Do not send it if it says anything about a customer, or if you do not understand it.') {
      $label = New-Object Windows.Forms.Label -Property @{ Text = $text; AutoSize = $true; UseMnemonic = $false; MaximumSize = '560, 0'; Margin = '3, 3, 3, 14' }
      if ($text -ceq $question) { $label.Font = New-Object Drawing.Font('Segoe UI', 12, [Drawing.FontStyle]::Bold) }
      $rows.Controls.Add($label)
    }
    $buttons = New-Object Windows.Forms.FlowLayoutPanel -Property @{ AutoSize = $true }
    $no = New-Object Windows.Forms.Button -Property @{ Text = 'Do not send'; AutoSize = $true; DialogResult = 'No' }
    $yes = New-Object Windows.Forms.Button -Property @{ Text = 'Send'; AutoSize = $true; DialogResult = 'Yes' }
    $buttons.Controls.AddRange(@($no, $yes)); $rows.Controls.Add($buttons); $window.Controls.Add($rows)
    $window.AcceptButton = $no; $window.CancelButton = $no; $window.ActiveControl = $no
    [Media.SystemSounds]::Exclamation.Play()
    $answer = $window.ShowDialog()
    $window.Dispose()
    $ssh.StandardInput.WriteLine($(if ($answer -eq 'Yes') { 'yes' } else { 'no' }))
  }
}).AddArgument($Box).AddArgument($PID)
$ask.BeginInvoke() | Out-Null
ssh -t "$Box.sbx" "SESSION=$PID ALIVE=/in/alive/$PID bash /in/setup/open.sh '/projects/$path'"
$code = $LASTEXITCODE
$beat.Stop()
Remove-Item $alive -ErrorAction SilentlyContinue
exit $code
