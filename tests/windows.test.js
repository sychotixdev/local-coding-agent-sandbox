// Tests gate/extension/main.js in several VS Code windows. Each window is a program with a made-up VS Code. Run: node --test tests/windows.test.js
const assert = require('node:assert'), fs = require('fs'), os = require('os'), path = require('path'), { spawn } = require('child_process');

if (process.env.GATE_WINDOW) {  // one window: its settings are in a file that all windows share
  const root = process.env.GATE_WINDOW, file = path.join(root, 'settings.json'), Module = require('module'), load = Module._load;
  const settings = () => JSON.parse(fs.readFileSync(file, 'utf8'));
  const vscode = {
    ConfigurationTarget: { Global: 1 }, StatusBarAlignment: { Right: 2 }, commands: { registerCommand: () => ({ dispose() { } }) },
    window: { state: { focused: false }, createStatusBarItem: () => ({ show() { }, dispose() { } }), showWarningMessage: async (text, options, button) => { fs.appendFileSync(path.join(root, 'said.txt'), text + '\n'); return button; } },
    workspace: {
      workspaceFolders: [{ uri: { fsPath: process.env.GATE_FOLDER } }],
      getConfiguration: () => ({ inspect: key => ({ globalValue: settings()[key] }), update: async (key, value) => fs.writeFileSync(file, JSON.stringify({ ...settings(), [key]: value })) }),
    },
  };
  Module._load = (name, ...rest) => name === 'vscode' ? vscode : load(name, ...rest);
  require(path.join(root, 'extension/main.js')).activate({ subscriptions: [], globalStorageUri: { fsPath: path.join(root, 'store') } });
} else {
  const test = require('node:test');
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'gate-windows-')), at = name => path.join(root, name);
  for (const name of ['agent/gate', 'agent/ask', 'agent/temp', 'agent/data', 'agent/results', 'windows-temp', 'copilot/session-state', 'extension', 'Projects/one/.git', 'other']) fs.mkdirSync(at(name), { recursive: true });
  fs.copyFileSync(path.join(__dirname, '../gate/extension/main.js'), at('extension/main.js'));
  // PROJECTS is typed with other capitals than the folder has
  fs.writeFileSync(at('extension/config.json'), JSON.stringify({ agent: at('agent'), projects: at('projects'), internet: 'on', sites: [], internetWithData: 'off', sitesWithData: [], programs: [], port: 9, closeMinutes: 10, model: 'm' }));
  fs.writeFileSync(at('settings.json'), '{}');
  for (const [name, text] of [['state', 'closed'], ['locked', ''], ['periods', '']]) fs.writeFileSync(at(`agent/gate/${name}.txt`), text);
  const running = new Set();
  const start = folder => { const one = spawn(process.execPath, [__filename], { stdio: 'inherit', env: { ...process.env, NODE_TEST_CONTEXT: '', GATE_WINDOW: root, GATE_FOLDER: at(folder), COPILOT_HOME: at('copilot'), TEMP: at('windows-temp'), TMP: at('windows-temp') } }); running.add(one); return one; };
  const stop = one => new Promise(done => { running.delete(one); one.on('exit', done); one.kill(); });
  const read = name => { try { return fs.readFileSync(at(name), 'utf8'); } catch { return ''; } };
  const state = () => read('agent/gate/state.txt').trim();
  const locked = () => { try { return JSON.parse(read('settings.json'))['chat.agent.sandbox.fileSystem.userConfiguredPaths'].readonlyPaths.map(item => item.toLowerCase()); } catch { return []; } };
  const wait = ms => new Promise(done => setTimeout(done, ms));
  const until = async (what, check) => { const end = Date.now() + 25000; while (!check()) { if (Date.now() > end) assert.fail(`did not happen: ${what}. ${read('agent/gate/log.txt')}`); await wait(100); } };

  test('several windows', async () => {
    const first = start('Projects/one');
    await until('the first window leads', () => locked().length && !fs.existsSync(at('agent/gate/start.txt')));
    const second = start('other');
    await until('the folder of the second window is locked', () => locked().includes(at('other/.vscode').toLowerCase()));
    assert.ok(fs.existsSync(at('other/.vscode')), 'also without Git');

    fs.mkdirSync(at('other/.git'));
    await until('a warning about a new .git', () => read('said.txt').includes('now has a .git folder'));

    // A folder is unlocked, whatever its capitals and wherever it is
    for (const [id, project] of [['a', 'projects/one'], ['b', 'other']]) {
      fs.writeFileSync(at('agent/ask/unlock.json'), JSON.stringify({ id, project: at(project), name: '.vscode' }));
      await until(`answer ${id}`, () => read('agent/gate/unlock-answer.txt') === `${id} yes`);
      await until(`${project} is unlocked`, () => !locked().includes(at(`${project}/.vscode`).toLowerCase()));
      assert.ok(locked().includes(at(`${project}/.git`).toLowerCase()), `${project} is unlocked`);
    }
    assert.equal(read('said.txt').split('The agent asks').length - 1, 2, 'one window asks');

    fs.writeFileSync(at('agent/ask/open'), 'open');
    await until('open', () => state() === 'open');
    await stop(first);  // the window that leads
    await wait(6000);
    assert.equal(state(), 'open', 'closing one window does not close the data folder');
    fs.writeFileSync(at('agent/ask/close'), 'close');
    await until('the other window leads', () => state() === 'closed');

    fs.writeFileSync(at('agent/ask/open'), 'open');
    await until('open again', () => state() === 'open');
    await stop(second);
    const third = start('other');
    await until('closed, because VS Code was closed', () => state() === 'closed');
    await stop(third);
  });
  test.after(() => { running.forEach(one => one.kill()); });
  test.after(async () => { await wait(500); fs.rmSync(root, { recursive: true, force: true, maxRetries: 5 }); });
}
