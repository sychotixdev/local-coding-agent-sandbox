// Opens and closes the customer data folder for the agent. It runs in VS Code, outside the agent's sandbox.
//
// The rule: the internet of a chat without data (INTERNET in team.env) and the data folder are never open together.
//   Opening: internet off, then the folder open, then the internet of INTERNET_WITH_DATA, which is normally off. The agent asks for it with open-data.
//   Closing: folder closed, chats that were used meanwhile locked, temporary files deleted, then INTERNET again.
//            This happens when the agent was idle for a while, when VS Code starts, or with close-data.
// While a chat is locked, check-tool.ps1 refuses its tools until the folder is open again.
//
// It also locks the folders of a project that can start programs outside the sandbox, until you allow a change.
const vscode = require('vscode'), fs = require('fs'), os = require('os'), path = require('path'), net = require('net'), { spawn } = require('child_process');
const config = JSON.parse(fs.readFileSync(path.join(__dirname, 'config.json'), 'utf8'));  // written by setup.ps1

const GATE = path.join(config.agent, 'gate');  // the agent can read this folder, but not change it
const ASK = path.join(config.agent, 'ask');    // the agent can write here
const TEMP = path.join(config.agent, 'temp');  // the agent's temporary files
const PRIVATE = [path.join(config.agent, 'data'), path.join(config.agent, 'results')];
const SESSIONS = path.join(process.env.COPILOT_HOME || path.join(os.homedir(), '.copilot'), 'session-state');
const GONE = 10000;         // a VS Code window that was silent for this long is gone
const LONGEST = 12 * 3600000;  // a chat that wrote nothing for this long is not working any more
let STORE;                  // this extension's own folder, set when it starts

const file = name => path.join(GATE, name);
const wait = ms => new Promise(done => setTimeout(done, ms));
const read = name => { try { return fs.readFileSync(file(name), 'utf8').trim(); } catch { return ''; } };
const write = (name, text) => fs.writeFileSync(file(name), text);
const age = name => { try { return Date.now() - fs.statSync(file(name)).mtimeMs; } catch { return Infinity; } };
let logged = '';
const log = text => {
  if (text === logged) return;  // an error can come back every second
  logged = text;
   try { fs.appendFileSync(file('log.txt'), `${new Date().toISOString()} ${text}\n`); } catch { }
};
const low = item => path.resolve(String(item)).toLowerCase();
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const inside = (item, folder) => `${path.resolve(item)}\\`.toLowerCase().startsWith(`${path.resolve(folder)}\\`.toLowerCase());

// ---- VS Code settings ----
async function set(key, value) {
  const now = vscode.workspace.getConfiguration().inspect(key);
  if (!now || same(now.globalValue, value)) return;
  await vscode.workspace.getConfiguration().update(key, value, vscode.ConfigurationTarget.Global);
}

// The internet that belongs to the state of the data folder. While it opens or closes, there is none.
async function setNetwork(state) {
  const [internet, sites] = { closed: [config.internet, config.sites], open: [config.internetWithData, config.sitesWithData] }[state] || ['off'];
  const limited = internet === 'limited' && sites.length > 0;  // an empty list would allow every site
  const on = limited || (internet === 'on' && state === 'closed');
  if (!on) await set('chat.agent.sandbox.network.allowNetwork', false);  // before the list changes
  await set('chat.agent.sandbox.network.allowedDomains', limited ? sites : []);
  // A list of sites only works together with this one on Windows. The list still keeps the local network closed.
  await set('chat.agent.sandbox.network.allowLocalNetwork', limited);
  await set('chat.agent.sandbox.network.allowNetwork', on);
}

