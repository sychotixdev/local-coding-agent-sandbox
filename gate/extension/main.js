// Opens and closes the customer data folder for the agent. It runs in VS Code, outside the agent's sandbox.
//
// The rule: the internet of a chat without data (INTERNET in team.env) and the data folder are never open together.
//   Opening: internet off, then the folder open, then the internet of INTERNET_WITH_DATA, which is normally off. The agent asks for it with open-data.
//   Closing: folder closed, chats that were used meanwhile locked, temporary files deleted, then INTERNET again.
//            This happens when the agent was idle for a while, when VS Code starts, or with close-data.
// While a chat is locked, check-tool.ps1 refuses its tools until the folder is open again.
//
// It also locks the folders of a project that can start programs outside the sandbox, until you allow a change.
const vscode = require('vscode'), fs = require('fs'), os = require('os'), path = require('path');
const config = JSON.parse(fs.readFileSync(path.join(__dirname, 'config.json'), 'utf8'));  // written by setup.ps1

const GATE = path.join(config.agent, 'gate');  // the agent can read this folder, but not change it
const ASK = path.join(config.agent, 'ask');    // the agent can write here
const TEMP = path.join(config.agent, 'temp');  // the agent's temporary files
const PRIVATE = [path.join(config.agent, 'data'), path.join(config.agent, 'results')];
const SESSIONS = path.join(process.env.COPILOT_HOME || path.join(os.homedir(), '.copilot'), 'session-state');
const LEADER_GONE = 10000;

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
const LOCKED = ['.git', '.vscode', '.idea', '.husky', '.githooks'];
const unlocked = () => read('unlocked.txt').split('\n').filter(Boolean);
let found = [], foundAt = 0;
function projects() {
  if (Date.now() - foundAt < 10000) return found;
  const all = new Set((vscode.workspace.workspaceFolders || []).map(item => item.uri.fsPath.replace(/^[a-z]:/, drive => drive.toUpperCase())));
  const search = (folder, depth) => {  // clones can be in subfolders, such as one per client
    let items = [];
    try { items = fs.readdirSync(folder, { withFileTypes: true }); } catch { }
    if (depth === 1 || items.some(item => item.name === '.git')) all.add(folder);
    if (depth < 3) for (const item of items) if (item.isDirectory() && !item.name.startsWith('.') && item.name !== 'node_modules') search(path.join(folder, item.name), depth + 1);
  };
  search(config.projects, 0);
  // Only what exists can be locked. VS Code can start programs with the settings in this folder, so it has to exist.
  for (const folder of all) if (fs.existsSync(path.join(folder, '.git'))) try { fs.mkdirSync(path.join(folder, '.vscode'), { recursive: true }); } catch { }
  foundAt = Date.now();
  return found = [...all].sort();
}

async function setFolders(open) {
  const key = 'chat.agent.sandbox.fileSystem.userConfiguredPaths';
  const now = vscode.workspace.getConfiguration().inspect(key)?.globalValue || {};
  const [data, results] = PRIVATE;
  const ours = {
    readwritePaths: [ASK, TEMP, ...(open ? [results] : [])],
    readonlyPaths: [config.projects, path.join(config.agent, 'bin'), path.join(config.agent, 'tools'), GATE, ...(open ? [data] : []),
      ...projects().flatMap(folder => LOCKED.map(name => path.join(folder, name))).filter(item => !unlocked().includes(item))],
    // Files of all programs are in the temporary folder of Windows, so the agent has its own.
    deniedPaths: [os.tmpdir(), ...(open ? [] : PRIVATE)],
  };
  const value = {};
  for (const list of Object.keys(ours)) {
    // Keep what the user added, except in the folders above
    const own = (now[list] || []).filter(item => !inside(item, config.agent) && !(inside(item, config.projects) && LOCKED.includes(path.basename(item))) && !Object.values(ours).flat().includes(item));
    value[list] = [...ours[list], ...own];
  }
  await set(key, value);
}

