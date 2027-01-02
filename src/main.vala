public class CineStudioWindow : Adw.ApplicationWindow {
    private Adw.ToastOverlay toast_overlay;
    private Adw.Toast? active_toast = null;
    private void push_toast (string m) { if (active_toast != null) active_toast.dismiss (); active_toast = new Adw.Toast (Markup.escape_text (m)) { timeout = 1 }; toast_overlay.add_toast (active_toast); }
    private Adw.HeaderBar header;
    private Adw.ViewStack stack;
    private VideoLibraryView library_view;
    private VideoPlayerView player_view;
    private TimelineEditorView editor_view;
    private Gtk.Box status_bar;
    private Gtk.ProgressBar progress_bar;
    private Gtk.Label progress_label;

    public CineStudioWindow (Adw.Application app) {
        Object (application: app, title: "CineStudio", default_width: 980, default_height: 620);
        set_size_request (860, 540);
        Timeout.add (280, () => { maximize (); return false; });
        load_css ();
        apply_theme ();
        toast_overlay = new Adw.ToastOverlay ();
        var toolbar = new Adw.ToolbarView ();
        header = new Adw.HeaderBar ();
        stack = new Adw.ViewStack ();
        library_view = new VideoLibraryView ();
        player_view = new VideoPlayerView ();
        editor_view = new TimelineEditorView ();
        library_view.notify_msg.connect ((m) => toast_overlay.add_toast (new Adw.Toast (Markup.escape_text (m)) { timeout = 1 }));
        editor_view.notify_msg.connect ((m) => push_toast (m));
        library_view.open_playlist_in_player.connect ((items, idx) => { stack.visible_child_name = "player"; player_view.set_playlist (items, idx); });
        library_view.send_to_timeline.connect ((items) => { editor_view.add_clips_from_library (items); toast_overlay.add_toast (new Adw.Toast (@"Added $(items.length) clip(s) to Timeline")); stack.visible_child_name = "editor"; });
        player_view.current_item_changed.connect ((it) => library_view.focus_item (it));
        player_view.toggle_fullscreen.connect (toggle_fs);
        player_view.return_to_library.connect (() => { if (fullscreened) toggle_fs (); stack.visible_child_name = "library"; });
        player_view.send_item_to_timeline.connect ((it) => { if (fullscreened) toggle_fs (); editor_view.add_clips_from_library ({ it }); toast_overlay.add_toast (new Adw.Toast (@"Added $(it.file_name) to Timeline")); stack.visible_child_name = "editor"; });
        notify["fullscreened"].connect (() => { header.visible = !fullscreened; player_view.set_fullscreen_mode (fullscreened); });
        stack.notify["visible-child-name"].connect (() => {
            if (stack.visible_child_name == "player" && !player_view.has_loaded_media ()) library_view.open_current_or_first_in_player ();
            else if (stack.visible_child_name != "player") player_view.stop ();
            if (stack.visible_child_name != "editor") editor_view.stop ();
        });
        stack.add_titled_with_icon (library_view, "library", "Video Library", "folder-videos-symbolic");
        stack.add_titled_with_icon (player_view, "player", "Video Player", "media-playback-start-symbolic");
        stack.add_titled_with_icon (editor_view, "editor", "Timeline Editor", "video-x-generic-symbolic");
        var title_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        title_box.append (new Adw.ViewSwitcher () { stack = stack, policy = Adw.ViewSwitcherPolicy.WIDE });
        var proj_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) { valign = Gtk.Align.CENTER };
        proj_box.add_css_class ("project-badge");
        proj_box.append (new Gtk.Image.from_icon_name ("folder-videos-symbolic"));
        var proj_lbl = new Gtk.Label ("Untitled Project") { ellipsize = Pango.EllipsizeMode.END, max_width_chars = 32 };
        proj_box.append (proj_lbl);
        title_box.append (proj_box);
        editor_view.project_title_changed.connect ((t) => { proj_lbl.label = t; });
        header.set_title_widget (title_box);
        header.pack_end (build_menu_button ());
        toolbar.add_top_bar (header);
        toolbar.set_content (stack);
        status_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10) { margin_start = 12, margin_end = 12, margin_top = 4, margin_bottom = 4, visible = false };
        progress_label = new Gtk.Label ("") { xalign = 0.0f };
        progress_label.add_css_class ("caption");
        progress_bar = new Gtk.ProgressBar () { hexpand = true, valign = Gtk.Align.CENTER };
        status_bar.append (progress_label); status_bar.append (progress_bar);
        toolbar.add_bottom_bar (status_bar);
        MediaScanner.on_progress = (done, total) => {
            if (total <= 0 || done >= total) status_bar.visible = false;
            else { status_bar.visible = true; progress_label.label = @"Thumbnails / Metadata: $(done) / $(total)"; progress_bar.fraction = (double) done / (double) total; }
        };
        FileOps.on_transfer_progress = (done, total, lbl) => {
            if (total <= 0) status_bar.visible = false;
            else { status_bar.visible = true; progress_label.label = @"$(lbl): $(done) / $(total)"; progress_bar.fraction = (double) done / (double) total; }
        };
        TimelineEditorView.on_timeline_progress = (done, total, lbl) => {
            if (total <= 0) status_bar.visible = false;
            else { status_bar.visible = true; progress_label.label = @"$(lbl): $(done) / $(total)"; progress_bar.fraction = (double) done / (double) total; }
        };
        toast_overlay.set_child (toolbar);
        set_content (toast_overlay);
        setup_keys ();
    }

    private void toggle_fs () { bool next = !fullscreened; if (next) fullscreen (); else unfullscreen (); header.visible = !next; player_view.set_fullscreen_mode (next); }
    private Gtk.MenuButton build_menu_button () {
        var cfg = AppConfig.get_default ();
        var menu = new Menu ();
        var theme_sec = new Menu ();
        theme_sec.append ("System Theme", "win.theme('system')");
        theme_sec.append ("Dark Theme", "win.theme('dark')");
        theme_sec.append ("Light Theme", "win.theme('light')");
        menu.append_section ("Appearance", theme_sec);
        var hw_sec = new Menu ();
        hw_sec.append ("Hardware Acceleration: Auto (GPU)", "win.hw('auto')");
        hw_sec.append ("Hardware Acceleration: CPU Only", "win.hw('cpu')");
        menu.append_section ("Processing", hw_sec);
        var help_sec = new Menu ();
        help_sec.append ("Keyboard Shortcuts & Help", "win.help");
        menu.append_section (null, help_sec);
        var act_help = new SimpleAction ("help", null);
        act_help.activate.connect (() => { new HelpDialog (this).present (); });
        add_action (act_help);
        var act_theme = new SimpleAction.stateful ("theme", VariantType.STRING, new Variant.string (cfg.theme));
        act_theme.activate.connect ((p) => { cfg.theme = p.get_string (); act_theme.set_state (p); cfg.save (); apply_theme (); });
        add_action (act_theme);
        var act_hw = new SimpleAction.stateful ("hw", VariantType.STRING, new Variant.string (cfg.hw_accel));
        act_hw.activate.connect ((p) => { cfg.hw_accel = p.get_string (); act_hw.set_state (p); cfg.save (); toast_overlay.add_toast (new Adw.Toast ("Processing mode: " + cfg.hw_accel.up ())); });
        add_action (act_hw);
        return new Gtk.MenuButton () { icon_name = "open-menu-symbolic", menu_model = menu, tooltip_text = "Main Menu" };
    }

    private void apply_theme () {
        string t = AppConfig.get_default ().theme;
        var sm = Adw.StyleManager.get_default ();
        if (t == "dark") sm.color_scheme = Adw.ColorScheme.FORCE_DARK;
        else if (t == "light") sm.color_scheme = Adw.ColorScheme.FORCE_LIGHT;
        else sm.color_scheme = Adw.ColorScheme.DEFAULT;
    }

    private void load_css () {
        var css = new Gtk.CssProvider ();
        string p = Path.build_filename ("data", "style.css");
        if (!FileUtils.test (p, FileTest.EXISTS)) p = "/usr/share/cinestudio/style.css";
        if (FileUtils.test (p, FileTest.EXISTS)) css.load_from_path (p);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
    }

    private void setup_keys () {
        var kc = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        kc.key_pressed.connect ((keyval, keycode, state) => {
            if (get_focus () is Gtk.Editable) return false;
            if (keyval == Gdk.Key.F11) { toggle_fs (); return true; }
            if (stack.visible_child_name == "player") {
                player_view.notify_activity ();
                if (keyval == Gdk.Key.Escape) { if (fullscreened) { unfullscreen (); header.visible = true; player_view.set_fullscreen_mode (false); } player_view.stop (); stack.visible_child_name = "library"; return true; }
                bool shift = (state & Gdk.ModifierType.SHIFT_MASK) != 0;
                if (keyval == Gdk.Key.space || keyval == Gdk.Key.k || keyval == Gdk.Key.K) { player_view.toggle_play (); return true; }
                if (keyval == Gdk.Key.j || keyval == Gdk.Key.J) { player_view.step_speed (-1); return true; }
                if (keyval == Gdk.Key.l || keyval == Gdk.Key.L) { player_view.step_speed (1); return true; }
                if (keyval == Gdk.Key.m || keyval == Gdk.Key.M) { player_view.toggle_mute (); return true; }
                if (keyval == Gdk.Key.Page_Up) { player_view.play_prev (); return true; }
                if (keyval == Gdk.Key.Page_Down) { player_view.play_next (); return true; }
                if (keyval == Gdk.Key.Left) { player_view.seek_relative (shift ? -1.0 : -5.0); return true; }
                if (keyval == Gdk.Key.Right) { player_view.seek_relative (shift ? 1.0 : 5.0); return true; }
            } else if (stack.visible_child_name == "editor") {
                bool ctrl = (state & Gdk.ModifierType.CONTROL_MASK) != 0;
                bool shift = (state & Gdk.ModifierType.SHIFT_MASK) != 0;
                if (ctrl && (keyval == Gdk.Key.z || keyval == Gdk.Key.Z)) { if (shift) editor_view.redo_action (); else editor_view.undo_action (); return true; }
                if (ctrl && (keyval == Gdk.Key.y || keyval == Gdk.Key.Y)) { editor_view.redo_action (); return true; }
                if (keyval == Gdk.Key.space || keyval == Gdk.Key.k || keyval == Gdk.Key.K) { editor_view.toggle_play (); return true; }
                if (keyval == Gdk.Key.j || keyval == Gdk.Key.J) { editor_view.step_preview_rate (-1); return true; }
                if (keyval == Gdk.Key.l || keyval == Gdk.Key.L) { editor_view.step_preview_rate (1); return true; }
                if (keyval == Gdk.Key.Left) { editor_view.seek_relative (shift ? -0.04 : -1.0); return true; }
                if (keyval == Gdk.Key.Right) { editor_view.seek_relative (shift ? 0.04 : 1.0); return true; }
                if (keyval == Gdk.Key.s || keyval == Gdk.Key.S) { editor_view.split_at_playhead (); return true; }
                if (keyval == Gdk.Key.Delete) { if ((state & Gdk.ModifierType.SHIFT_MASK) != 0) editor_view.ripple_delete_selected_clip (); else editor_view.delete_selected_clip (); return true; }
            }
            return false;
        });
        (this as Gtk.Widget).add_controller (kc);
    }
}

public class CineStudioApp : Adw.Application {
    public CineStudioApp () { Object (application_id: "io.github.jrknov.CineStudio", flags: ApplicationFlags.DEFAULT_FLAGS); }
    protected override void activate () { new CineStudioWindow (this).present (); }
}

int main (string[] args) {
    CrashHandler.install ();
    Gst.init (ref args);
    GES.init ();
    return new CineStudioApp ().run (args);
}