// These can start programs on Windows, outside the sandbox, so the agent may read but not change them.
const LOCKED = ['.git', '.vscode', '.idea', '.husky', '.githooks', '.venv', 'venv'];
const gitSettings = folder => { try { return fs.readFileSync(path.join(folder, '.git', 'config'), 'utf8'); } catch { return ''; } };
function lockedIn(folder) {
  // A project can also have its Git hooks in another folder
  const hooks = /^\s*hookspath\s*=\s*"?(.*?)"?\s*$/im.exec(gitSettings(folder))?.[1].replaceAll('\\\\', '\\');
  const own = hooks ? path.resolve(folder, hooks) : folder, all = LOCKED.map(name => path.join(folder, name));
  // Not when a folder above it is in the list, such as .husky for .husky\_, because they unlock together
  return inside(own, folder) && low(own) !== low(folder) && !all.some(item => inside(own, item)) ? [...all, own] : all;
}
const unlocked = () => read('unlocked.txt').split('\n').filter(Boolean);
let found = [], foundAt = 0;
const hadGit = new Map(), warnedFor = new Set();
const warnOnce = (key, text) => { if (!warnedFor.has(key)) { warnedFor.add(key); vscode.window.showWarningMessage(text); } };
function projects() {
  if (Date.now() - foundAt < 10000) return found;
  // Windows does not see a difference between capitals and small letters, so each folder is in the list once
  const all = { items: new Map(), add(folder) { if (!this.items.has(low(folder))) this.items.set(low(folder), folder); } };
  const opened = windows().flatMap(item => item.folders);  // the folders that are open in all windows
  opened.forEach(folder => all.add(folder));
  const search = (folder, depth) => {  // clones can be in subfolders, such as one per client
    let items = [];
    try { items = fs.readdirSync(folder, { withFileTypes: true }); } catch { }
    if (depth === 1 || items.some(item => item.name === '.git')) all.add(folder);
    // The copy of the data that Power BI Desktop keeps in a project
    for (const item of items) if (/\.SemanticModel$/i.test(item.name) && fs.existsSync(path.join(folder, item.name, '.pbi', 'cache.abf'))) warnOnce(`cache ${low(path.join(folder, item.name))}`, `${path.join(folder, item.name, '.pbi', 'cache.abf')} holds the data of the report, and the agent can read it while it has internet. Delete it before you use the agent. Power BI Desktop can make it again when you save.`);
    if (depth < 3) for (const item of items) if (item.isDirectory() && !item.name.startsWith('.') && item.name !== 'node_modules') search(path.join(folder, item.name), depth + 1);
  };
  search(config.projects, 0);
  // Only what exists can be locked. VS Code can start programs with the settings in this folder, so it has to exist.
  for (const folder of all.items.values()) {
    const git = fs.existsSync(path.join(folder, '.git')), isOpen = opened.some(item => low(item) === low(folder));
    if (git || isOpen) try { fs.mkdirSync(path.join(folder, '.vscode'), { recursive: true }); } catch { }
    if (git && isOpen && hadGit.get(low(folder)) === false) warnOnce(`git ${low(folder)}`, `${folder} now has a .git folder. If you did not make it, the agent did: delete it before you use Git there, because its settings can start programs.`);
    hadGit.set(low(folder), git);
    if (/:\/\/[^/@\s]*:[^/@\s]*@|:\/\/[^/@\s]{40,}@|extraheader/i.test(gitSettings(folder))) warnOnce(`password ${low(folder)}`, `${folder}\\.git\\config contains a password or token, which the agent can read. Remove it from the address with "git remote set-url", and let Git ask for your login.`);
  }
  foundAt = Date.now();
  return found = [...all.items.values()].sort();
}

async function setFolders(open) {
  const key = 'chat.agent.sandbox.fileSystem.userConfiguredPaths';
  const now = vscode.workspace.getConfiguration().inspect(key)?.globalValue || {};
  const [data, results] = PRIVATE;
  const ours = {
    readwritePaths: [ASK, TEMP, ...(open ? [results] : [])],
    readonlyPaths: [config.projects, path.join(config.agent, 'bin'), path.join(config.agent, 'tools'), GATE, ...config.programs, ...(open ? [data] : []),
      ...projects().flatMap(lockedIn).filter(item => !unlocked().some(other => low(other) === low(item)))],
    // Files of all programs are in the temporary folder of Windows, so the agent has its own.
    deniedPaths: [os.tmpdir(), ...(open ? [] : PRIVATE)],
  };
  // Keep what the user added, but not what this extension wrote before, such as an earlier data folder
  const mine = [...new Set(Object.values(ours).flat().map(low))];
  const store = path.join(STORE, 'paths.json');
  let earlier = [];
  try { earlier = JSON.parse(fs.readFileSync(store, 'utf8')); } catch { }
  const known = new Set([...earlier, ...mine]);
  const value = {};
  for (const list of Object.keys(ours)) {
    const own = (now[list] || []).filter(item => !known.has(low(item)) && !inside(item, config.agent) && !(inside(item, config.projects) && LOCKED.includes(path.basename(item))));
    value[list] = [...ours[list], ...own];
  }
  if (known.size > earlier.length) fs.writeFileSync(store, JSON.stringify([...known]));
  await set(key, value);
  if (known.size > mine.length) fs.writeFileSync(store, JSON.stringify(mine));
}

