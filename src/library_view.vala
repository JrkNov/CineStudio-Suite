public class VideoLibraryView : Gtk.Box {
    private AppConfig cfg = AppConfig.get_default ();
    private VideoDatabase db = VideoDatabase.get_default ();
    private LibrarySidebarView sidebar;
    private Gtk.Paned outer_paned;
    private Gtk.Paned inner_paned;
    private Gtk.GridView grid_view;
    private GLib.ListStore store;
    private Gtk.MultiSelection selection;
    private Gtk.AspectFrame preview_frame;
    private Gtk.Stack preview_stack;
    private Gtk.Video preview_video;
    private Gtk.Picture preview_image;
    private Gtk.Label meta_label;
    private Gtk.Entry tags_entry;
    private VideoItem? current_item = null;
    public signal void send_to_timeline (VideoItem[] items);
    public signal void open_playlist_in_player (VideoItem[] items, int index);
    public signal void notify_msg (string msg);

    public VideoLibraryView () {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 0);
        outer_paned = new Gtk.Paned (Gtk.Orientation.HORIZONTAL) { position = cfg.left_pane_width.clamp (260, 540), wide_handle = true, shrink_start_child = false, shrink_end_child = false };
        inner_paned = new Gtk.Paned (Gtk.Orientation.HORIZONTAL) { wide_handle = true, shrink_start_child = false, shrink_end_child = false };
        sidebar = new LibrarySidebarView ();
        sidebar.folder_selected.connect ((p) => scan_and_reload (p));
        sidebar.filter_or_sort_changed.connect (() => { if (cfg.include_subfolders) scan_and_reload (sidebar.current_folder); else reload_from_db (); });
        sidebar.folder_action.connect (handle_folder_action);
        sidebar.notify_msg.connect ((m) => notify_msg (m));
        outer_paned.set_start_child (sidebar);
        inner_paned.set_start_child (build_center_pane ());
        inner_paned.set_end_child (build_right_pane ());
        outer_paned.set_end_child (inner_paned);
        outer_paned.notify["position"].connect (() => {
            if (outer_paned.position < 260) outer_paned.position = 260;
            cfg.left_pane_width = outer_paned.position; cfg.save ();
        });
        inner_paned.notify["position"].connect (() => {
            int total = inner_paned.get_width ();
            if (total > 500) {
                int rw = total - inner_paned.position;
                if (rw < 320) { inner_paned.position = total - 320; rw = 320; }
                cfg.right_pane_width = rw.clamp (320, 620); cfg.save ();
            }
        });
        inner_paned.realize.connect (() => {
            Timeout.add (80, () => {
                int total = inner_paned.get_width ();
                if (total > 500) inner_paned.position = total - cfg.right_pane_width.clamp (320, 620);
                return false;
            });
        });
        append (outer_paned);
        setup_shortcuts ();
        scan_and_reload (sidebar.current_folder);
    }
    private Gtk.Widget build_center_pane () {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) { hexpand = true, vexpand = true, width_request = 440, margin_start = 4, margin_end = 4, margin_top = 8, margin_bottom = 8 };
        store = new GLib.ListStore (typeof (VideoItem));
        selection = new Gtk.MultiSelection (store);
        selection.selection_changed.connect (on_selection_changed);
        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect (setup_card_item);
        factory.bind.connect (bind_card_item);
        grid_view = new Gtk.GridView (selection, factory) { max_columns = 6, min_columns = 1 };
        grid_view.activate.connect ((pos) => { var it = store.get_item (pos) as VideoItem; if (it != null) { stop_preview (); open_item_in_player (it); } });
        var g_click = new Gtk.GestureClick () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        g_click.pressed.connect (() => { sidebar.clear_focus_flag (); grid_view.grab_focus (); });
        grid_view.add_controller (g_click);
        box.append (new Gtk.ScrolledWindow () { vexpand = true, hexpand = true, child = grid_view });
        return box;
    }

    private Gtk.Widget build_right_pane () {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8) { width_request = 320, margin_start = 8, margin_end = 8, margin_top = 8, margin_bottom = 8 };
        preview_frame = new Gtk.AspectFrame (0.5f, 0.5f, 16.0f / 9.0f, false) { hexpand = true, vexpand = false, valign = Gtk.Align.START, overflow = Gtk.Overflow.HIDDEN };
        var stack_pv = preview_frame;
        stack_pv.add_css_class ("card");
        preview_stack = new Gtk.Stack () { hexpand = true, vexpand = true };
        preview_video = new Gtk.Video () { autoplay = false, loop = false, hexpand = true, vexpand = true, tooltip_text = "Double-click to open in Player" };
        preview_image = new Gtk.Picture () { content_fit = Gtk.ContentFit.CONTAIN, can_shrink = true, hexpand = true, vexpand = true };
        preview_stack.add_named (preview_video, "video");
        preview_stack.add_named (preview_image, "image");
        stack_pv.set_child (preview_stack);
        var pv_dbl = new Gtk.GestureClick () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        pv_dbl.pressed.connect ((n, x, y) => { if (n == 2 && current_item != null) { stop_preview (); open_item_in_player (current_item); } });
        stack_pv.add_controller (pv_dbl);
        box.append (stack_pv);
        meta_label = new Gtk.Label ("Select a media file") { xalign = 0.0f, wrap = true };
        box.append (meta_label);
        box.append (new Gtk.Label ("<b>Batch Rating (Selected)</b>") { use_markup = true, xalign = 0.0f });
        var star_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        for (int r = 0; r <= 5; r++) {
            int val = r;
            var sb = new Gtk.Button.with_label (r == 0 ? "0★" : @"$(r)★") { hexpand = true };
            sb.clicked.connect (() => apply_batch_rating (val));
            star_box.append (sb);
        }
        box.append (star_box);
        box.append (new Gtk.Label ("<b>Tags</b>") { use_markup = true, xalign = 0.0f });
        tags_entry = new Gtk.Entry () { placeholder_text = "e.g. bowling, heron, slowmo" };
        tags_entry.activate.connect (() => { if (current_item != null) { current_item.tags = tags_entry.text; db.update_tags (current_item.id, current_item.tags); notify_msg ("Tags saved"); } });
        box.append (tags_entry);
        var ren_dlg_btn = new Gtk.Button.with_label ("Batch Rename by Date...") { margin_top = 4 };
        ren_dlg_btn.clicked.connect (open_batch_rename_dialog);
        box.append (ren_dlg_btn);
        var play_big = new Gtk.Button.with_label ("Open in Video Player");
        play_big.clicked.connect (() => { if (current_item != null) { stop_preview (); open_item_in_player (current_item); } });
        box.append (play_big);
        var send_btn = new Gtk.Button.with_label ("Add Selected to Timeline");
        send_btn.add_css_class ("suggested-action");
        send_btn.clicked.connect (emit_selected_to_timeline);
        box.append (send_btn);
        return box;
    }
    private void open_batch_rename_dialog () {
        var vids = get_selected_videos ();
        if (vids.length == 0) { notify_msg ("Select at least one file first"); return; }
        stop_preview ();
        var dlg = new BatchRenameDialog (get_root () as Gtk.Window, vids);
        dlg.renamed.connect (() => { scan_and_reload (sidebar.current_folder); notify_msg ("Batch rename completed"); });
        dlg.present ();
    }

    private void scan_and_reload (string folder) {
        if (!FileUtils.test (folder, FileTest.IS_DIR)) return;
        MediaScanner.current_generation++;
        MediaScanner.reset_progress ();
        stop_preview ();
        store.remove_all ();
        scan_dir_recursive (folder, cfg.include_subfolders);
        reload_from_db ();
    }

    private void scan_dir_recursive (string dir_path, bool recursive) {
        try {
            var dir = Dir.open (dir_path);
            string? name;
            while ((name = dir.read_name ()) != null) {
                if (name.has_prefix (".")) continue;
                string full = Path.build_filename (dir_path, name);
                if (FileUtils.test (full, FileTest.IS_DIR)) {
                    if (recursive) scan_dir_recursive (full, true);
                } else if (MediaScanner.is_media_file (name)) {
                    var it = new VideoItem () { file_path = full, folder_path = dir_path, file_name = name, is_audio = MediaScanner.is_audio_file (name) };
                    db.load_user_fields (it);
                    if (it.id == 0) store.append (it);
                    if (it.id == 0 || !it.has_embedded_date || !it.is_image) {
                        MediaScanner.enqueue (it, true, () => {
                            reload_from_db ();
                            if (current_item != null && current_item.file_path == it.file_path) update_inspector (it);
                            return false;
                        });
                    }
                }
            }
        } catch (Error e) {}
    }

    private void reload_from_db () {
        var list = db.query_folder (sidebar.current_folder, cfg.include_subfolders, sidebar.min_rating, sidebar.search_text, cfg.sort_mode);
        store.remove_all ();
        foreach (var it in list) store.append (it);
        if (store.get_n_items () > 0 && selection.get_selection ().is_empty ()) {
            selection.select_item (0, true);
        }
    }

    private void setup_shortcuts () {
        var kc = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        kc.key_pressed.connect ((keyval, keycode, state) => {
            var focus = (get_root () as Gtk.Window)?.get_focus ();
            if (focus is Gtk.Editable) return false;
            bool ctrl = (state & Gdk.ModifierType.CONTROL_MASK) != 0;
            bool in_tree = sidebar.folder_tree_focused;
            if (keyval == Gdk.Key.F5) { sidebar.rebuild_tree (); scan_and_reload (sidebar.current_folder); return true; }
            if (ctrl && (keyval == Gdk.Key.a || keyval == Gdk.Key.A)) {
                if (in_tree) return true;
                selection.select_all (); return true;
            }
            if (keyval == Gdk.Key.F2) {
                if (in_tree) { var fs = sidebar.get_selected_paths (true); if (fs.length > 0) handle_folder_action ("rename", fs); }
                else rename_selected_video ();
                return true;
            }
            if (ctrl && (keyval == Gdk.Key.c || keyval == Gdk.Key.C)) {
                if (in_tree) { var fs = sidebar.get_selected_paths (false); if (fs.length > 0) handle_folder_action ("copy", fs); }
                else copy_selected_videos (false);
                return true;
            }
            if (ctrl && (keyval == Gdk.Key.x || keyval == Gdk.Key.X)) {
                if (in_tree) { var fs = sidebar.get_selected_paths (true); if (fs.length > 0) handle_folder_action ("cut", fs); }
                else copy_selected_videos (true);
                return true;
            }
            if (ctrl && (keyval == Gdk.Key.v || keyval == Gdk.Key.V)) {
                paste_into_target (sidebar.current_folder); return true;
            }
            if (ctrl && (keyval == Gdk.Key.m || keyval == Gdk.Key.M)) {
                if (in_tree) { var fs = sidebar.get_selected_paths (true); if (fs.length > 0) handle_folder_action ("move", fs); }
                else move_selected_videos_dialog ();
                return true;
            }
            if (keyval == Gdk.Key.Delete) {
                if (in_tree) { var fs = sidebar.get_selected_paths (true); if (fs.length > 0) handle_folder_action ("trash", fs); }
                else trash_selected_videos ();
                return true;
            }
            return false;
        });
        add_controller (kc);
    }

    private void handle_folder_action (string action, string[] raw_paths) {
        if (raw_paths.length == 0) return;
        string[] paths = {};
        foreach (string x in raw_paths) paths += x;
        string fp = paths[0];
        if (action == "new") {
            prompt_name ("New Subfolder", "", (name) => {
                if (DirUtils.create (Path.build_filename (fp, name), 0755) == 0) { sidebar.select_folder (fp); notify_msg ("Folder created"); }
            });
        } else if (action == "rename" && fp != cfg.library_root) {
            prompt_name ("Rename Folder", Path.get_basename (fp), (name) => {
                string target = Path.build_filename (Path.get_dirname (fp), name);
                if (FileUtils.rename (fp, target) == 0) {
                    db.update_folder_prefix (fp, target);
                    sidebar.select_folder (target);
                    notify_msg ("Folder renamed");
                }
            });
        } else if (action == "copy" || action == "cut") {
            FileOps.copy_to_clipboard (get_clipboard (), paths, action == "cut");
            notify_msg (action == "cut" ? @"Cut $(paths.length) folder(s)" : @"Copied $(paths.length) folder(s)");
        } else if (action == "paste") {
            paste_into_target (fp);
        } else if (action == "move") {
            var dlg = new Gtk.FileDialog () { title = "Move Selected Folders To..." };
            dlg.select_folder.begin (get_root () as Gtk.Window, null, (obj, res) => {
                try {
                    var folder = dlg.select_folder.end (res);
                    string? dest = (folder != null) ? folder.get_path () : null;
                    if (dest != null) {
                        stop_preview ();
                        notify_msg ("Moving folder(s) in background...");
                        FileOps.transfer_batch_async (paths, dest, true, (moved) => {
                            string fallback = Path.get_dirname (fp);
                            sidebar.select_folder (FileUtils.test (fallback, FileTest.IS_DIR) ? fallback : cfg.library_root);
                            notify_msg (@"Moved $(moved) folder(s)");
                        });
                    }
                } catch (Error e) {}
            });
        } else if (action == "trash") {
            stop_preview ();
            foreach (string p in paths) {
                if (p == cfg.library_root) continue;
                try { File.new_for_path (p).trash (); db.delete_folder_prefix (p); } catch (Error e) {}
            }
            string parent = Path.get_dirname (fp);
            sidebar.select_folder (FileUtils.test (parent, FileTest.IS_DIR) ? parent : cfg.library_root);
            notify_msg ("Moved folder(s) to Trash");
        }
    }

    private VideoItem[] get_selected_videos () {
        var bs = selection.get_selection ();
        VideoItem[] res = {};
        for (uint i = 0; i < bs.get_size (); i++) {
            var it = store.get_item (bs.get_nth (i)) as VideoItem;
            if (it != null) res += it;
        }
        return res;
    }

    private void copy_selected_videos (bool cut) {
        var vids = get_selected_videos ();
        if (vids.length == 0) return;
        string[] paths = {};
        foreach (var v in vids) paths += v.file_path;
        FileOps.copy_to_clipboard (get_clipboard (), paths, cut);
        notify_msg (cut ? @"Cut $(paths.length) file(s)" : @"Copied $(paths.length) file(s)");
    }

    private void move_selected_videos_dialog () {
        var vids = get_selected_videos ();
        if (vids.length == 0) return;
        var dlg = new Gtk.FileDialog () { title = "Move Selected Files To..." };
        dlg.select_folder.begin (get_root () as Gtk.Window, null, (obj, res) => {
            try {
                var folder = dlg.select_folder.end (res);
                string? dest = (folder != null) ? folder.get_path () : null;
                if (dest != null) {
                    stop_preview ();
                    string[] paths = {};
                    foreach (var v in vids) paths += v.file_path;
                    notify_msg (@"Moving $(paths.length) file(s) in background...");
                    FileOps.transfer_batch_async (paths, dest, true, (moved) => { sidebar.rebuild_tree (); scan_and_reload (sidebar.current_folder); notify_msg (@"Moved $(moved) file(s)"); });
                }
            } catch (Error e) {}
        });
    }

    private void rename_selected_video () {
        var vids = get_selected_videos ();
        if (vids.length == 0) return;
        var it = vids[0];
        prompt_name ("Rename File", it.file_name, (new_name) => {
            stop_preview ();
            string np;
            if (FileOps.rename_media (it.file_path, new_name, out np)) { scan_and_reload (sidebar.current_folder); notify_msg ("File renamed"); }
            else notify_msg ("Rename failed");
        });
    }

    private void trash_selected_videos () {
        var vids = get_selected_videos ();
        if (vids.length == 0) return;
        stop_preview ();
        int n = 0;
        foreach (var it in vids) {
            try { File.new_for_path (it.file_path).trash (); db.delete_video_path (it.file_path); n++; } catch (Error e) {}
        }
        reload_from_db ();
        notify_msg (@"Moved $(n) file(s) to Trash");
    }

    private void paste_into_target (string target_dir) {
        notify_msg ("Pasting in background...");
        FileOps.paste_from_clipboard.begin (get_clipboard (), target_dir, (obj, res) => {
            int n = FileOps.paste_from_clipboard.end (res);
            if (n > 0) { sidebar.rebuild_tree (); scan_and_reload (sidebar.current_folder); notify_msg (@"Pasted $(n) item(s)"); }
        });
    }

    private void show_card_menu (Gtk.Widget parent, VideoItem it, double x, double y) {
        var pop = new Gtk.Popover () { has_arrow = false };
        pop.closed.connect (() => pop.unparent ());
        pop.set_parent (parent); pop.set_pointing_to ({ (int) x, (int) y, 1, 1 });
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) { width_request = 220, margin_start = 4, margin_end = 4, margin_top = 4, margin_bottom = 4 };
        box.append (menu_row ("Open in Video Player", "", () => { stop_preview (); open_item_in_player (it); }, pop));
        box.append (menu_row ("Add to Timeline", "", () => send_to_timeline (get_selected_videos ()), pop));
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        box.append (menu_row ("Rename...", "F2", rename_selected_video, pop));
        box.append (menu_row ("Batch Rename by Date...", "", open_batch_rename_dialog, pop));
        box.append (menu_row ("Cut", "Ctrl+X", () => copy_selected_videos (true), pop));
        box.append (menu_row ("Copy", "Ctrl+C", () => copy_selected_videos (false), pop));
        box.append (menu_row ("Paste", "Ctrl+V", () => paste_into_target (sidebar.current_folder), pop));
        box.append (menu_row ("Move to...", "Ctrl+M", move_selected_videos_dialog, pop));
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        box.append (menu_row ("Move to Trash", "Del", trash_selected_videos, pop));
        pop.set_child (box); pop.popup ();
    }

    private delegate void VoidFunc ();
    private Gtk.Widget menu_row (string label, string shortcut, VoidFunc action, Gtk.Popover pop) {
        var btn = new Gtk.Button (); btn.add_css_class ("flat");
        var hb = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        hb.append (new Gtk.Label (label) { xalign = 0.0f, hexpand = true });
        if (shortcut != "") { var sc = new Gtk.Label (shortcut); sc.add_css_class ("dim-label"); hb.append (sc); }
        btn.set_child (hb);
        btn.clicked.connect (() => { pop.popdown (); Idle.add (() => { action (); return false; }); });
        return btn;
    }

    private void apply_batch_rating (int rating) {
        var vids = get_selected_videos ();
        if (vids.length == 0) return;
        int64[] ids = {};
        foreach (var it in vids) { it.rating = rating; ids += it.id; if (it.card != null) it.card.refresh_info (); }
        db.update_ratings_batch (ids, rating);
        notify_msg (@"Rated $(vids.length) item(s): $(rating)★");
    }

    public void stop_preview () {
        var ms = preview_video.get_media_stream ();
        if (ms != null) ms.pause ();
        preview_video.set_media_stream (null);
        preview_image.set_paintable (null);
    }

    public void focus_item (VideoItem target) {
        for (uint i = 0; i < store.get_n_items (); i++) {
            var it = store.get_item (i) as VideoItem;
            if (it != null && it.file_path == target.file_path) {
                selection.select_item (i, true);
                grid_view.scroll_to (i, Gtk.ListScrollFlags.NONE, null);
                return;
            }
        }
    }

    public void open_current_or_first_in_player () {
        VideoItem[] all = {};
        int start_idx = 0;
        for (uint i = 0; i < store.get_n_items (); i++) {
            var it = store.get_item (i) as VideoItem;
            if (it != null) { if (it == current_item) start_idx = all.length; all += it; }
        }
        stop_preview ();
        open_playlist_in_player (all, start_idx);
    }

    private void open_item_in_player (VideoItem target) {
        current_item = target;
        open_current_or_first_in_player ();
    }

    private void setup_card_item (Object o) {
        var li = o as Gtk.ListItem;
        var card = new VideoCardWidget ();
        card.rating_changed.connect ((it, r) => db.update_rating (it.id, r));
        card.double_clicked.connect ((it) => { stop_preview (); open_item_in_player (it); });
        var rmb = new Gtk.GestureClick () { button = 3, propagation_phase = Gtk.PropagationPhase.CAPTURE };
        rmb.pressed.connect ((n, x, y) => { if (card.item != null) { sidebar.clear_focus_flag (); rmb.set_state (Gtk.EventSequenceState.CLAIMED); show_card_menu (card, card.item, x, y); } });
        card.add_controller (rmb);
        li.set_child (card);
    }

    private void bind_card_item (Object o) {
        var li = o as Gtk.ListItem;
        var card = li.get_child () as VideoCardWidget;
        var it = li.get_item () as VideoItem;
        card.item = it; it.card = card; card.title_label.label = it.file_name;
        card.picture.set_file (null); card.refresh_info ();
        string tp = MediaScanner.get_thumb_path (it.file_path);
        if (FileUtils.test (tp, FileTest.EXISTS)) card.picture.set_file (File.new_for_path (tp));
        else MediaScanner.enqueue (it, false, () => { if (card.item == it && FileUtils.test (tp, FileTest.EXISTS)) card.picture.set_file (File.new_for_path (tp)); return false; });
    }

    private delegate void NameCallback (string name);
    private void prompt_name (string title, string initial, owned NameCallback cb) {
        var dlg = new Adw.AlertDialog (title, "Enter name:");
        var entry = new Gtk.Entry () { text = initial };
        dlg.set_extra_child (entry);
        dlg.add_response ("cancel", "Cancel"); dlg.add_response ("ok", "Confirm");
        dlg.set_response_appearance ("ok", Adw.ResponseAppearance.SUGGESTED);
        dlg.response.connect ((r) => { string t = entry.text.strip (); if (r == "ok" && t != "") cb (t); });
        dlg.present (get_root () as Gtk.Window);
        Idle.add (() => { entry.grab_focus (); return false; });
    }

    private void update_inspector (VideoItem it) {
        tags_entry.text = it.tags;
        string aud = (it.is_audio || MediaScanner.is_audio_file (it.file_name)) ? "Audio Track" : (it.is_image ? "Static Image" : (it.has_audio ? "Yes" : "No audio"));
        string rec = "";
        if (it.recorded_at != "") {
            string src_lbl = it.has_embedded_date ? "Metadata" : "File time";
            rec = @"\nRecorded: $(it.recorded_at) ($(src_lbl))";
        }
        meta_label.label = "%s%s\n%dx%d (%.2f fps) • %s\nDuration: %s • Audio: %s".printf (it.file_name, rec, it.width, it.height, it.fps, it.format_size (), it.format_duration (), aud);
    }

    private void on_selection_changed () {
        var bs = selection.get_selection ();
        if (bs.is_empty ()) return;
        var it = store.get_item (bs.get_nth (0)) as VideoItem;
        if (it == null) return;
        current_item = it;
        stop_preview ();
        if (it.is_audio || MediaScanner.is_audio_file (it.file_name)) {
            preview_frame.ratio = 16.0f / 9.0f;
            preview_stack.visible_child_name = "image";
            var surf = new Cairo.ImageSurface (Cairo.Format.ARGB32, 640, 360);
            var cr = new Cairo.Context (surf);
            cr.set_source_rgb (0.12, 0.34, 0.28); cr.rectangle (0, 0, 640, 360); cr.fill ();
            cr.set_source_rgba (1, 1, 1, 0.92);
            cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL, Cairo.FontWeight.BOLD);
            cr.set_font_size (130);
            cr.move_to (270, 225); cr.show_text ("♫");
            var pb = Gdk.pixbuf_get_from_surface (surf, 0, 0, 640, 360);
            if (pb != null) preview_image.set_paintable (Gdk.Texture.for_pixbuf (pb));
        } else if (it.is_image) {
            preview_stack.visible_child_name = "image";
            try {
                var pb = new Gdk.Pixbuf.from_file (it.file_path).apply_embedded_orientation ();
                int pw = pb.get_width (), ph = pb.get_height ();
                if (pw > 0 && ph > 0) preview_frame.ratio = ((float) pw / (float) ph).clamp (0.65f, 2.4f);
                preview_image.set_paintable (Gdk.Texture.for_pixbuf (pb));
            } catch (Error e) {}
        } else {
            preview_stack.visible_child_name = "video";
            if (it.width > 0 && it.height > 0) preview_frame.ratio = ((float) it.width / (float) it.height).clamp (0.65f, 2.4f);
            else preview_frame.ratio = 16.0f / 9.0f;
            preview_video.set_file (File.new_for_path (it.file_path));
        }
        update_inspector (it);
    }

    private void emit_selected_to_timeline () {
        var chosen = get_selected_videos ();
        if (chosen.length > 0) send_to_timeline (chosen);
    }
}
