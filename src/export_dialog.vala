public class ExportDialog : Adw.Window {
    private TimelineProject project;
    private Gtk.DropDown format_dd;
    private Gtk.DropDown res_dd;
    private Gtk.DropDown fps_dd;
    private Gtk.DropDown qual_dd;
    private Gtk.DropDown hw_dd;
    private Gtk.Entry path_entry;
    private Gtk.Button browse_btn;
    private Gtk.ProgressBar progress_bar;
    private Gtk.Label status_label;
    private Gtk.Button cancel_btn;
    private Gtk.Button export_btn;
    private Gtk.Button open_btn;

    private GES.Pipeline? render_pipe = null;
    private GES.Timeline? render_tl = null;
    private uint poll_timer_id = 0;
    private bool is_exporting = false;
    private string exported_file = "";
    private int64 export_start_us = 0;

    public ExportDialog (Gtk.Window parent, TimelineProject proj) {
        Object (transient_for: parent, modal: true, title: "Export Video", default_width: 540, default_height: 490);
        project = proj;
        var cfg = AppConfig.get_default ();

        var toolbar = new Adw.ToolbarView ();
        toolbar.add_top_bar (new Adw.HeaderBar ());

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10) {
            margin_start = 18, margin_end = 18, margin_top = 12, margin_bottom = 16
        };

        box.append (make_row ("Container & Codec",
            format_dd = new Gtk.DropDown.from_strings ({
                "MP4 (H.264 + AAC)",
                "MKV (H.265 / HEVC + AAC)",
                "WebM (VP9 + Opus)"
            })));

        box.append (make_row ("Resolution",
            res_dd = new Gtk.DropDown.from_strings ({
                "1920 × 1080 (Full HD)",
                "3840 × 2160 (4K UHD)",
                "1280 × 720 (HD)"
            })));

        box.append (make_row ("Frame Rate",
            fps_dd = new Gtk.DropDown.from_strings ({
                "30 fps",
                "60 fps",
                "25 fps"
            })));

        box.append (make_row ("Quality Preset",
            qual_dd = new Gtk.DropDown.from_strings ({
                "High (Archival)",
                "Medium (Standard)",
                "Compact (Web)"
            })));

        hw_dd = new Gtk.DropDown.from_strings ({
            "Auto GPU (NVENC / VAAPI)",
            "CPU Only (Software)"
        });
        hw_dd.selected = (cfg.hw_accel == "cpu") ? 1 : 0;
        box.append (make_row ("Hardware Acceleration", hw_dd));

        box.append (new Gtk.Label ("<b>Output File</b>") { use_markup = true, xalign = 0.0f, margin_top = 4 });
        var file_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        string def_dir = (project.project_path != "") ? Path.get_dirname (project.project_path) : cfg.last_folder;
        string base_name = (project.project_path != "") ? Path.get_basename (project.project_path) : "CineStudio_Export";
        int dot = base_name.last_index_of_char ('.');
        if (dot > 0) base_name = base_name.substring (0, dot);
        path_entry = new Gtk.Entry () {
            text = Path.build_filename (def_dir, base_name + ".mp4"),
            hexpand = true
        };
        browse_btn = new Gtk.Button.with_label ("Browse...");
        browse_btn.clicked.connect (choose_output_file);
        file_row.append (path_entry);
        file_row.append (browse_btn);
        box.append (file_row);

        format_dd.notify["selected"].connect (sync_extension_with_format);

        progress_bar = new Gtk.ProgressBar () { show_text = true, margin_top = 8 };
        box.append (progress_bar);

        status_label = new Gtk.Label ("Ready to export") { xalign = 0.0f, wrap = true };
        status_label.add_css_class ("caption");
        status_label.add_css_class ("dim-label");
        box.append (status_label);

        var btn_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8) { halign = Gtk.Align.END, margin_top = 8 };
        cancel_btn = new Gtk.Button.with_label ("Close");
        cancel_btn.clicked.connect (on_cancel_clicked);

        open_btn = new Gtk.Button.with_label ("Open Exported Video") { visible = false };
        open_btn.clicked.connect (open_exported_video);

        export_btn = new Gtk.Button.with_label ("Start Export");
        export_btn.add_css_class ("suggested-action");
        export_btn.clicked.connect (start_export);

        btn_box.append (cancel_btn);
        btn_box.append (open_btn);
        btn_box.append (export_btn);
        box.append (btn_box);

        toolbar.set_content (box);
        set_content (toolbar);

        close_request.connect (() => {
            if (is_exporting) abort_pipeline (true);
            return false;
        });
    }
    private Gtk.Widget make_row (string label_txt, Gtk.Widget control) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var lbl = new Gtk.Label (label_txt) { width_request = 185, xalign = 0.0f };
        control.hexpand = true;
        row.append (lbl);
        row.append (control);
        return row;
    }

    private string current_ext () {
        if (format_dd.selected == 1) return ".mkv";
        if (format_dd.selected == 2) return ".webm";
        return ".mp4";
    }

    private void sync_extension_with_format () {
        string p = path_entry.text.strip ();
        if (p == "") return;
        string ext = current_ext ();
        int dot = p.last_index_of_char ('.');
        int slash = p.last_index_of_char ('/');
        if (dot > slash && dot > 0) path_entry.text = p.substring (0, dot) + ext;
        else path_entry.text = p + ext;
    }

    private void choose_output_file () {
        var dlg = new Gtk.FileDialog () {
            title = "Select Export Destination",
            initial_name = Path.get_basename (path_entry.text.strip ())
        };
        dlg.save.begin (this, null, (obj, res) => {
            try {
                var f = dlg.save.end (res);
                if (f != null && f.get_path () != null) {
                    path_entry.text = f.get_path ();
                    sync_extension_with_format ();
                }
            } catch (Error e) {}
        });
    }

    private void set_controls_sensitive (bool sens) {
        format_dd.sensitive = sens;
        res_dd.sensitive = sens;
        fps_dd.sensitive = sens;
        qual_dd.sensitive = sens;
        hw_dd.sensitive = sens;
        path_entry.sensitive = sens;
        browse_btn.sensitive = sens;
        export_btn.sensitive = sens;
    }

    private int target_width () {
        if (res_dd.selected == 1) return 3840;
        if (res_dd.selected == 2) return 1280;
        return 1920;
    }

    private int target_height () {
        if (res_dd.selected == 1) return 2160;
        if (res_dd.selected == 2) return 720;
        return 1080;
    }

    private int target_fps () {
        if (fps_dd.selected == 1) return 60;
        if (fps_dd.selected == 2) return 25;
        return 30;
    }

    private uint target_bitrate_kbps () {
        int w = target_width ();
        uint base_kbps = (w >= 3840) ? 28000 : ((w >= 1920) ? 10000 : 5000);
        if (qual_dd.selected == 0) return (uint) (base_kbps * 1.6);
        if (qual_dd.selected == 2) return (uint) (base_kbps * 0.55);
        return base_kbps;
    }

    private static bool probe_encoder_works (string name) {
        var el = Gst.ElementFactory.make (name, null);
        if (el == null) return false;
        var ret = el.set_state (Gst.State.READY);
        el.set_state (Gst.State.NULL);
        return (ret != Gst.StateChangeReturn.FAILURE);
    }

    private static void set_factory_rank (string name, uint rank) {
        var f = Gst.ElementFactory.find (name);
        if (f != null) f.set_rank (rank);
    }

    private Gst.PbUtils.EncodingContainerProfile build_encoding_profile (int w, int h, int fps, bool want_gpu, out string enc_desc) {
        int fmt = (int) format_dd.selected;
        uint kbps = target_bitrate_kbps ();

        string[] gpu_encs = { "nvh264enc", "nvh265enc", "vah264enc", "vah265enc", "vaapih264enc", "vaapih265enc" };
        bool gpu_ok = false;
        if (want_gpu && fmt != 2) {
            string probe_name = (fmt == 1) ? "nvh265enc" : "nvh264enc";
            if (probe_encoder_works (probe_name)) {
                gpu_ok = true;
                set_factory_rank (probe_name, Gst.Rank.PRIMARY + 50);
            }
        }
        if (!gpu_ok) {
            foreach (var g in gpu_encs) set_factory_rank (g, Gst.Rank.NONE);
            set_factory_rank ("x264enc", Gst.Rank.PRIMARY + 20);
            set_factory_rank ("x265enc", Gst.Rank.PRIMARY + 20);
        }

        string mux_caps = "video/quicktime,variant=iso";
        string v_caps_str = "video/x-h264";
        string a_caps_str = "audio/mpeg,mpegversion=4";
        if (fmt == 1) {
            mux_caps = "video/x-matroska";
            v_caps_str = "video/x-h265";
            enc_desc = gpu_ok ? "H.265 NVENC (GPU)" : "H.265 x265 (CPU)";
        } else if (fmt == 2) {
            mux_caps = "video/webm";
            v_caps_str = "video/x-vp9";
            a_caps_str = "audio/x-opus";
            enc_desc = "VP9 (CPU)";
        } else {
            enc_desc = gpu_ok ? "H.264 NVENC (GPU)" : "H.264 x264 (CPU)";
        }

        var container = new Gst.PbUtils.EncodingContainerProfile ("cinestudio-export", null, Gst.Caps.from_string (mux_caps), null);
        var v_prof = new Gst.PbUtils.EncodingVideoProfile (Gst.Caps.from_string (v_caps_str), null, null, 1);

        if (!gpu_ok) {
            var v_preset = new Gst.Structure.empty ("encoder-props");
            if (fmt == 0 || fmt == 1) {
                v_preset.set_value ("bitrate", kbps);
                v_preset.set_value ("speed-preset", "medium");
            } else if (fmt == 2) {
                v_preset.set_value ("target-bitrate", (int) (kbps * 1000));
                v_preset.set_value ("deadline", (int64) 1);
                v_preset.set_value ("cpu-used", 4);
            }
            v_prof.set_element_properties ((owned) v_preset);
        }

        var a_prof = new Gst.PbUtils.EncodingAudioProfile (Gst.Caps.from_string (a_caps_str), null, null, 1);
        container.add_profile ((owned) v_prof);
        container.add_profile ((owned) a_prof);
        return container;
    }
    private void start_export () {
        if (project.clips.size == 0) {
            status_label.label = "Timeline is empty — add clips before exporting.";
            return;
        }
        sync_extension_with_format ();
        string out_path = path_entry.text.strip ();
        if (out_path == "") {
            status_label.label = "Please choose a valid output file path.";
            return;
        }
        DirUtils.create_with_parents (Path.get_dirname (out_path), 0755);

        int w = target_width ();
        int h = target_height ();
        int fps = target_fps ();
        bool use_gpu = (hw_dd.selected == 0);

        string enc_desc;
        var profile = build_encoding_profile (w, h, fps, use_gpu, out enc_desc);

        render_tl = new GES.Timeline.audio_video ();
        render_tl.set_auto_transition (true);
        foreach (var tr in render_tl.get_tracks ()) {
            if (tr.track_type == GES.TrackType.VIDEO) {
                tr.set_restriction_caps (Gst.Caps.from_string (@"video/x-raw,format=RGBA,width=$(w),height=$(h),framerate=$(fps)/1"));
            } else if (tr.track_type == GES.TrackType.AUDIO) {
                tr.set_restriction_caps (Gst.Caps.from_string ("audio/x-raw,rate=48000,channels=2"));
            }
        }
        render_tl.append_layer ();
        render_tl.append_layer ();
        render_tl.append_layer ();

        var layers = render_tl.get_layers ();
        var l_v2 = layers.nth_data (0);
        var l_v1 = layers.nth_data (1);
        var l_a1 = layers.nth_data (2);

        foreach (var c in project.clips) {
            if (!FileUtils.test (c.file_path, FileTest.EXISTS)) continue;
            try {
                string uri = Filename.to_uri (c.file_path);
                GES.UriClip? clip = null;
                try {
                    var asset = new GES.UriClipAsset.request_sync (uri);
                    if (asset != null) clip = asset.extract () as GES.UriClip;
                } catch (Error ae) {}
                if (clip == null) clip = new GES.UriClip (uri);
                if (clip == null) continue;
                clip.set_start ((Gst.ClockTime) (c.start_sec * Gst.SECOND));
                clip.set_inpoint ((Gst.ClockTime) (c.in_point_sec * Gst.SECOND));
                clip.set_duration ((Gst.ClockTime) (c.duration_sec * Gst.SECOND));
                if (c.track_index == 0) l_v2.add_clip (clip);
                else if (c.track_index == 2) l_a1.add_clip (clip);
                else l_v1.add_clip (clip);
                FilterEngine.apply_clip_filters (clip, c, w, h);
            } catch (Error e) {}
        }
        render_tl.commit ();

        foreach (var layer in layers) {
            foreach (var gc in layer.get_clips ()) {
                var tr_clip = gc as GES.TransitionClip;
                if (tr_clip != null) {
                    string tname = "crossfade";
                    foreach (var mc in project.clips) {
                        if ((double) tr_clip.start >= mc.start_sec * Gst.SECOND - 0.1 * Gst.SECOND &&
                            (double) (tr_clip.start + tr_clip.duration) <= mc.end_sec () * Gst.SECOND + 0.1 * Gst.SECOND) {
                            tname = mc.transition_type; break;
                        }
                    }
                    var vtype = GES.VideoStandardTransitionType.CROSSFADE;
                    if (tname == "wipe_lr") vtype = GES.VideoStandardTransitionType.BAR_WIPE_LR;
                    else if (tname == "wipe_tb") vtype = GES.VideoStandardTransitionType.BAR_WIPE_TB;
                    else if (tname == "iris") vtype = GES.VideoStandardTransitionType.BOX_WIPE_TL;
                    else if (tname == "clock") vtype = GES.VideoStandardTransitionType.CLOCK_CW12;
                    tr_clip.vtype = vtype;
                }
            }
        }

        render_pipe = new GES.Pipeline ();
        render_pipe.set_timeline (render_tl);
        try {
            string out_uri = Filename.to_uri (out_path);
            if (!render_pipe.set_render_settings (out_uri, profile)) {
                status_label.label = "Failed to configure GStreamer render settings.";
                abort_pipeline (false);
                return;
            }
        } catch (Error e) {
            status_label.label = @"Invalid output path: $(e.message)";
            abort_pipeline (false);
            return;
        }
        render_pipe.set_mode (GES.PipelineFlags.RENDER);

        var bus = render_pipe.get_bus ();
        bus.add_watch (Priority.DEFAULT, (b, msg) => {
            if (msg.type == Gst.MessageType.EOS) {
                finish_export (true, "Export completed successfully!");
                return false;
            } else if (msg.type == Gst.MessageType.ERROR) {
                Error err;
                string dbg;
                msg.parse_error (out err, out dbg);
                printerr ("Export GStreamer Error: %s\nDebug: %s\n", err.message, dbg ?? "");
                finish_export (false, @"Export error: $(err.message)");
                return false;
            }
            return true;
        });

        is_exporting = true;
        exported_file = out_path;
        export_start_us = get_monotonic_time ();
        open_btn.visible = false;
        set_controls_sensitive (false);
        cancel_btn.label = "Cancel";
        progress_bar.fraction = 0.0;
        status_label.label = @"Rendering $(w)×$(h) @ $(fps)fps using $(enc_desc)...";

        render_pipe.set_state (Gst.State.PLAYING);
        poll_timer_id = Timeout.add (150, poll_render_progress);
    }

    private bool poll_render_progress () {
        if (!is_exporting || render_pipe == null) return false;
        int64 pos = 0, dur = 0;
        if (render_pipe.query_position (Gst.Format.TIME, out pos)) {
            render_pipe.query_duration (Gst.Format.TIME, out dur);
            double total_s = (dur > 0) ? ((double) dur / Gst.SECOND) : project.total_duration ();
            if (total_s <= 0.1) total_s = 1.0;
            double cur_s = (double) pos / Gst.SECOND;
            double frac = (cur_s / total_s).clamp (0.0, 0.999);
            progress_bar.fraction = frac;

            double elapsed_s = (get_monotonic_time () - export_start_us) / 1000000.0;
            string eta_str = "";
            if (frac > 0.03 && elapsed_s > 0.5) {
                int rem = (int) Math.round ((elapsed_s / frac) - elapsed_s);
                eta_str = " • ETA %02d:%02d".printf (rem / 60, rem % 60);
            }
            status_label.label = "Rendering: %02d:%02d / %02d:%02d (%.0f%%)%s".printf (
                (int) cur_s / 60, (int) cur_s % 60,
                (int) total_s / 60, (int) total_s % 60,
                frac * 100.0, eta_str
            );
        }
        return true;
    }

    private void finish_export (bool success, string message) {
        if (poll_timer_id != 0) { Source.remove (poll_timer_id); poll_timer_id = 0; }
        if (render_pipe != null) {
            render_pipe.set_state (Gst.State.NULL);
            render_pipe = null;
        }
        render_tl = null;
        is_exporting = false;
        set_controls_sensitive (true);
        cancel_btn.label = "Close";
        status_label.label = message;
        if (success) {
            progress_bar.fraction = 1.0;
            open_btn.visible = true;
        } else if (exported_file != "" && FileUtils.test (exported_file, FileTest.EXISTS)) {
            FileUtils.unlink (exported_file);
        }
    }

    private void abort_pipeline (bool remove_partial) {
        if (poll_timer_id != 0) { Source.remove (poll_timer_id); poll_timer_id = 0; }
        if (render_pipe != null) {
            render_pipe.set_state (Gst.State.NULL);
            render_pipe = null;
        }
        render_tl = null;
        is_exporting = false;
        if (remove_partial && exported_file != "" && FileUtils.test (exported_file, FileTest.EXISTS)) {
            FileUtils.unlink (exported_file);
        }
    }

    private void on_cancel_clicked () {
        if (is_exporting) {
            abort_pipeline (true);
            set_controls_sensitive (true);
            cancel_btn.label = "Close";
            progress_bar.fraction = 0.0;
            status_label.label = "Export cancelled.";
        } else {
            close ();
        }
    }

    private void open_exported_video () {
        if (exported_file == "" || !FileUtils.test (exported_file, FileTest.EXISTS)) return;
        var launcher = new Gtk.FileLauncher (File.new_for_path (exported_file));
        launcher.launch.begin (this, null, (obj, res) => {
            try { launcher.launch.end (res); } catch (Error e) {}
        });
    }
}
