project('cinestudio', ['c', 'vala'], version: '0.9.5', default_options: ['warning_level=2'])

cc = meson.get_compiler('c')
deps = [
  cc.find_library('m', required: true),
  dependency('gtk4'),
  dependency('libadwaita-1'),
  dependency('gee-0.8'),
  meson.get_compiler('vala').find_library('posix'),
  dependency('json-glib-1.0'),
  dependency('sqlite3'),
  dependency('gstreamer-1.0'),
  dependency('gstreamer-pbutils-1.0'), dependency('gstreamer-controller-1.0'),
  dependency('gst-editing-services-1.0'),
]

install_data('data/style.css', install_dir: join_paths(get_option('datadir'), 'cinestudio'))

executable('cinestudio',
  'src/main.vala', 'src/help_dialog.vala', 'src/crash_handler.vala', 'src/config.vala', 'src/video_item.vala',
  'src/database.vala', 'src/media_scanner.vala', 'src/video_card.vala',
  'src/file_ops.vala', 'src/sidebar_view.vala', 'src/batch_rename_dialog.vala',
  'src/library_view.vala', 'src/player_view.vala', 'src/timeline_model.vala', 'src/filter_engine.vala', 'src/filter_panel.vala', 'src/timeline_headers.vala', 'src/timeline_canvas.vala', 'src/proxy_manager.vala', 'src/export_dialog.vala', 'src/timeline_editor_view.vala',
  dependencies: deps,
  install: true
)