async function setSandbox() {
  await set('chat.agent.sandbox.enabled', 'on');
  await set('chat.agent.sandbox.allowUnsandboxedCommands', false);
  await set('chat.agent.sandbox.credentials.authenticategit', false);
  await set('chat.agent.sandbox.credentials.authenticategh', false);
  // Otherwise the agent can read the tokens of tools such as npm, and write in caches that every chat can read
  await set('chat.agent.sandbox.fileSystem.allowDevToolAccess', false);
  // A profile would replace all these settings
  try { await set('chat.agent.sandbox.profiles.enabled', false); } catch { }
}

async function setOther() {
  const inspect = key => vscode.workspace.getConfiguration().inspect(key)?.globalValue || {};
  await set('chat.defaultConfiguration', { ...inspect('chat.defaultConfiguration'), approvals: 'manual' });
  // The sandbox already limits the internet to these sites, so do not ask about them again.
  const listed = [...config.internet === 'limited' ? config.sites : [], ...config.internetWithData === 'limited' ? config.sitesWithData : []];
  if (listed.length) {
    const sites = Object.fromEntries(listed.map(site => [`https://${site}`, true]));
    await set('chat.tools.urls.autoApprove', { ...inspect('chat.tools.urls.autoApprove'), ...sites });
  }
  await set('chat.agentHost.byokModels.enabled', true);
  for (const key of ['chat.defaultModel', 'chat.utilityModel', 'chat.utilitySmallModel']) await set(key, config.model);
  for (const key of ['git.autoRepositoryDetection', 'python.testing.autoTestDiscoverOnSaveEnabled']) {
    try { await set(key, false); } catch { }  // VS Code does not know the second one without the Python extension
  }
}

// ---- Chats ----
function chats() {
  let names = [];
  try { names = fs.readdirSync(SESSIONS); } catch { }
  return names.map(id => ({ id, events: path.join(SESSIONS, id, 'events.jsonl') }))
    .filter(chat => fs.existsSync(chat.events)).map(chat => ({ ...chat, changed: fs.statSync(chat.events).mtimeMs }));
}

const locked = () => new Set(read('locked.txt').split('\n').filter(Boolean));
const lock = ids => { const all = locked(); ids.forEach(id => all.add(id)); write('locked.txt', [...all].join('\n') + '\n'); };
const periods = () => read('periods.txt').split('\n').filter(Boolean).map(line => line.split(' ').map(Number));

// A copy of a locked chat has the same messages, so look at when they were written.
function sawData(chat) {
  const times = [...fs.readFileSync(chat.events, 'utf8').matchAll(/"timestamp":"([^"]+)"/g)].map(match => Date.parse(match[1]));
  return periods().some(([from, to]) => times.some(time => time >= from && time <= to));
}

// Subagents have their own number, but write in the file of their chat
const numbers = chat => new Set([chat.id, ...[...fs.readFileSync(chat.events, 'utf8').matchAll(/"sessionId":"([\w-]+)"/g)].map(match => match[1])]);

// From a question of the user until the agent, its subagents and its commands stop. A long command, such as
// training a model, goes on after the agent has answered, and closing the folder would stop it.
function busy(chat, since = Number(read('opened.txt'))) {
  if (Date.now() - chat.changed > LONGEST) return false;
  let working = false, subagents = 0;
  const commands = new Set();
  for (const line of fs.readFileSync(chat.events, 'utf8').split('\n')) {
    let event;
    try { event = JSON.parse(line); } catch { continue; }  // the last line may be half written
    const hook = event.type === 'hook.start' ? event.data?.hookType : '';
    if (event.type === 'abort' || (event.type === 'session.error' && !event.agentId)) { working = false; subagents = 0; }
    else if (event.type === 'system.notification' && event.data.kind?.type === 'shell_completed') commands.delete(event.data.kind.shellId);
    else if (event.type === 'tool.execution_start' && event.data.toolName === 'stop_powershell') commands.delete(event.data.arguments?.shellId);
    else if (event.type === 'tool.execution_complete' && event.data.result?.structuredContent?.shellId) {
      const id = event.data.result.structuredContent.shellId;
      if (/shellId: \S+ (completed|stopped)/.test(event.data.result.content)) commands.delete(id);
      else if (Date.parse(event.timestamp) >= since) commands.add(id);  // closing stopped the earlier ones
    }
    else if (event.type === 'user.message' && !event.agentId) working = true;
    else if (hook === 'subagentStart') subagents++;
    else if (hook === 'subagentStop') subagents = Math.max(0, subagents - 1);
    else if (hook === 'agentStop' && event.data.input?.sessionId === chat.id) working = false;
  }
  return working || subagents > 0 || commands.size > 0;
}

