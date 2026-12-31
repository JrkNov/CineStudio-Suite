project('cinestudio', ['c', 'vala'], version: '0.1.0', default_options: ['warning_level=2'])

deps = [
  dependency('gtk4'),
  dependency('libadwaita-1'),
  dependency('gstreamer-1.0'),
  dependency('gst-editing-services-1.0'),
]

executable('cinestudio',
  'src/main.vala',
  dependencies: deps,
  install: true
)