async function setSandbox() {
  await set('chat.agent.sandbox.enabled', 'on');
  await set('chat.agent.sandbox.allowUnsandboxedCommands', false);
  await set('chat.agent.sandbox.credentials.authenticategit', false);
  await set('chat.agent.sandbox.credentials.authenticategh', false);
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
  let working = false, subagents = 0;
  const commands = new Set();
  for (const line of fs.readFileSync(chat.events, 'utf8').split('\n')) {
    let event;
    try { event = JSON.parse(line); } catch { continue; }  // the last line may be half written
    const hook = event.type === 'hook.start' ? event.data?.hookType : '';
    if (event.type === 'abort') { working = false; subagents = 0; }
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
  log('open: asked');
  write('state.txt', 'opening');
  write('opened.txt', String(Date.now()));
  await setNetwork('opening');
  await wait(2000);
  await setFolders(true);
  await wait(1000);
  await setNetwork('open');
  write('state.txt', 'open');
  log('open: done');
}

// The agent's own folder is emptied. In the temporary folder of Windows, only the long outputs that VS Code
// saved there for the agent are deleted: the other files belong to other programs, and the agent cannot use them.
function deleteTemporary() {
  const left = [];
  const remove = item => { try { fs.rmSync(item, { recursive: true, force: true, maxRetries: 5, retryDelay: 300 }); } catch { } if (fs.existsSync(item)) left.push(item); };
  for (const name of fs.existsSync(TEMP) ? fs.readdirSync(TEMP) : []) remove(path.join(TEMP, name));
  for (const name of fs.readdirSync(os.tmpdir())) if (/^\d+-copilot-tool-output-/.test(name)) remove(path.join(os.tmpdir(), name));
  return left;
}

let warned = false;
async function close(why) {
  log(`close: ${why}`);
  write('state.txt', 'closing');  // from here on, locked chats are refused
  await setNetwork('closing');
  await setFolders(false);
  await wait(2000);  // VS Code stops commands that still run with the old folders
  const from = Number(read('opened.txt')) || 0;
  const used = chats().filter(chat => chat.changed >= from);
  lock(used.flatMap(chat => [...numbers(chat)]));
  const left = deleteTemporary();
  if (left.length) {
    log(`close: could not delete ${left.join(', ')}`);
    if (!warned) vscode.window.showWarningMessage(`The agent has no internet, because these temporary files could not be deleted: ${left.join(', ')}. Close the programs that use them.`);
    warned = true;
    return;  // tried again at the next look
  }
  warned = false;
  fs.appendFileSync(file('periods.txt'), `${from} ${Date.now()}\n`);
  await setNetwork('closed');
  write('state.txt', 'closed');
  log(`close: done, locked ${used.length} chats`);
}

// ---- Changes to a locked folder ----
// The agent asks with unlock-folder. Its request is only text, so it is compared with the projects that are known here.
let asking = false;
async function askUnlock() {
  const request = path.join(ASK, 'unlock.json');
  if (asking || !fs.existsSync(request)) return;
  let want = {}, waited = 0;
  try { waited = Date.now() - fs.statSync(request).mtimeMs; want = JSON.parse(fs.readFileSync(request, 'utf8')); } catch { }
  const equal = (a, b) => path.resolve(String(a)).toLowerCase() === path.resolve(String(b)).toLowerCase();
  const here = (vscode.workspace.workspaceFolders || []).some(item => inside(item.uri.fsPath, String(want.project)));
  if (!here && waited < 5000) return;  // the window with that project asks, or else any window
  asking = true;
  try {
    fs.rmSync(request, { recursive: true, force: true });
    const id = String(want.id).replace(/[^\w-]/g, '').slice(0, 40);
    const project = projects().find(folder => equal(folder, want.project));
    let allowed = false;
    if (project && LOCKED.includes(want.name)) {
      const target = path.join(project, want.name);
      const detail = `${target}\n\nThis folder can start programs on your laptop, outside the sandbox. It is locked again when the agent is done. Look at the changes before you go on.${want.name === '.git' ? ' Source Control does not show changes in .git.' : ''}`;
      allowed = await vscode.window.showWarningMessage(`The agent asks to change ${want.name} in ${path.basename(project)}. Allow this?`, { modal: true, detail }, 'Allow') === 'Allow';
      if (allowed) {
        write('unlocked.txt', [...new Set([...unlocked(), target])].join('\n') + '\n');
        await wait(4000);  // the settings change within a second, and VS Code then starts a new shell
      }
      log(`unlock ${target}: ${allowed ? 'allowed' : 'refused'}`);
    }
    write('unlock-answer.txt', `${id} ${allowed ? 'yes' : 'no'}`);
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

// ---- Every second, in one of the VS Code windows ----
const me = `${process.pid}`;
const looked = new Map();

function asked(name) {
  const request = path.join(ASK, name);
  if (!fs.existsSync(request)) return false;
  fs.rmSync(request, { recursive: true, force: true });
  return true;
}

async function look(start) {
  const state = read('state.txt');
  if (state !== 'open' && state !== 'closed') return close(state ? 'was not finished' : 'first start');
  if (start && state === 'open') return close('VS Code was closed');
  if (asked('close') && state === 'open') return close('asked');
  if (asked('open') && state === 'closed') return open();
  if (state === 'open') {
    const used = chats().filter(chat => chat.changed >= Number(read('opened.txt')));
    const last = Math.max(Date.now() - age('state.txt'), ...used.map(chat => chat.changed));
    if (Date.now() - last > config.closeMinutes * 60000 && !used.some(busy)) return close('idle');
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
  let working = false, first = true;
  const tick = async () => {
    askUnlock().catch(error => log(`error: ${error.message}`));  // does not wait, because a question can stay open
    if (working) return;
    working = true;
    try {
      const leader = read('leader.txt');
      const gone = age('leader.txt') > LEADER_GONE;
      if (leader === me || gone) {
        write('leader.txt', me);
        const beat = setInterval(() => write('leader.txt', me), 2000);  // opening and closing take a while
        try {
          await look(first && gone);
          relock(first && gone);
          // Also puts back what someone changed in the settings meanwhile
          const state = read('state.txt');
          await setSandbox();
          await setNetwork(state);
          await setFolders(state === 'open');
          if (first) await setOther();
          first = false;
        } finally { clearInterval(beat); }
      }
    } catch (error) { log(`error: ${error.message}`); }
    working = false;
  };
  const timer = setInterval(tick, 1000);
  context.subscriptions.push({ dispose: () => clearInterval(timer) });
  return tick();
};
