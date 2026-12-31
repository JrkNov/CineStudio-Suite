public class LibrarySidebarView : Gtk.Box {
    private AppConfig cfg = AppConfig.get_default ();
    private Gtk.Label path_label;
    private Gtk.MenuButton fav_menu_btn;
    private Gtk.ListBox fav_list;
    private Gtk.ListBox tree_list;
    private Gtk.CheckButton sub_check;
    private Gee.HashSet<string> expanded_dirs = new Gee.HashSet<string> ();
    public string current_folder { get; private set; default = ""; }
    public bool folder_tree_focused { get; private set; default = false; }
    public int min_rating { get; private set; default = 0; }
    public string search_text { get; private set; default = ""; }

    public signal void folder_selected (string path);
    public signal void filter_or_sort_changed ();
    public signal void folder_action (string action, string[] target_paths);
    public signal void notify_msg (string msg);
    public LibrarySidebarView () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 6);
        width_request = 260;
        margin_start = 8; margin_end = 8; margin_top = 8; margin_bottom = 8;
        current_folder = cfg.last_folder;
        if (cfg.library_root != "") expanded_dirs.add (cfg.library_root);

        var top_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        var open_btn = new Gtk.Button.with_label ("Open Root...") { hexpand = true };
        open_btn.clicked.connect (choose_root_folder);
        var up_btn = new Gtk.Button.from_icon_name ("go-up-symbolic") { tooltip_text = "Parent Folder" };
        up_btn.clicked.connect (go_up_folder);
        var ref_btn = new Gtk.Button.from_icon_name ("view-refresh-symbolic") { tooltip_text = "Refresh Folder Tree (F5)" };
        ref_btn.clicked.connect (() => { rebuild_tree (); folder_selected (current_folder); });
        top_row.append (open_btn); top_row.append (up_btn); top_row.append (ref_btn);
        append (top_row);

        path_label = new Gtk.Label (current_folder) { xalign = 0.0f, ellipsize = Pango.EllipsizeMode.START, selectable = true, tooltip_text = current_folder };
        path_label.add_css_class ("caption"); path_label.add_css_class ("dim-label");
        append (path_label);

        var fav_pop = new Gtk.Popover ();
        var pop_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6) { width_request = 405, margin_start = 6, margin_end = 6, margin_top = 6, margin_bottom = 6 };
        var add_fav = new Gtk.Button.with_label ("+ Add Current Folder to Favorites");
        add_fav.clicked.connect (() => { cfg.add_favorite_folder (current_folder); refresh_favorites (); });
        pop_box.append (add_fav);
        fav_list = new Gtk.ListBox () { selection_mode = Gtk.SelectionMode.NONE };
        fav_list.add_css_class ("boxed-list");
        pop_box.append (new Gtk.ScrolledWindow () { child = fav_list, max_content_height = 240, propagate_natural_height = true });
        fav_pop.set_child (pop_box);
        fav_menu_btn = new Gtk.MenuButton () { label = "★ Favorites", popover = fav_pop };
        append (fav_menu_btn);

        sub_check = new Gtk.CheckButton.with_label ("Include Subfolders (Recursive)") { active = cfg.include_subfolders };
        sub_check.toggled.connect (() => { cfg.include_subfolders = sub_check.active; cfg.save (); filter_or_sort_changed (); });
        append (sub_check);

        tree_list = new Gtk.ListBox () { selection_mode = Gtk.SelectionMode.MULTIPLE };
        tree_list.add_css_class ("navigation-sidebar");
        var focus_click = new Gtk.GestureClick () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        focus_click.pressed.connect (() => { folder_tree_focused = true; });
        tree_list.add_controller (focus_click);
        tree_list.row_activated.connect ((row) => {
            string? p = row.get_data<string> ("path");
            if (p != null) select_folder (p);
        });
        append (new Gtk.ScrolledWindow () { vexpand = true, child = tree_list });
        append (build_filter_sort_box ());
        refresh_favorites ();
        rebuild_tree ();
    }
    private Gtk.Widget build_filter_sort_box () {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6) { margin_top = 4 };
        var sort_dd = new Gtk.DropDown.from_strings ({ "Sort: Date (Oldest)", "Sort: Date (Newest)", "Sort: Filename (A-Z)", "Sort: Rating (Highest)", "Sort: Duration (Longest)" }) { selected = cfg.sort_mode };
        sort_dd.notify["selected"].connect (() => { cfg.sort_mode = (int) sort_dd.selected; cfg.save (); filter_or_sort_changed (); });
        box.append (sort_dd);
        var rating_dd = new Gtk.DropDown.from_strings ({ "Filter: All Ratings", "Filter: 1★+", "Filter: 2★+", "Filter: 3★+", "Filter: 4★+", "Filter: 5★" });
        rating_dd.notify["selected"].connect (() => { min_rating = (int) rating_dd.selected; filter_or_sort_changed (); });
        box.append (rating_dd);
        var search = new Gtk.SearchEntry () { placeholder_text = "Filter filename or tags..." };
        search.search_changed.connect (() => { search_text = search.text.down ().strip (); filter_or_sort_changed (); });
        box.append (search);
        return box;
    }

    public void clear_focus_flag () { folder_tree_focused = false; }

    public void select_folder (string path) {
        if (!FileUtils.test (path, FileTest.IS_DIR)) return;
        current_folder = path;
        path_label.label = path; path_label.tooltip_text = path;
        cfg.last_folder = path; cfg.save ();
        expand_ancestors (path);
        rebuild_tree ();
        folder_selected (path);
    }

    private void expand_ancestors (string path) {
        string cur = path;
        while (cur.length >= cfg.library_root.length && cur != "/" && cur != ".") {
            expanded_dirs.add (cur);
            if (cur == cfg.library_root) break;
            cur = Path.get_dirname (cur);
        }
    }

    public void rebuild_tree () {
        Gtk.Widget? c;
        while ((c = tree_list.get_first_child ()) != null) tree_list.remove (c);
        if (FileUtils.test (cfg.library_root, FileTest.IS_DIR)) add_tree_node (cfg.library_root, 0);
    }

    private void add_tree_node (string dir_path, int depth) {
        string[] subs = list_subdirs (dir_path);
        bool has_kids = (subs.length > 0);
        bool is_exp = expanded_dirs.contains (dir_path);
        var hb = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4) { margin_start = depth * 14 + 4, margin_end = 4, margin_top = 3, margin_bottom = 3 };
        var exp_btn = new Gtk.Button.with_label (has_kids ? (is_exp ? "▾" : "▸") : " ") { width_request = 22, sensitive = has_kids };
        exp_btn.add_css_class ("flat");
        exp_btn.clicked.connect (() => {
            if (expanded_dirs.contains (dir_path)) expanded_dirs.remove (dir_path);
            else expanded_dirs.add (dir_path);
            rebuild_tree ();
        });
        hb.append (exp_btn);
        string name = Path.get_basename (dir_path); if (name == "") name = dir_path;
        var lbl = new Gtk.Label (name) { xalign = 0.0f, hexpand = true, ellipsize = Pango.EllipsizeMode.END };
        if (dir_path == current_folder) lbl.set_markup (@"<b>$(Markup.escape_text (name))</b>");
        hb.append (lbl);
        var row = new Gtk.ListBoxRow () { child = hb };
        row.set_data<string> ("path", dir_path);
        var lmb = new Gtk.GestureClick () { button = 1, propagation_phase = Gtk.PropagationPhase.CAPTURE };
        lmb.pressed.connect ((n, x, y) => {
            folder_tree_focused = true;
            var mod = lmb.get_current_event_state ();
            bool multi = ((mod & Gdk.ModifierType.CONTROL_MASK) != 0) || ((mod & Gdk.ModifierType.SHIFT_MASK) != 0);
            if (!multi && dir_path != current_folder) {
                Idle.add (() => { select_folder (dir_path); return false; });
            }
        });
        row.add_controller (lmb);
        var rmb = new Gtk.GestureClick () { button = 3, propagation_phase = Gtk.PropagationPhase.CAPTURE };
        rmb.pressed.connect ((n, x, y) => { rmb.set_state (Gtk.EventSequenceState.CLAIMED); show_folder_menu (row, dir_path, x, y); });
        row.add_controller (rmb);
        tree_list.append (row);
        if (dir_path == current_folder) tree_list.select_row (row);
        if (has_kids && is_exp) foreach (string s in subs) add_tree_node (s, depth + 1);
    }

    private string[] list_subdirs (string path) {
        string[] res = {};
        try {
            var dir = Dir.open (path);
            string? name;
            while ((name = dir.read_name ()) != null) {
                if (name.has_prefix (".")) continue;
                string full = Path.build_filename (path, name);
                if (FileUtils.test (full, FileTest.IS_DIR)) res += full;
            }
            for (int i = 0; i < res.length; i++)
                for (int j = i + 1; j < res.length; j++)
                    if (res[i].down () > res[j].down ()) { string t = res[i]; res[i] = res[j]; res[j] = t; }
        } catch (Error e) {}
        return res;
    }

    public string[] get_selected_paths (bool exclude_root = false) {
        string[] res = {};
        foreach (var r in tree_list.get_selected_rows ()) {
            string? p = r.get_data<string> ("path");
            if (p != null && (!exclude_root || p != cfg.library_root)) res += p;
        }
        return res;
    }

    private void show_folder_menu (Gtk.Widget parent, string fp, double x, double y) {
        var pop = new Gtk.Popover () { has_arrow = false };
        pop.closed.connect (() => pop.unparent ());
        pop.set_parent (parent); pop.set_pointing_to ({ (int) x, (int) y, 1, 1 });
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) { width_request = 230, margin_start = 4, margin_end = 4, margin_top = 4, margin_bottom = 4 };
        bool is_root = (fp == cfg.library_root);
        string[] sel_no_root = get_selected_paths (true);
        if (sel_no_root.length == 0 && !is_root) sel_no_root = { fp };
        string[] sel_all = get_selected_paths (false);
        if (sel_all.length == 0) sel_all = { fp };
        box.append (m_btn ("New Subfolder...", "", () => folder_action ("new", { fp }), pop, true));
        box.append (m_btn ("Add to Favorites", "", () => { cfg.add_favorite_folder (fp); refresh_favorites (); }, pop, true));
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        box.append (m_btn ("Rename Folder...", "F2", () => folder_action ("rename", { fp }), pop, !is_root));
        box.append (m_btn ("Cut", "Ctrl+X", () => folder_action ("cut", sel_no_root), pop, !is_root));
        box.append (m_btn ("Copy", "Ctrl+C", () => folder_action ("copy", sel_all), pop, true));
        box.append (m_btn ("Paste into Folder", "Ctrl+V", () => folder_action ("paste", { fp }), pop, true));
        box.append (m_btn ("Move to...", "Ctrl+M", () => folder_action ("move", sel_no_root), pop, !is_root));
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        box.append (m_btn ("Move to Trash", "Del", () => folder_action ("trash", sel_no_root), pop, !is_root));
        pop.set_child (box); pop.popup ();
    }

    private delegate void ActFn ();
    private Gtk.Widget m_btn (string lbl, string sc, ActFn fn, Gtk.Popover pop, bool enabled) {
        var b = new Gtk.Button () { sensitive = enabled }; b.add_css_class ("flat");
        var hb = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        hb.append (new Gtk.Label (lbl) { xalign = 0.0f, hexpand = true });
        if (sc != "") { var l = new Gtk.Label (sc); l.add_css_class ("dim-label"); hb.append (l); }
        b.set_child (hb);
        b.clicked.connect (() => { pop.popdown (); Idle.add (() => { fn (); return false; }); });
        return b;
    }

    private void choose_root_folder () {
        var dlg = new Gtk.FileDialog () { title = "Select Root Media Folder" };
        dlg.select_folder.begin (get_root () as Gtk.Window, null, (obj, res) => {
            try {
                var folder = dlg.select_folder.end (res);
                string? p = (folder != null) ? folder.get_path () : null;
                if (p != null) { cfg.library_root = p; expanded_dirs.clear (); expanded_dirs.add (p); cfg.save (); select_folder (p); }
            } catch (Error e) {}
        });
    }

    private void go_up_folder () {
        string parent = Path.get_dirname (current_folder);
        if (parent != "" && parent != current_folder) {
            if (!parent.has_prefix (cfg.library_root)) { cfg.library_root = parent; cfg.save (); }
            select_folder (parent);
        }
    }

    public void refresh_favorites () {
        Gtk.Widget? c;
        while ((c = fav_list.get_first_child ()) != null) fav_list.remove (c);
        fav_menu_btn.label = @"★ Favorites ($(cfg.favorite_folders.length))";
        for (int i = 0; i < cfg.favorite_folders.length; i++) {
            int idx = i; string fp = cfg.favorite_folders[i];
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2) { margin_start = 4, margin_end = 2, margin_top = 2, margin_bottom = 2 };
            var btn = new Gtk.Button.with_label (Path.get_basename (fp)) { hexpand = true, tooltip_text = fp };
            btn.add_css_class ("flat");
            btn.clicked.connect (() => { fav_menu_btn.popdown (); cfg.library_root = fp; expanded_dirs.clear (); expanded_dirs.add (fp); cfg.save (); select_folder (fp); });
            var up = new Gtk.Button.from_icon_name ("go-up-symbolic") { tooltip_text = "Move Up" }; up.add_css_class ("flat");
            up.clicked.connect (() => { cfg.move_favorite_folder (idx, -1); refresh_favorites (); });
            var dn = new Gtk.Button.from_icon_name ("go-down-symbolic") { tooltip_text = "Move Down" }; dn.add_css_class ("flat");
            dn.clicked.connect (() => { cfg.move_favorite_folder (idx, 1); refresh_favorites (); });
            var rm = new Gtk.Button.from_icon_name ("window-close-symbolic") { tooltip_text = "Remove from Favorites" }; rm.add_css_class ("flat");
            rm.clicked.connect (() => { cfg.remove_favorite_folder (fp); refresh_favorites (); });
            row.append (btn); row.append (up); row.append (dn); row.append (rm);
            fav_list.append (row);
        }
    }
}
