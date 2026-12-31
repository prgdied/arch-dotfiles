// For the note with `cssclasses: home`, and no network:
//  - foldable boxes stay open or closed the way you left them (per device)
//  - group boxes show ROWS topics, with a button for the rest
//  - the ... menu of a group box: rename, new, remove; the + under the boxes: new. A group is a folder <Name> with a page <Name>.md, topic pages in
//    <Name>/Topics, `category: <Name>` in its notes, a box on Home and a color in the graph.
const { Plugin, Menu, Modal, Notice, Setting, TFile, TFolder, setIcon } = require("obsidian");

const ROWS = 10;             // home.css has the matching height
const KEY = "remember-folds";
const GROUPS = '.callout[data-callout="home-cards"] > .callout-content > .callout';
const COLORS = [[245, 165, 36], [229, 101, 155], [45, 212, 191], [96, 165, 250], [163, 190, 90], [180, 142, 230]];      // box1 to box6 in home.css
const OWN = ["life", "work", "computers"];      // other names for box1 to box3
const NAME = /^[\p{L}\p{N}][\p{L}\p{N} &_-]*$/u;

// a group's name in Home and topic pages, in plain text and inside obsidian:// links
function swap(text, from, to) {
    const e = encodeURIComponent;
    for (const [a, b] of [["[[", "]]"], ['"', '"'], ['"', "/"], ["category: ", "\n"], ["name: ", "\n"]]) {
        text = text.replaceAll(a + from + b, () => a + to + b);
        text = text.replaceAll(e(a + from + b), () => e(a + to + b));
    }
    return text.replaceAll("file=" + e(from + "/"), () => "file=" + e(to + "/"));
}

// [start, end) of a group's part in Home: from its ">> [!...] [[Name]]" line to the last ">>" line
function findBox(lines, name) {
    const start = lines.findIndex((l) => /^>> \[![^\]]+\]/.test(l) && l.includes(`[[${name}]]`));
    if (start < 0) return null;
    let end = start + 1;
    while (end < lines.length && lines[end].startsWith(">>") && !/^>> \[!/.test(lines[end])) end++;
    return [start, end];
}

class Ask extends Modal {
    constructor(app, title, value, button, done) {
        super(app);
        this.setTitle(title);
        let text = value;
        const ok = async () => { if (await done(text.trim())) this.close(); };
        new Setting(this.contentEl).setName("Name").addText((t) => {
            t.setValue(value).onChange((v) => (text = v));
            t.inputEl.addEventListener("keydown", (e) => { if (e.key === "Enter" && !e.isComposing) { e.preventDefault(); ok(); } });
            window.setTimeout(() => t.inputEl.select(), 20);
        });
        new Setting(this.contentEl).addButton((b) => b.setButtonText(button).setCta().onClick(ok));
    }
}

