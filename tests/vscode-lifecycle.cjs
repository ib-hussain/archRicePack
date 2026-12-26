// Exercise the UI extension's process decisions without launching a desktop.
const assert = require('node:assert/strict');
const { EventEmitter } = require('node:events');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const dir = path.resolve(process.argv[2] || path.join(__dirname, '../configs/vscode/window-controls'));
const theme = 'mactahoe-window-controls';

function exercise(platform) {
    const cfg = { 'window.titleBarStyle': 'custom', 'window.controlsStyle': 'custom',
        'workbench.productIconTheme': theme };
    const state = { focused: true };
    let focus, change, restart, onIdle;
    const processes = [];
    const vscode = {
        window: {
            state, createOutputChannel: () => ({ append() {}, appendLine() {} }),
            onDidChangeWindowState: cb => { focus = cb; }
        },
        workspace: {
            getConfiguration: () => ({ get: (key, def) => cfg[key] ?? def }),
            onDidChangeConfiguration: cb => { change = key => cb({ affectsConfiguration: k => key.startsWith(k) }); }
        },
        commands: { registerCommand: (_, cb) => { restart = cb; } }
    };
    function spawn(command, args, options) {
        assert.equal(options.windowsHide, true);
        assert.equal(options.shell, false);
        assert.equal(command, platform === 'win32' ? 'python.exe' : '/usr/bin/python3');
        assert(args.includes('--managed'));
        assert(args.includes(path.join(dir, 'hover.py')));
        const proc = new EventEmitter();
        proc.stdout = proc.stderr = { setEncoding() {}, on() {} };
        proc.args = args;
        proc.stdin = { on() {}, write(data) { proc.state = data; }, end() { proc.state = 'closed'; } };
        processes.push(proc);
        return proc;
    }
    const module = { exports: {} };
    vm.runInNewContext(fs.readFileSync(path.join(dir, 'extension.js'), 'utf8'), {
        module, __dirname: dir, process: { platform, env: { XDG_SESSION_TYPE: 'x11' } },
        clearTimeout() {}, setTimeout(cb, ms) { if (ms === 30000) onIdle = cb; return { unref() {} }; },
        require: name => ({ 'node:path': path, 'node:child_process': { spawn }, vscode })[name]
    });
    const subscriptions = [];
    module.exports.activate({ subscriptions });
    assert.equal(processes.length, 1);
    assert.equal(processes[0].args.slice(-2).join(' '), '--fixed 1');
    state.focused = false;
    focus();
    assert.equal(processes[0].state, '0');
    state.focused = true;
    focus();
    assert.equal(processes[0].state, '1');
    assert.equal(processes.length, 1);
    cfg['workbench.productIconTheme'] = 'Default';
    change('workbench.productIconTheme');
    assert.equal(processes[0].state, 'closed');
    assert.equal(processes.length, 1);
    cfg['workbench.productIconTheme'] = theme;
    change('workbench.productIconTheme');
    assert.equal(processes.length, 2);
    state.focused = false;
    focus();
    onIdle();
    assert.equal(processes[1].state, 'closed');
    state.focused = true;
    focus();
    restart();
    assert.equal(processes.length, 4);
    assert.equal(processes[2].state, 'closed');
    cfg['mactahoe.hoverMode'] = 'off';
    change('mactahoe.hoverMode');
    assert.equal(processes[3].state, 'closed');
    assert.equal(processes.length, 4);
    cfg['mactahoe.hoverMode'] = 'automatic';
    change('mactahoe.hoverMode');
    assert(!processes[4].args.includes('--fixed'));
    subscriptions.forEach(item => item?.dispose?.());
    assert.equal(processes[4].state, 'closed');
    console.log(platform, 'focus, resume, theme, idle, restart, opt-out and disposal passed');
}
exercise('win32');
exercise('linux');