// ---- Opening and closing ----
async function open() {
  stillLeader();
  log('open: asked');
  write('state.txt', 'opening');
  write('opened.txt', String(Date.now()));
  await setNetwork('opening');
  await wait(2000);
  stillLeader();
  await setFolders(true);
  await wait(1000);
  stillLeader();
  await setNetwork('open');
  write('state.txt', 'open');
  log('open: done');
}

// The agent's own folders are emptied. In the temporary folder of Windows, only the long outputs that VS Code
// saved there for the agent are deleted: the other files belong to other programs, and the agent cannot use them.
function deleteTemporary() {
  const left = [];
  const remove = item => { try { fs.rmSync(item, { recursive: true, force: true, maxRetries: 5, retryDelay: 300 }); } catch { } if (fs.existsSync(item)) left.push(item); };
  for (const folder of [TEMP, ASK]) for (const name of fs.existsSync(folder) ? fs.readdirSync(folder) : []) remove(path.join(folder, name));
  remove(file('unlock-answer.txt'));  // has a text from the agent
  for (const name of fs.readdirSync(os.tmpdir())) if (/^\d+-copilot-tool-output-/.test(name)) remove(path.join(os.tmpdir(), name));
  return left;
}

let warned = false;
async function close(why) {
  stillLeader();
  // While it closes, check-tool.ps1 refuses the tools of every chat, because the temporary files still exist
  if (read('state.txt') !== 'deleting') {
    log(`close: ${why}`);
    write('state.txt', 'closing');
    await setNetwork('closing');
    await setFolders(false);
    await wait(2000);  // VS Code stops commands that still run with the old folders
    stillLeader();
    const from = Number(read('opened.txt')) || 0;
    const used = chats().filter(chat => chat.changed >= from);
    lock(used.flatMap(chat => [...numbers(chat)]));
    fs.appendFileSync(file('periods.txt'), `${from} ${Date.now()}\n`);
    write('state.txt', 'deleting');
    log(`close: locked ${used.length} chats`);
  }
  const left = deleteTemporary();
  if (left.length) {
    log(`close: could not delete ${left.join(', ')}`);
    if (!warned) vscode.window.showWarningMessage(`The agent cannot work, because these temporary files could not be deleted: ${left.join(', ')}. Close the programs that use them.`);
    warned = true;
    return;  // tried again at the next look
  }
  warned = false;
  await setNetwork('closed');
  write('state.txt', 'closed');
  log('close: done');
}

// ---- Changes to a locked folder ----
// The agent asks with unlock-folder. Its request is only text, so it is compared with the projects that are known here.
let asking = false;
async function askUnlock() {
  const request = path.join(ASK, 'unlock.json');
  if (asking || !fs.existsSync(request)) return;
  let want = {}, waited = 0;
  try { waited = Date.now() - fs.statSync(request).mtimeMs; want = JSON.parse(fs.readFileSync(request, 'utf8')) || {}; } catch { }
  const here = (vscode.workspace.workspaceFolders || []).some(item => inside(item.uri.fsPath, String(want.project)));
  if (!here && waited < 5000) return;  // the window with that project asks, or else any window
  asking = true;
  try {
    // Only one window can move it, so only one asks
    const taken = file(`unlock-${process.pid}.json`);
    try { fs.renameSync(request, taken); } catch { return; }
    fs.rmSync(taken, { recursive: true, force: true });
    const id = String(want.id).replace(/[^\w-]/g, '').slice(0, 40);
    const project = projects().find(folder => low(folder) === low(want.project));
    const target = project && lockedIn(project).find(item => low(item) === low(path.resolve(project, String(want.name))));
    let allowed = false;
    if (target) {
      const name = path.relative(project, target);
      const hidden = ['.git', '.venv', 'venv'].includes(name) ? ` Source Control does not show changes in ${name}.` : '';
      const detail = `${target}\n\nThis folder can start programs on your laptop, outside the sandbox. It is locked again when the agent is done. Look at the changes before you go on.${hidden}`;
      allowed = await vscode.window.showWarningMessage(`The agent asks to change ${name} in ${path.basename(project)}. Allow this?`, { modal: true, detail }, 'Allow') === 'Allow';
      if (allowed) {
        // First let unlock-folder end, because changing the sandbox would show it as failed.
        // Until the folder is unlocked, check-tool.ps1 waits with the next command.
        write('unlocking.txt', '');
        write('unlock-answer.txt', `${id} yes`);
        await wait(6000);
        write('unlocked.txt', [...new Set([...unlocked(), target])].join('\n') + '\n');
        await wait(2500);
        fs.rmSync(file('unlocking.txt'), { force: true });
      }
      log(`unlock ${target}: ${allowed ? 'allowed' : 'refused'}`);
    }
    if (!allowed) write('unlock-answer.txt', `${id} no`);
  } finally { asking = false; }
}

