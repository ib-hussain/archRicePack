// Gio.Settings.new() aborts the process when a schema is missing. Look it up
// first because Ubuntu Dock is optional and is usually absent on Arch.
export function optionalSettings(Gio, schemaId, keys) {
    const source = Gio.SettingsSchemaSource.get_default();
    const schema = source?.lookup(schemaId, true);
    if (!schema || !schema.get_path() || keys.some(key => !schema.has_key(key)))
        return null;
    return Gio.Settings.new_full(schema, null, null);
}
