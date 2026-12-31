public class BatchRenameDialog : Adw.Window {
    private VideoItem[] items;
    private Gtk.DropDown pattern_dd;
    private Gtk.Entry custom_entry;
    private Gtk.Entry text_entry;
    private Gtk.SpinButton start_spin;
    private Gtk.Label preview_label;
    public signal void renamed ();

    public BatchRenameDialog (Gtk.Window parent, VideoItem[] selected_items) {
        Object (transient_for: parent, modal: true, title: @"Batch Rename ($(selected_items.length) items)", default_width: 520, default_height: 360);
        items = selected_items;
        var cfg = AppConfig.get_default ();
        var toolbar = new Adw.ToolbarView ();
        toolbar.add_top_bar (new Adw.HeaderBar ());
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10) { margin_start = 16, margin_end = 16, margin_top = 12, margin_bottom = 16 };
        box.append (new Gtk.Label ("<b>Pattern Preset</b>") { use_markup = true, xalign = 0.0f });
        var preset_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        pattern_dd = new Gtk.DropDown.from_strings (cfg.rename_presets) { hexpand = true };
        var save_p = new Gtk.Button.from_icon_name ("list-add-symbolic") { tooltip_text = "Save current mask as preset" };
        save_p.clicked.connect (() => {
            cfg.add_rename_preset (custom_entry.text);
            pattern_dd.model = new Gtk.StringList (cfg.rename_presets);
            pattern_dd.selected = cfg.rename_presets.length - 1;
        });
        var del_p = new Gtk.Button.from_icon_name ("list-remove-symbolic") { tooltip_text = "Delete selected preset" };
        del_p.clicked.connect (() => {
            cfg.remove_rename_preset ((int) pattern_dd.selected);
            pattern_dd.model = new Gtk.StringList (cfg.rename_presets);
            pattern_dd.selected = 0;
        });
        preset_row.append (pattern_dd); preset_row.append (save_p); preset_row.append (del_p);
        box.append (preset_row);
        box.append (new Gtk.Label ("<b>Mask</b> ({YYYY} {MM} {DD} {HH} {mm} {ss} {TEXT} {SEQ3} {ORIG})") { use_markup = true, xalign = 0.0f });
        custom_entry = new Gtk.Entry () { text = cfg.rename_presets[0] };
        box.append (custom_entry);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        text_entry = new Gtk.Entry () { placeholder_text = "Description ({TEXT})", hexpand = true };
        start_spin = new Gtk.SpinButton.with_range (1, 9999, 1) { value = 1, tooltip_text = "Start sequence number" };
        row.append (text_entry); row.append (start_spin);
        box.append (row);
        preview_label = new Gtk.Label ("") { xalign = 0.0f, wrap = true };
        preview_label.add_css_class ("caption");
        box.append (preview_label);
        var btn_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8) { halign = Gtk.Align.END, margin_top = 8 };
        var cancel_btn = new Gtk.Button.with_label ("Cancel");
        cancel_btn.clicked.connect (() => close ());
        var apply_btn = new Gtk.Button.with_label ("Rename Files");
        apply_btn.add_css_class ("suggested-action");
        apply_btn.clicked.connect (execute_rename);
        btn_box.append (cancel_btn); btn_box.append (apply_btn);
        box.append (btn_box);
        toolbar.set_content (box);
        set_content (toolbar);
        pattern_dd.notify["selected"].connect (() => { custom_entry.text = cfg.rename_presets[pattern_dd.selected]; update_preview (); });
        custom_entry.changed.connect (update_preview);
        text_entry.changed.connect (update_preview);
        start_spin.value_changed.connect (update_preview);
        update_preview ();
    }
    private string format_name (VideoItem it, int seq) {
        string mask = custom_entry.text.strip ();
        if (mask == "") mask = "{YYYY}-{MM}-{DD}_{HH}-{mm}-{ss}_{ORIG}";
        string y = "0000", mo = "00", d = "00", h = "00", mi = "00", s = "00";
        if (it.recorded_at.length >= 19) {
            y = it.recorded_at.substring (0, 4); mo = it.recorded_at.substring (5, 2); d = it.recorded_at.substring (8, 2);
            h = it.recorded_at.substring (11, 2); mi = it.recorded_at.substring (14, 2); s = it.recorded_at.substring (17, 2);
        }
        int dot = it.file_name.last_index_of_char ('.');
        string orig = (dot > 0) ? it.file_name.substring (0, dot) : it.file_name;
        string ext = (dot > 0) ? it.file_name.substring (dot) : "";
        string txt = text_entry.text.strip ().replace ("/", "_").replace (" ", "_");
        string res = mask.replace ("{YYYY}", y).replace ("{MM}", mo).replace ("{DD}", d)
                         .replace ("{HH}", h).replace ("{mm}", mi).replace ("{ss}", s)
                         .replace ("{TEXT}", txt).replace ("{ORIG}", orig)
                         .replace ("{SEQ3}", "%03d".printf (seq)).replace ("{SEQ2}", "%02d".printf (seq));
        while (res.contains ("__")) res = res.replace ("__", "_");
        if (res.has_prefix ("_")) res = res.substring (1);
        if (res.has_suffix ("_")) res = res.substring (0, res.length - 1);
        if (res == "") res = orig;
        return res + ext;
    }

    private void update_preview () {
        if (items.length == 0) return;
        string first = format_name (items[0], (int) start_spin.value);
        string src_note = items[0].has_embedded_date ? "Metadata" : "File time";
        preview_label.label = @"Preview (1st item, $(src_note)):\n$(items[0].file_name)  →  $(first)";
    }

    private void execute_rename () {
        int start = (int) start_spin.value;
        string[] orig_paths = {};
        string[] temp_paths = {};
        string[] final_paths = {};
        for (int i = 0; i < items.length; i++) {
            var it = items[i];
            string dir = Path.get_dirname (it.file_path);
            orig_paths += it.file_path;
            temp_paths += Path.build_filename (dir, @".cinestudio_tmp_$(i)_$(it.file_name)");
            final_paths += Path.build_filename (dir, format_name (it, start + i));
        }
        sensitive = false;
        new Thread<void> ("batch-rename", () => {
            var db = VideoDatabase.get_default ();
            string[] moved_orig = {};
            string[] moved_tmp = {};
            string[] moved_fin = {};
            for (int i = 0; i < orig_paths.length; i++) {
                if (FileUtils.rename (orig_paths[i], temp_paths[i]) == 0) {
                    moved_orig += orig_paths[i]; moved_tmp += temp_paths[i]; moved_fin += final_paths[i];
                }
            }
            for (int i = 0; i < moved_tmp.length; i++) {
                string target = moved_fin[i];
                if (FileUtils.test (target, FileTest.EXISTS)) target = Path.build_filename (Path.get_dirname (target), @"$(i)_$(Path.get_basename (target))");
                if (FileUtils.rename (moved_tmp[i], target) == 0) db.update_video_path (moved_orig[i], target);
            }
            Idle.add (() => { renamed (); close (); return false; });
        });
    }
}
