// Tests gate/extension/main.js with a made-up VS Code. Run: node --test tests/gate.test.js
const test = require('node:test'), assert = require('node:assert'), fs = require('fs'), os = require('os'), path = require('path'), Module = require('module');

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'gate-test-'));
const at = (...names) => path.join(root, ...names);
for (const name of ['agent/gate', 'agent/ask', 'agent/temp', 'agent/data', 'agent/results', 'windows-temp', 'copilot/session-state', 'extension', 'projects/one', 'projects/client/deep/.git']) fs.mkdirSync(at(name), { recursive: true });
process.env.COPILOT_HOME = at('copilot');
process.env.TEMP = process.env.TMP = process.env.TMPDIR = at('windows-temp');
fs.copyFileSync(path.join(__dirname, '../gate/extension/main.js'), at('extension/main.js'));
const configure = more => fs.writeFileSync(at('extension/config.json'), JSON.stringify({ agent: at('agent'), projects: at('projects'), internet: 'limited', sites: ['pypi.org'], closeMinutes: 0.05, model: 'm', programs: [at('python')], port: 9, ...more }));
configure({ internetWithData: 'off', sitesWithData: [] });

const settings = { 'chat.agent.sandbox.fileSystem.userConfiguredPaths': { readonlyPaths: ['D:\\mine', 'C:\\old\\data'], readwritePaths: ['C:\\old\\results'] } };
fs.mkdirSync(at('store')); fs.writeFileSync(at('store/paths.json'), JSON.stringify(['c:\\old\\data', 'c:\\old\\results']));  // written before AGENT_DIR changed
const bar = { show() { }, dispose() { } }, told = [];
const questions = []; let answer;  // what the user is asked, and clicks
const history = [];  // every moment, with what the agent could do then
const canRead = () => (settings['chat.agent.sandbox.fileSystem.userConfiguredPaths'].readonlyPaths || []).includes(at('agent/data'));
const vscode = {
  ConfigurationTarget: { Global: 1 },
  StatusBarAlignment: { Right: 2 }, commands: { registerCommand: () => ({ dispose() {} }), executeCommand: async () => { } },
  window: { state: { focused: true }, createStatusBarItem: () => bar, showInformationMessage: async text => { told.push(text); }, showWarningMessage: async (text, options, button) => { if (!button) return void history.push({ warning: text }); questions.push(`${text} ${options.detail}`); return answer; } },
  workspace: { getConfiguration: () => ({ inspect: key => ({ globalValue: settings[key] }), update: async (key, value) => { if (key.startsWith('python.')) throw new Error('not a registered configuration'); settings[key] = value; history.push({ internet: settings['chat.agent.sandbox.network.allowNetwork'], data: canRead(), sites: settings['chat.agent.sandbox.network.allowedDomains'] }); } }) },
};
const load = Module._load;
Module._load = (name, ...rest) => name === 'vscode' ? vscode : load(name, ...rest);

const gate = (name, text) => text === undefined ? fs.readFileSync(at('agent/gate', name), 'utf8').trim() : fs.writeFileSync(at('agent/gate', name), text);
const event = (type, more = '', time = new Date().toISOString()) => `{"type":"${type}","data":{${more}},"timestamp":"${time}"}\n`;
const chat = (id, text) => { fs.mkdirSync(at('copilot/session-state', id), { recursive: true }); fs.appendFileSync(at('copilot/session-state', id, 'events.jsonl'), text); };
const until = async (what, check, ms = 15000) => { const end = Date.now() + ms; while (!check()) { if (Date.now() > end) assert.fail(`did not happen: ${what}`); await new Promise(done => setTimeout(done, 100)); } };
const context = { subscriptions: [], globalStorageUri: { fsPath: at('store') } };
const hook = (type, id) => event('hook.start', `"hookType":"${type}","input":{"sessionId":"${id}"}`);

