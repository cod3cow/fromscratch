project('fromscratch', ['c', 'vala'],
  version: '2.0.0',
  meson_version: '>= 1.3',
  default_options: ['buildtype=debug'])

gnome = import('gnome')
gio = dependency('gio-2.0', version: '>= 2.66')
gtk = dependency('gtk4', version: '>= 4.14')
adwaita = dependency('libadwaita-1', version: '>= 1.6')
gtksourceview = dependency('gtksourceview-5')
json = dependency('json-glib-1.0')

config = configuration_data()
config.set_quoted('FROMSCRATCH_VERSION', meson.project_version())
config.set10('FROMSCRATCH_DEV', get_option('buildtype') == 'debug')
configure_file(output: 'config.h', configuration: config)

resources = gnome.compile_resources('fromscratch-resources', 'resources.gresource.xml',
  source_dir: '../shared',
  c_name: 'fromscratch')

note_store = files('src/note-store.vala', 'src/fold-document.vala')

executable('fromscratch',
  ['src/main.vala', 'src/editor.vala', 'src/autosave.vala', 'src/folding-view.vala', note_store, resources],
  vala_args: ['--pkg=posix'],
  dependencies: [gio, gtk, adwaita, gtksourceview, json],
  install: true)

note_store_test = executable('note-store-test',
  ['tests/note-store-test.vala', note_store],
  vala_args: ['--pkg=posix'],
  dependencies: [gio, gtk, json])
test('note-store', note_store_test,
  args: [meson.current_source_dir() / '../shared/fixtures/data',
         meson.current_source_dir() / '../shared/fixtures/cases.json'])
