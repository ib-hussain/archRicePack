import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';

// Load the extension's ES module without requiring a project-wide package type.
const source = await readFile(new URL('../configs/extensions/arch-style-dock@ib-hussain/lib/optionalSettings.js', import.meta.url));
const {optionalSettings} = await import(`data:text/javascript;base64,${source.toString('base64')}`);
let constructions = 0;
const gio = schema => ({
    SettingsSchemaSource: {get_default: () => ({lookup: () => schema})},
    Settings: {new_full: () => { constructions++; return 'settings'; }},
});

assert.equal(optionalSettings(gio(null), 'test.schema', ['key']), null);
assert.equal(optionalSettings(gio({get_path: () => null}), 'test.schema', ['key']), null);
assert.equal(optionalSettings(gio({get_path: () => '/test/', has_key: () => false}), 'test.schema', ['key']), null);
assert.equal(constructions, 0);
assert.equal(optionalSettings(gio({get_path: () => '/test/', has_key: () => true}), 'test.schema', ['key']), 'settings');
assert.equal(constructions, 1);
console.log('Optional settings schema tests passed.');