// Locks the folders again when no chat works any more
function relock(start) {
  if (!unlocked().length) return;
  const since = Date.now() - age('unlocked.txt');
  if (!start && (Date.now() - since < 10000 || chats().some(chat => chat.changed >= since && busy(chat, since)))) return;
  write('unlocked.txt', '');
  log('locked the project folders again');
}

// ---- What you see in VS Code ----
let bar, modelOn = false, modelAt = 0;
function showState() {
  if (Date.now() - modelAt > 5000) {
    modelAt = Date.now();
    const line = net.connect(config.port, '127.0.0.1');
    const done = on => { modelOn = on; line.destroy(); };
    line.setTimeout(2000, () => done(false)); line.on('connect', () => done(true)); line.on('error', () => done(false));
  }
  const state = read('state.txt');
  const [data, internet] = { closed: ['closed', config.internet], open: ['open', config.internetWithData], opening: ['opening', 'off'] }[state] || ['closing', 'off'];
  bar.text = `${state === 'open' ? '$(unlock)' : '$(lock)'} Data ${data} · Internet ${internet} · Model ${modelOn ? 'on' : 'off'}`;
  bar.tooltip = 'What the agent can use now: the customer data folder, the internet and the local model. Click to change it.';
}

async function menu() {
  const items = [];
  if (read('state.txt') === 'open') items.push({ label: 'Close the data folder', detail: 'Stops commands of the agent that still run', run: () => fs.writeFileSync(path.join(ASK, 'close'), 'close') });
  if (!modelOn) items.push({ label: 'Start the model', detail: 'Opens a small window. The first answer can take a few minutes', run: () => spawn('cmd.exe', ['/c', 'start-llm.cmd'], { cwd: path.join(config.agent, 'bin'), detached: true, stdio: 'ignore' }).on('error', error => log(`error: ${error.message}`)).unref() });
  if (!items.length) return vscode.window.showInformationMessage('The data folder is closed and the model is on. The agent opens the data folder by itself when it needs it.');
  (await vscode.window.showQuickPick(items, { placeHolder: 'Data gate' }))?.run();
}

// Tells you once why a chat has no normal internet any more, when you go on in it
const told = new Set(), checked = new Map();
async function tellLocked() {
  if (!vscode.window.state.focused) return;  // you typed in the window that has the focus
  const closed = periods().at(-1)?.[1], ids = locked();
  for (const chat of closed ? chats() : []) {
    if (chat.changed <= closed || !ids.has(chat.id) || told.has(chat.id) || checked.get(chat.id) === chat.changed) continue;
    checked.set(chat.id, chat.changed);
    const again = fs.readFileSync(chat.events, 'utf8').split('\n').some(line => {
      try { const event = JSON.parse(line); return event.type === 'user.message' && !event.agentId && Date.parse(event.timestamp) > closed; } catch { return false; }
    });
    if (!again) continue;
    told.add(chat.id);
    const internet = config.internetWithData === 'limited' ? 'only the internet sites for work with data' : 'no internet';
    const choice = await vscode.window.showInformationMessage(`This chat was used while the data folder was open. The agent can go on with the data, but has ${internet} here. For other work, start a new chat.`, 'New chat');
    if (choice) await vscode.commands.executeCommand('workbench.action.chat.newChat');
  }
}

// ---- Every second, in one of the VS Code windows ----
const me = `${process.pid}-${Math.random().toString(36).slice(2)}`;
const looked = new Map();
const alive = id => { try { process.kill(Number(id.split('-')[0]), 0); return true; } catch (error) { return error.code === 'EPERM'; } };

// Every window writes in gate\windows which folders it has open
function windows() {
  let names = [];
  try { names = fs.readdirSync(file('windows')); } catch { }
  return names.filter(name => alive(name) && age(path.join('windows', name)) < GONE).map(name => {
    try { return { name, folders: JSON.parse(read(path.join('windows', name))) }; } catch { return { name, folders: [] }; }
  });
}

