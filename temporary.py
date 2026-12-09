from pathlib import Path
import shutil

path = Path.home() / ".local/share/gnome-shell/extensions/arch-style-dock@ib-hussain/lib/dock.js"

old = '''        try {
            this.ubuntuSettings = Gio.Settings.new(UBUNTU_SETTINGS);
        }
        catch {
            // Allow installation on systems without Ubuntu Dock and use its stock defaults.
            this.ubuntuSettings = null;
        }'''

new = '''        const source = Gio.SettingsSchemaSource.get_default();
        const schema = source?.lookup(UBUNTU_SETTINGS, true);
        const keys = ["pressure-threshold", "require-pressure-to-show",
            "show-delay", "hide-delay", "animation-time"];
        this.ubuntuSettings = schema && schema.get_path() &&
            keys.every(key => schema.has_key(key))
            ? Gio.Settings.new_full(schema, null, null)
            : null;'''

text = path.read_text()
if old not in text:
    raise SystemExit("The expected code was not found; no changes were made.")

shutil.copy2(path, str(path) + ".before-schema-fix")
path.write_text(text.replace(old, new, 1))
print("Dock startup patched; original saved alongside dock.js.")