module.exports = class HomeBoxes extends Plugin {
    onload() {
        this.boxes = new Set();
        this.registerMarkdownPostProcessor((el, ctx) => {
            if (![ctx.frontmatter?.cssclasses ?? []].flat().includes("home")) return;
            for (const box of el.querySelectorAll(".callout.is-collapsible")) this.fold(box, ctx.sourcePath);
            const groups = el.querySelectorAll(GROUPS);
            for (const box of groups) this.group(box, ctx.sourcePath);
            const like = groups[groups.length - 1]?.querySelector(":scope > .callout-title a.internal-link")?.getAttribute("data-href");
            if (!like) return;
            const add = groups[0].parentElement.createEl("button", { cls: "home-add", attr: { "aria-label": "New group" } });
            setIcon(add, "plus");
            add.addEventListener("click", () => this.askNew(ctx.sourcePath, like));
        }, 1000);
        const update = () => {
            for (const b of this.boxes) {
                if (b.seen && !b.box.isConnected) this.boxes.delete(b);
                else b.update();
            }
        };
        this.app.workspace.onLayoutReady(() => {
            for (const e of ["create", "delete", "rename"]) this.registerEvent(this.app.vault.on(e, update));
            update();
        });
    }

    saved(id) { return (this.app.loadLocalStorage(KEY) ?? {})[id]; }
    save(id, value) { this.app.saveLocalStorage(KEY, { ...this.app.loadLocalStorage(KEY), [id]: value }); }

    fold(box, path) {
        const title = box.querySelector(":scope > .callout-title");
        const id = path + "|" + title.innerText.trim();
        const closed = () => box.hasClass("is-collapsed");
        const saved = this.saved(id);
        // Obsidian's own click: it keeps track of open / closed itself, changing only the looks would confuse it
        if (saved !== undefined && saved !== closed()) title.click();
        title.addEventListener("click", () => window.setTimeout(() => this.save(id, closed()), 50));
    }

    group(box, home) {
        const link = box.querySelector(":scope > .callout-title a.internal-link");
        const name = link?.getAttribute("data-href");
        if (!name) return;
        const dots = link.parentElement.createEl("a", { cls: "home-menu", attr: { "aria-label": "Group menu" } });
        setIcon(dots, "more-horizontal");
        dots.addEventListener("click", (e) => {
            e.preventDefault();
            e.stopPropagation();
            const menu = new Menu()
                .addItem((i) => i.setTitle("Rename group…").setIcon("pencil").onClick(() => this.askRename(home, name)))
                .addItem((i) => i.setTitle("New group…").setIcon("plus").onClick(() => this.askNew(home, name)));
            if (box.parentElement.querySelectorAll(":scope > .callout").length > 1)      // the last box holds the only menu
                menu.addSeparator().addItem((i) => i.setTitle("Remove box from Home").setIcon("x").onClick(() => this.remove(home, name)));
            menu.showAtMouseEvent(e);
        });

        const id = home + "|all|" + name;
        const content = box.querySelector(":scope > .callout-content");
        const more = (content?.querySelector(":scope > p:last-child") ?? content)?.createEl("a", { cls: "home-more" });
        if (!more) return;
        const entry = { box, seen: false, update: () => {
            const n = this.app.vault.getFolderByPath(name + "/Topics")?.children.filter((f) => f.extension === "md").length ?? 0;
            const all = this.saved(id) === true;
            entry.seen ||= box.isConnected;
            box.toggleClass("is-short", !all || n <= ROWS);
            more.setText(n <= ROWS ? "" : all ? "Show less" : `Show all ${n}`);
        } };
        more.addEventListener("click", (e) => { e.preventDefault(); this.save(id, this.saved(id) !== true); entry.update(); });
        this.boxes.add(entry);
        entry.update();
    }

    usable(name) {
        const problem = !NAME.test(name) ? "Use letters, numbers, spaces, - _ and & only."
            : this.app.metadataCache.getFirstLinkpathDest(name, "") || this.app.vault.getFolderByPath(name)
                ? "That name is already used by a note or folder." : null;
        if (problem) new Notice(problem);
        return !problem;
    }

    async editHome(path, change) {
        const f = this.app.vault.getAbstractFileByPath(path);
        if (f instanceof TFile) await this.app.vault.process(f, (t) => { const lines = t.split("\n"); change(lines); return lines.join("\n"); });
    }

    // the graph's color groups; not part of Obsidian's documented plugin functions, so without them there is just no color
    graph(change) {
        const g = this.app.internalPlugins?.getPluginById?.("graph")?.instance;
        if (!g?.options || !g.saveOptions) return;
        g.options.colorGroups = change(g.options.colorGroups ?? []);
        g.saveOptions();
    }

    askRename(home, from) {
        new Ask(this.app, `Rename ${from}`, from, "Rename", async (to) => {
            if (to === from) return true;
            if (!this.usable(to)) return false;
            await this.rename(home, from, to);
            return true;
        }).open();
    }

    async rename(home, from, to) {
        const { vault, fileManager, metadataCache } = this.app;
        const folder = vault.getFolderByPath(from);
        const page = vault.getFileByPath(`${from}/${from}.md`);
        const notes = [];
        const walk = (d) => { for (const c of d.children) c instanceof TFolder ? walk(c) : c.extension === "md" && notes.push(c); };
        if (folder) walk(folder);
        for (const f of notes) {
            if (f === page || f.parent.path === from + "/Topics") await vault.process(f, (t) => swap(t, from, to));
            else if (metadataCache.getFileCache(f)?.frontmatter?.category === from)
                await vault.process(f, (t) => t.replace(/^---\r?\n[\s\S]*?\r?\n---/, (head) =>
                    head.replace(/^category:[^\r\n]*/m, () => "category: " + to).replaceAll(`[[${from}]]`, () => `[[${to}]]`)));
        }
        await this.editHome(home, (lines) => {
            const at = findBox(lines, from);
            if (at) lines.splice(at[0], at[1] - at[0], ...swap(lines.slice(...at).join("\n") + "\n", from, to).slice(0, -1).split("\n"));
        });
        this.save(`${home}|all|${to}`, this.saved(`${home}|all|${from}`));
        if (page) await fileManager.renameFile(page, `${from}/${to}.md`);
        if (folder) await fileManager.renameFile(folder, to);
        this.graph((groups) => groups.map((g) => ({ ...g, query: g.query.replaceAll(`path:"${from}"`, () => `path:"${to}"`).replaceAll(`path:"${from}/`, () => `path:"${to}/`) })));
        new Notice(`${from} is now ${to}`);
    }

    askNew(home, like) {
        new Ask(this.app, "New group", "", "Create", async (name) => {
            if (!this.usable(name)) return false;
            const { vault } = this.app;
            const page = vault.getFileByPath(`${like}/${like}.md`);
            const text = page ? swap(await vault.read(page), like, name).replace(/^Topics: .*\n/m, "") : "";
            await vault.createFolder(name);
            await vault.createFolder(name + "/Topics");
            await vault.create(`${name}/${name}.md`, text);
            let color = 0;
            await this.editHome(home, (lines) => {
                const at = findBox(lines, like);
                if (!at) return;
                const used = lines.map((l) => /^>> \[!([^\]]+)\]/.exec(l)?.[1]).filter((s) => s && !s.startsWith("home-"));
                color = COLORS.findIndex((_, i) => !used.includes(`box${i + 1}`) && !used.includes(OWN[i]));
                if (color < 0) color = used.length % COLORS.length;
                const copy = swap(lines.slice(...at).join("\n") + "\n", like, name).slice(0, -1).replace(/^>> \[![^\]]+\]/, `>> [!box${color + 1}]`);
                let end = at[1];      // behind the last box
                for (let i = at[1]; i < lines.length && lines[i].startsWith(">"); i++) if (lines[i].startsWith(">>")) end = i + 1;
                lines.splice(end, 0, ">", ...copy.split("\n"));
            });
            const [r, g, b] = COLORS[color];
            this.graph((groups) => [...groups, { query: `path:"${name}"`, color: { a: 1, rgb: r * 65536 + g * 256 + b } }]);
            return true;
        }).open();
    }

    async remove(home, name) {
        await this.editHome(home, (lines) => {
            const at = findBox(lines, name);
            if (!at) return;
            const [a, b] = at;
            if (lines[b] === ">") lines.splice(a, b - a + 1);
            else if (lines[a - 1] === ">") lines.splice(a - 1, b - a + 1);
            else lines.splice(a, b - a);
        });
        new Notice(`${name} is off the Home page. Its folder and notes are still there.`);
    }
};
