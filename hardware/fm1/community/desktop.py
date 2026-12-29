# SPDX-License-Identifier: AGPL-3.0-or-later
"""Tk desktop for the local Symbiosis FM-1 source manager."""
import queue
import subprocess
import sys
import threading
import tkinter as tk
from tkinter import filedialog, messagebox, ttk
import webbrowser

import manager as lib

BASE = "#0d121d"
FACE = "#151e2e"
FIELD = "#202d42"
TEXT = "#eef3fc"
DIM = "#acc0d6"
TEAL = "#41dfc3"
GOLD = "#ffb85c"


class Window:
    def __init__(self, root, kit, library):
        self.root, self.kit, self.library = root, kit, library
        self.items, self.paths, self.built = {}, {}, {}
        self.current = self.server = None
        self.busy = False
        self.results = queue.Queue()
        self.actions = []
        root.title("Symbiosis  /  FM-1 Studio")
        root.geometry("940x620")
        root.minsize(880, 585)
        root.configure(background=BASE)
        root.protocol("WM_DELETE_WINDOW", self.close)
        root.columnconfigure(1, weight=1)
        root.rowconfigure(1, weight=1)
        self.theme()
        bar = ttk.Frame(root, padding=(19, 16))
        bar.grid(row=0, column=0, columnspan=2, sticky="ew")
        ttk.Label(bar, text="SYMBIOSIS", style="Brand.TLabel").pack(side="left")
        ttk.Label(bar, text="   /   FM-1 STUDIO", style="Head.TLabel").pack(side="left")
        self.button(bar, "Add source folder…", self.choose).pack(side="right")
        self.button(bar, "Library", lambda: self.reveal(self.library)).pack(side="right", padx=9)

        left = ttk.Frame(root, padding=(15, 13), style="Panel.TFrame")
        left.grid(row=1, column=0, sticky="nsew", padx=(16, 7))
        ttk.Label(left, text="INSTRUMENTS", style="Small.TLabel").pack(anchor="w", pady=(0, 9))
        holder = ttk.Frame(left)
        holder.pack(fill="both", expand=True)
        scrollbar = ttk.Scrollbar(holder)
        scrollbar.pack(side="right", fill="y")
        self.tree = ttk.Treeview(holder, columns=("name", "origin"), show="headings",
                                 selectmode="browse", yscrollcommand=scrollbar.set, height=10)
        self.tree.column("name", width=165, stretch=False)
        self.tree.column("origin", width=78, anchor="center", stretch=False)
        self.tree.heading("name", text="Sound")
        self.tree.heading("origin", text="Source")
        self.tree.pack(fill="both", expand=True)
        scrollbar.configure(command=self.tree.yview)
        self.tree.bind("<<TreeviewSelect>>", self.selected)
        tools = ttk.Frame(left, style="Panel.TFrame")
        tools.pack(fill="x", pady=(12, 0))
        self.button(tools, "Show source", lambda: self.reveal(self.current.path)).pack(side="left", fill="x", expand=True)
        self.button(tools, "Reload", lambda: self.open_source(self.current.path)).pack(side="right", padx=(6, 0))

        right = ttk.Frame(root, padding=18, style="Panel.TFrame")
        right.grid(row=1, column=1, sticky="nsew", padx=(7, 16))
        self.name = ttk.Label(right, style="Name.TLabel")
        self.name.pack(anchor="w")
        self.info = ttk.Label(right, style="Small.TLabel")
        self.info.pack(anchor="w", pady=(4, 14))
        controls = ttk.Frame(right, style="Panel.TFrame")
        controls.pack(fill="x")
        ttk.Label(controls, text="STARTUP PATCH", style="Small.TLabel").pack(side="left")
        self.voices = tk.StringVar(value="1")
        self.counter = ttk.Combobox(controls, textvariable=self.voices, values=tuple(range(1, 9)),
                                    state="readonly", width=3)
        self.counter.pack(side="right")
        ttk.Label(controls, text="Voices   ", style="Panel.TLabel").pack(side="right")

        self.values, self.labels, self.scales = [], [], []
        groups = ttk.Frame(right, style="Panel.TFrame")
        groups.pack(fill="x", pady=(6, 12))
        for bank, ink in enumerate((TEAL, GOLD)):
            page = ttk.Frame(groups, padding=(10, 9))
            page.pack(side="left", fill="both", expand=True, padx=(0, 5) if not bank else (5, 0))
            ttk.Label(page, text="PAGE " + "AB"[bank], foreground=ink).pack(anchor="w", pady=(0, 6))
            for i in range(4):
                cell = ttk.Frame(page)
                cell.pack(fill="x", pady=3)
                label = ttk.Label(cell, text="K%d" % (i + 1), width=11)
                label.pack(side="left")
                value = tk.IntVar(value=0)
                readout = ttk.Label(cell, textvariable=value, width=4, anchor="e", foreground=ink)
                readout.pack(side="right")
                scale = tk.Scale(cell, variable=value, from_=0, to=127, orient="horizontal",
                                 length=86, width=10, sliderlength=14, bd=0, showvalue=False,
                                 background=ink, troughcolor=FIELD, activebackground=TEXT,
                                 highlightbackground=BASE, highlightcolor=ink, highlightthickness=1)
                scale.pack(side="left", fill="x", expand=True)
                self.labels.append(label)
                self.values.append(value)
                self.scales.append(scale)
        edit = ttk.Frame(right, style="Panel.TFrame")
        edit.pack(fill="x")
        self.button(edit, "Reset", self.load_values).pack(side="left")
        self.button(edit, "Save version", lambda: self.action("snapshot")).pack(side="left", padx=7)
        self.button(edit, "Preview", lambda: self.action("preview"), True).pack(side="right")
        self.stop = self.button(edit, "Stop", self.stop_preview)
        self.stop.pack(side="right", padx=7)
        self.stop.state(["disabled"])
        ttk.Label(right, text="Edits create a new version before preview or build.", style="Small.TLabel").pack(anchor="w", pady=(8, 13))
        ttk.Label(right, text="LOCAL BUILDS", style="Small.TLabel").pack(anchor="w", pady=(5, 6))
        buttons = ttk.Frame(right, style="Panel.TFrame")
        buttons.pack(fill="x")
        self.open_buttons = {}
        for i, (target, label) in enumerate((("host", "Test host"), ("web", "Build web"), ("rfm1", "Build RemoteFM1"))):
            buttons.columnconfigure(i, weight=1, uniform="build")
            self.button(buttons, label, lambda t=target: self.action(t)).grid(row=0, column=i, sticky="ew", padx=3)
            b = self.button(buttons, "No output", lambda t=target: self.reveal(self.built[t]))
            b.grid(row=1, column=i, sticky="ew", padx=3, pady=(6, 0))
            self.open_buttons[target] = b
        self.status = ttk.Label(root, padding=(18, 12), foreground=DIM, wraplength=812)
        self.status.grid(row=2, column=0, columnspan=2, sticky="ew")

        errors = []
        for origin, path in lib.sources(kit, library):
            try:
                self.insert(lib.Project.read(path), origin)
            except (OSError, ValueError) as e:
                errors.append(str(e))
        first = next((i for i, p in self.items.items() if p.identifier == "symbiosis"), next(iter(self.items), None))
        if first:
            self.select(first)
        else:
            self.enable(False)
            self.actions[0].state(["!disabled"])
        self.status.configure(text=errors[0] if errors else "Select only trusted source exports. Host tests run compiled code locally. No device update is performed.")

    @staticmethod
    def theme():
        style = ttk.Style()
        style.theme_use("clam")
        style.configure(".", background=BASE, foreground=TEXT, font=("Helvetica", 12))
        style.configure("TButton", background=FIELD, padding=(9, 8), borderwidth=0, relief="flat", focuscolor=TEAL)
        style.map("TButton", background=[("active", "#304764")], foreground=[("disabled", "#7d90a7")])
        style.configure("Go.TButton", background=TEAL, foreground=BASE)
        style.map("Go.TButton", background=[("active", "#90f5df")])
        style.configure("Treeview", fieldbackground=BASE, rowheight=33, borderwidth=0)
        style.configure("Treeview.Heading", background=FIELD, foreground=DIM, borderwidth=0, padding=6)
        style.map("Treeview", background=[("selected", TEAL)], foreground=[("selected", BASE)])
        style.configure("TCombobox", fieldbackground=FIELD, arrowcolor=TEXT, background=FIELD)
        style.map("TCombobox", fieldbackground=[("readonly", FIELD)], foreground=[("readonly", TEXT)])
        style.configure("Head.TLabel", font=("Helvetica", 14, "bold"), foreground=DIM)
        style.configure("Brand.TLabel", font=("Helvetica", 14, "bold"), foreground=TEAL)
        style.configure("Panel.TFrame", background=FACE)
        style.configure("Panel.TLabel", background=FACE)
        style.configure("Small.TLabel", background=FACE, foreground=DIM, font=("Helvetica", 11))
        style.configure("Name.TLabel", background=FACE, font=("Helvetica", 21, "bold"))

    def button(self, owner, text, fn, primary=False):
        b = ttk.Button(owner, text=text, command=fn, style="Go.TButton" if primary else "TButton")
        self.actions.append(b)
        return b

    def reveal(self, path):
        if path == self.library:
            path.mkdir(parents=True, exist_ok=True)
        folder = path if path.is_dir() else path.parent
        if sys.platform == "win32":
            import os
            os.startfile(str(folder.resolve()))
        else:
            subprocess.Popen(["open" if sys.platform == "darwin" else "xdg-open", str(folder.resolve())])

    def insert(self, project, origin):
        key = self.paths.get(project.path)
        if not key:
            key = self.tree.insert("", "end", values=(project.title, origin))
        else:
            self.tree.set(key, "name", project.title)
        self.items[key] = project
        self.paths[project.path] = key
        return key

    def choose(self):
        path = filedialog.askdirectory(title="Choose a trusted Symbiosis source export", mustexist=True)
        if path:
            self.open_source(path)

    def open_source(self, path):
        try:
            self.select(self.insert(lib.Project.read(path), "Export"))
        except (OSError, ValueError) as e:
            messagebox.showerror("Cannot open source", str(e))

    def select(self, key):
        self.tree.selection_set(key)
        self.tree.see(key)
        self.selected()

    def selected(self, event=None):
        if self.busy or not self.tree.selection():
            return
        key = self.tree.selection()[0]
        if self.items[key] is self.current:
            return
        self.current = self.items[key]
        self.name.configure(text=self.current.title[:40])
        self.info.configure(text=(self.current.role + "    /    " + self.current.identifier + "    /    " + self.current.path.name)[:80])
        self.load_values()
        self.enable(True)

    def load_values(self):
        self.voices.set(str(self.current.voices))
        for i, (name, value) in enumerate(zip(self.current.labels, self.current.values)):
            self.labels[i].configure(text=name)
            self.values[i].set(value)

    def enable(self, on):
        for widget in self.actions:
            widget.state(["!disabled" if on else "disabled"])
        self.tree.configure(selectmode="browse" if on else "none")
        self.counter.configure(state="readonly" if on else "disabled")
        for scale in self.scales:
            scale.configure(state="normal" if on else "disabled")
        if on:
            self.stop.state(["!disabled" if self.server else "disabled"])
            self.built = lib.products(self.current, self.kit, self.library)
            for target, btn in self.open_buttons.items():
                btn.configure(text="Show output" if target in self.built else "Not built")
                btn.state(["!disabled" if target in self.built else "disabled"])

    def action(self, what):
        if self.busy:
            return
        try:
            p = self.current
            values, voices = [v.get() for v in self.values], int(self.voices.get())
            if what == "snapshot" or values != p.values or voices != p.voices:
                p = lib.snapshot(p, self.library, values, voices)
                self.select(self.insert(p, p.path.name))
            if what == "snapshot":
                self.status.configure(text="Saved " + str(p.path))
                return
            if what == "preview":
                self.stop_preview()
            self.busy = True
            self.enable(False)
            self.status.configure(text="Preparing " + what + " for " + p.title + "…")

            def work():
                try:
                    result = lib.preview(p, self.kit, self.library) if what == "preview" else lib.build(p, self.kit, self.library, what)
                    self.results.put(result)
                except Exception as e:
                    self.results.put(e)
            threading.Thread(target=work, daemon=True).start()
            self.root.after(100, self.poll)
        except (ValueError, OSError) as e:
            messagebox.showerror("Could not save version", str(e))

    def poll(self):
        try:
            result = self.results.get_nowait()
        except queue.Empty:
            self.root.after(100, self.poll)
            return
        self.busy = False
        if isinstance(result, Exception):
            self.status.configure(text="Check the project files and build dependencies.")
            messagebox.showerror("Build failed", str(result))
        elif isinstance(result, tuple):
            self.server, url = result
            threading.Thread(target=self.server.serve_forever, args=(0.05,), daemon=True).start()
            self.status.configure(text="Playing " + self.current.title + " at " + url + "   •   Click Switch on in the browser.")
            webbrowser.open(url)
        else:
            self.status.configure(text=f"Finished {result.parent.name} {result.name} for {self.current.title}. Choose Show output to open the build folder.")
        self.enable(True)

    def stop_preview(self):
        if self.server:
            self.server.shutdown()
            self.server.server_close()
            self.server = None
            self.stop.state(["disabled"])
            self.status.configure(text="Preview stopped.")

    def close(self):
        if self.busy:
            self.status.configure(text="Please let the local build finish before closing.")
            return
        self.stop_preview()
        self.root.destroy()


def run(kit, library):
    try:
        root = tk.Tk()
    except tk.TclError as error:
        raise ValueError("The desktop needs Tk and a display. Run manager.py list for the terminal interface.") from error
    Window(root, kit, library)
    root.mainloop()
