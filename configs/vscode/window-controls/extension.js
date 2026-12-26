'use strict';
const path = require('node:path');
const { spawn } = require('node:child_process');
const vscode = require('vscode');

const theme = 'mactahoe-window-controls';
const settings = ['workbench.productIconTheme', 'window.titleBarStyle', 'window.controlsStyle', 'mactahoe'];

function activate(context) {
    const output = vscode.window.createOutputChannel('MacTahoe Window Controls');
    let child, idle, failed = false, disposed = false;

    function stop() {
        clearTimeout(idle);
        if (!child) return;
        const old = child;
        child = undefined;
        // The pipe also closes automatically if the extension host crashes.
        old.stdin.end();
        const timeout = setTimeout(() => {
            if (old.exitCode === null && !old.signalCode) old.kill();
        }, 2000);
        timeout.unref();
        old.once('close', () => clearTimeout(timeout));
    }

    function fail(reason) {
        failed = true;
        output.appendLine(reason);
        const help = process.platform === 'win32'
            ? 'Use the Python installation with PySide6-Essentials.'
            : 'On Arch, install pyside6 and python-xlib.';
        vscode.window.showWarningMessage('MacTahoe hover could not start. ' + help, 'Show Output')
            .then(choice => { if (choice === 'Show Output' && !disposed) output.show(); });
    }

    function reconcile() {
        clearTimeout(idle);
        const cfg = vscode.workspace.getConfiguration();
        const mode = cfg.get('mactahoe.hoverMode', 'fixed');
        if (disposed || failed || mode === 'off' ||
            cfg.get('workbench.productIconTheme') !== theme ||
            cfg.get('window.titleBarStyle') !== 'custom' ||
            cfg.get('window.controlsStyle', 'custom') !== 'custom' ||
            !(process.platform === 'win32' ||
              (process.platform === 'linux' && process.env.XDG_SESSION_TYPE === 'x11'))) {
            stop();
            return;
        }
        // Each window has its own extension host. Only the focused window draws.
        if (!vscode.window.state.focused) {
            if (child) {
                child.stdin.write('0');
                idle = setTimeout(stop, 30000);
            }
            return;
        }
        if (child) {
            child.stdin.write('1');
            return;
        }

        const override = cfg.get('mactahoe.pythonPath', '');
        if (override && !path.isAbsolute(override)) {
            return fail('Set mactahoe.pythonPath to an absolute Python executable path.');
        }
        const python = override || (process.platform === 'win32' ? 'python.exe' : '/usr/bin/python3');
        const args = ['-E', '-u', path.join(__dirname, 'hover.py'), '--managed'];
        if (mode === 'fixed') args.push('--fixed', String(cfg.get('mactahoe.scale', 1)));
        const proc = spawn(python, args, {
            cwd: __dirname, windowsHide: true, shell: false, stdio: ['pipe', 'pipe', 'pipe']
        });
        child = proc;
        proc.stdin.on('error', () => {}); // A helper that already exited can close the pipe first.
        for (const stream of [proc.stdout, proc.stderr]) {
            stream.setEncoding('utf8');
            stream.on('data', text => { if (!disposed) output.append(text); });
        }
        proc.on('error', error => { if (!disposed) output.appendLine(error.message); });
        proc.once('close', code => {
            if (proc !== child) return;
            child = undefined;
            fail('Helper exited (' + code + '). Check mactahoe.pythonPath and run MacTahoe: Restart Hover.');
        });
    }

    function restart() {
        stop();
        failed = false;
        reconcile();
    }

    context.subscriptions.push(
        output,
        vscode.commands.registerCommand('mactahoe.restartHover', restart),
        vscode.window.onDidChangeWindowState(reconcile),
        vscode.workspace.onDidChangeConfiguration(event => {
            if (settings.some(name => event.affectsConfiguration(name))) restart();
        }),
        { dispose() { disposed = true; stop(); } }
    );
    reconcile();
}

module.exports = { activate };
