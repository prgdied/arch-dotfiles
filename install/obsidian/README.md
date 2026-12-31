# Starter vault for Obsidian

Installed to `~/Documents/Notes` with the *office* apps, unless notes are there already. The rofi notes menu uses the same folder.

- `vault/`: a Home page, three placeholder groups with topics (rename them with the **⋯** menu of a box on Home), and lists whose **+** makes a note that is already filed under that topic.
- Plugins, unchanged from their releases, each with its license next to it: [Omnisearch](https://github.com/scambier/obsidian-omnisearch)
  (GPL-3.0, search that forgives typos) and [Homepage](https://github.com/mirnovov/obsidian-homepage) (MIT, opens Home at the start).
- *Home boxes* is our own (`vault/.obsidian/plugins/home-boxes/main.js`, no network): long lists on Home get a *Show all* button, closed boxes
  stay closed, and the **⋯** menu renames, adds and removes groups.
- Obsidian asks once whether to trust the vault. "Trust author and enable plugins" turns them on; the notes, topics and lists work without.
- Other groups or topics to start with: edit `topics.toml`, delete the old group folders and `vault/Home.md`, run `update.sh`.
- Newer plugins: Obsidian updates them itself (Settings > Community plugins). For new installs: `update.sh --latest`.
