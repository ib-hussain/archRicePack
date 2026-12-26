// Regenerate the packaged artwork from the same XFWM files the desktop uses.
const fs = require('node:fs');
const path = require('node:path');
const source = path.resolve(__dirname, '../../../home-dir/.local/share/themes/MacTahoe-Dark-blue-hdpi/xfwm4');
const dest = path.join(__dirname, 'xfwm4');
fs.mkdirSync(dest, { recursive: true });
for (const name of ['hide', 'maximize', 'maximize-toggled', 'close']) {
    for (const state of ['prelight', 'pressed']) {
        const file = name + '-' + state + '.png';
        fs.copyFileSync(path.join(source, file), path.join(dest, file));
    }
}