test('the data folder and the internet are never open together', async () => {
  gate('state.txt', 'closed'); gate('locked.txt', ''); gate('periods.txt', '');
  chat('before', event('user.message') + hook('agentStop', 'before'));
  await new Promise(done => setTimeout(done, 50));
  await require(at('extension/main.js')).activate(context);
  await until('ready', () => settings['chat.defaultConfiguration']);
  const paths = () => settings['chat.agent.sandbox.fileSystem.userConfiguredPaths'];
  assert.equal(settings['chat.agent.sandbox.enabled'], 'on');
  assert.equal(settings['chat.agent.sandbox.network.allowNetwork'], true);
  assert.deepEqual(settings['chat.agent.sandbox.network.allowedDomains'], ['pypi.org']);
  assert.ok(paths().deniedPaths.includes(at('agent/data')) && paths().deniedPaths.includes(at('agent/results')) && paths().deniedPaths.includes(at('windows-temp')));
  for (const name of ['projects/one/.vscode', 'projects/one/.git', 'projects/client/deep/.git']) assert.ok(paths().readonlyPaths.includes(at(...name.split('/'))), `${name} is locked`);
  assert.ok(fs.existsSync(at('projects/client/deep/.vscode')) && !fs.existsSync(at('projects/one/.vscode')), 'only a Git project gets the folder');
  assert.ok(paths().readonlyPaths.includes('D:\\mine') && paths().readonlyPaths.includes(at('python')), 'folders of the user stay');
  assert.ok(!JSON.stringify(paths()).includes('old'), 'an earlier data folder is not kept');
  assert.equal(settings['chat.agent.sandbox.fileSystem.allowDevToolAccess'], false);

  assert.equal(settings['chat.defaultConfiguration'].approvals, 'manual');
  assert.deepEqual(settings['chat.tools.urls.autoApprove'], { 'https://pypi.org': true });

  // A locked folder of a project
  const ask = (id, project, name) => fs.writeFileSync(at('agent/ask/unlock.json'), JSON.stringify({ id, project, name }));
  const locked = () => paths().readonlyPaths.includes(at('projects/client/deep/.vscode'));
  const old = new Date(Date.now() - 6000);  // the project is not open in this window
  const answered = async (id, project, name) => { ask(id, project, name); fs.utimesSync(at('agent/ask/unlock.json'), old, old); await until(`answer ${id}`, () => fs.existsSync(at('agent/gate/unlock-answer.txt')) && gate('unlock-answer.txt').startsWith(id)); return gate('unlock-answer.txt'); };
  answer = 'Allow';
  assert.equal(await answered('a', at('agent'), 'gate'), 'a no');
  assert.equal(await answered('b', at('projects/client/deep'), '../../../agent/gate'), 'b no');
  assert.equal(questions.length, 0, 'other folders are refused without a question');
  answer = undefined;
  assert.equal(await answered('c', at('projects/client/deep'), '.vscode'), 'c no');
  assert.ok(questions.length === 1 && questions[0].includes(at('projects/client/deep/.vscode')) && locked());
  answer = 'Allow';
  chat('works', event('user.message'));
  assert.equal(await answered('d', at('projects/client/deep'), '.vscode'), 'd yes');
  await until('unlocked', () => !locked());
  assert.ok(paths().readonlyPaths.includes(at('projects/client/deep/.git')), 'only that folder is unlocked');
  chat('works', event('assistant.message'));
  await new Promise(done => setTimeout(done, 9000));
  assert.ok(!locked(), 'stays unlocked while the agent works');
  chat('works', hook('agentStop', 'works'));
  await until('locked again', locked);

  fs.writeFileSync(at('agent/ask/open'), 'open');
  await until('open', () => gate('state.txt') === 'open');
  await until('the status bar says open', () => bar.text.includes('Data open · Internet off · Model off'));
  assert.equal(settings['chat.agent.sandbox.network.allowNetwork'], false);
  assert.ok(canRead() && paths().readwritePaths.includes(at('agent/results')) && !paths().deniedPaths.includes(at('agent/data')));

  // Someone clicks "Enable Local Network Access" meanwhile
  settings['chat.agent.sandbox.network.allowLocalNetwork'] = settings['chat.agent.sandbox.network.allowNetwork'] = true;
  await until('internet off again', () => !settings['chat.agent.sandbox.network.allowNetwork'] && !settings['chat.agent.sandbox.network.allowLocalNetwork']);
  history.length = 0;

  chat('data', event('user.message') + hook('subagentStart', 'data') + hook('agentStop', 'sub') + hook('subagentStop', 'data'));
  fs.writeFileSync(at('agent/ask/customers.csv'), 'x'); fs.writeFileSync(at('agent/temp/customers.csv'), 'x'); fs.mkdirSync(at('agent/temp/deep/er'), { recursive: true });
  fs.writeFileSync(at('windows-temp/123-copilot-tool-output-9-a.txt'), 'x'); fs.writeFileSync(at('windows-temp/other.tmp'), 'x');
  await new Promise(done => setTimeout(done, 5000));
  assert.equal(gate('state.txt'), 'open', 'does not close while the agent works');
  const shell = text => event('tool.execution_complete', `"result":{"content":"${text}","structuredContent":{"shellId":"7"}}`);
  chat('data', shell('<command with shellId: 7 is still running after 120 seconds.') + hook('agentStop', 'data'));
  await new Promise(done => setTimeout(done, 5000));
  assert.equal(gate('state.txt'), 'open', 'does not close while a command runs');
  chat('data', event('system.notification', '"kind":{"type":"shell_completed","shellId":"7"}'));
  await until('closed', () => gate('state.txt') === 'closed');
  assert.deepEqual([...fs.readdirSync(at('agent/temp')), ...fs.readdirSync(at('agent/ask'))], []);
  assert.deepEqual(fs.readdirSync(at('windows-temp')), ['other.tmp'], 'files of other programs stay');
  assert.deepEqual(gate('locked.txt').split('\n'), ['data', 'sub'], 'only the chat that was used is locked, with its subagent');
  assert.equal(settings['chat.agent.sandbox.network.allowNetwork'], true);
  assert.ok(!canRead());
  assert.ok(!history.some(moment => moment.internet && moment.data));

  chat('data', event('user.message') + hook('agentStop', 'data'));
  await until('a message about the locked chat', () => told.length === 1 && told[0].includes('has no internet here'));

  // A copy of the locked chat, under another name
  chat('copy', fs.readFileSync(at('copilot/session-state/data/events.jsonl'), 'utf8'));
  await until('the copy is locked', () => gate('locked.txt').includes('copy'));
  assert.ok(!gate('locked.txt').includes('before'));

  // A second opening. A command from the first one that never ended does not keep the folder open, and nor does an error
  fs.writeFileSync(at('agent/ask/open'), 'open');
  await until('open again', () => gate('state.txt') === 'open');
  const early = new Date(Number(gate('opened.txt')) - 60000).toISOString();
  chat('second', event('user.message') + event('tool.execution_complete', '"result":{"content":"<command with shellId: 9 is still running","structuredContent":{"shellId":"9"}}', early) + event('session.error'));
  const work = at('agent/temp/work'); fs.mkdirSync(work);
  const holder = require('child_process').spawn('cmd', ['/c', 'ping -n 60 127.0.0.1 >nul'], { cwd: work });  // Windows cannot delete a folder in use
  await new Promise(done => setTimeout(done, 500));
  await until('deleting', () => gate('state.txt') === 'deleting', 20000);
  chat('later', event('user.message') + hook('agentStop', 'later'));
  await new Promise(done => setTimeout(done, 5000));
  assert.ok(gate('state.txt') === 'deleting' && !settings['chat.agent.sandbox.network.allowNetwork'], 'no internet before everything is deleted');
  require('child_process').execSync(`taskkill /pid ${holder.pid} /t /f`, { stdio: 'ignore' });
  await until('closed after deleting', () => gate('state.txt') === 'closed');
  assert.ok(gate('locked.txt').includes('second') && !gate('locked.txt').includes('later'), 'a chat from after the closing is not locked');

  // Some sites are allowed with data
  context.subscriptions.splice(0).forEach(item => item.dispose());
  await new Promise(done => setTimeout(done, 1500));
  delete settings['chat.defaultConfiguration'];
  configure({ internetWithData: 'limited', sitesWithData: ['docs.python.org'] });
  delete require.cache[require.resolve(at('extension/main.js'))];
  history.length = 0;
  await require(at('extension/main.js')).activate(context);
  await until('ready again', () => settings['chat.defaultConfiguration']);
  assert.deepEqual(settings['chat.agent.sandbox.network.allowedDomains'], ['pypi.org']);
  fs.writeFileSync(at('agent/ask/open'), 'open');
  await until('open with sites', () => gate('state.txt') === 'open');
  assert.ok(canRead() && settings['chat.agent.sandbox.network.allowNetwork']);
  assert.deepEqual(settings['chat.agent.sandbox.network.allowedDomains'], ['docs.python.org']);
  await until('closed again', () => gate('state.txt') === 'closed');
  assert.ok(!canRead() && settings['chat.agent.sandbox.network.allowNetwork']);
  assert.deepEqual(settings['chat.agent.sandbox.network.allowedDomains'], ['pypi.org']);
  assert.ok(!history.some(moment => moment.internet && moment.data && String(moment.sites) !== 'docs.python.org'), 'the other sites are never open with the data');
});

test.after(() => context.subscriptions.forEach(item => item.dispose()));
test.after(() => fs.rmSync(root, { recursive: true, force: true }));