// After sleep, two windows can both think that the other one is gone. The last one that wrote its name goes on.
function stillLeader() { if (read('leader.txt') !== me) throw new Error('another window took over'); }

const requested = name => { try { return Date.now() - fs.statSync(path.join(ASK, name)).mtimeMs; } catch { return 0; } };
function asked(name) {
  const request = path.join(ASK, name);
  if (!fs.existsSync(request)) return false;
  try { fs.rmSync(request, { recursive: true, force: true }); } catch { return name === 'close'; }  // a program of the agent can hold it
  return true;
}

async function look(start) {
  const state = read('state.txt');
  if (state !== 'open' && state !== 'closed') return close(state ? 'was not finished' : 'first start');
  if (start && state === 'open') return close('VS Code was closed');
  if (asked('close') && state === 'open') return close('asked');
  // Not at once, so that the command open-data ends first. Changing the sandbox would show it as failed.
  if (requested('open') > 6000 && asked('open') && state === 'closed') return open();
  if (state === 'open') {
    const used = chats().filter(chat => chat.changed >= Number(read('opened.txt')));
    const last = Math.max(Date.now() - age('state.txt'), ...used.map(chat => chat.changed));
    if (Date.now() - last > config.closeMinutes * 60000 && !used.some(chat => busy(chat))) return close('idle');
  } else {
    const known = locked();
    for (const chat of chats()) {
      const seen = looked.get(chat.id) || 0;  // twice, because a copy may still be written the first time
      if (known.has(chat.id) || seen > 1) continue;
      looked.set(chat.id, seen + 1);
      if (sawData(chat)) { lock([chat.id]); log(`locked a copy: ${chat.id}`); }
    }
  }
}

exports.activate = context => {
  STORE = context.globalStorageUri.fsPath;
  for (const folder of [STORE, file('windows')]) fs.mkdirSync(folder, { recursive: true });
  // Without another window, VS Code was closed before this. The window that takes the lead handles that.
  if (!windows().length) write('start.txt', '');
  for (const name of fs.readdirSync(file('windows'))) if (!alive(name)) fs.rmSync(file(path.join('windows', name)), { force: true });

  bar = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Right, 1000);
  bar.command = 'dataGate.menu';
  bar.show();
  context.subscriptions.push(bar, vscode.commands.registerCommand('dataGate.menu', menu));

  let working = false;
  const tick = async () => {
    const folders = (vscode.workspace.workspaceFolders || []).map(item => item.uri.fsPath.replace(/^[a-z]:/, drive => drive.toUpperCase()));
    try { write(path.join('windows', me), JSON.stringify(folders)); } catch (error) { log(`error: ${error.message}`); }
    try { showState(); } catch (error) { log(`error: ${error.message}`); }
    tellLocked().catch(error => log(`error: ${error.message}`));
    askUnlock().catch(error => log(`error: ${error.message}`));  // does not wait, because a question can stay open
    if (working) return;
    working = true;
    const leader = read('leader.txt');
    if (leader !== me) {
      // Take the lead at the next look, if no other window did at the same moment
      // The file is empty for a moment while the other window writes it
      try { if (age('leader.txt') > GONE || (leader && !alive(leader))) write('leader.txt', me); } catch (error) { log(`error: ${error.message}`); }
    } else {
      const beat = setInterval(() => { try { if (read('leader.txt') === me) write('leader.txt', me); } catch { } }, 2000);  // opening and closing take a while
      const start = fs.existsSync(file('start.txt'));
      let failed = false;
      // Each step runs, also when one before it fails. The settings are put back when someone changed them meanwhile.
      for (const step of [
        () => write('leader.txt', me),
        () => look(start),
        () => relock(start),
        setSandbox,
        () => setNetwork(read('state.txt')),
        () => setFolders(read('state.txt') === 'open'),
        () => { if (start) return setOther(); },
        () => { if (start && !failed) fs.rmSync(file('start.txt'), { force: true }); },
      ]) {
        try { stillLeader(); await step(); } catch (error) { failed = true; log(`error: ${error.message}`); }
      }
      clearInterval(beat);
    }
    working = false;
  };
  const timer = setInterval(tick, 1000);
  context.subscriptions.push({ dispose: () => {
    clearInterval(timer);
    fs.rmSync(file(path.join('windows', me)), { force: true });
    if (read('leader.txt') === me) fs.rmSync(file('leader.txt'), { force: true });
  } });
  return tick();
};
