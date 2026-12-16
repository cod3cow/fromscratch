project('fromscratch', ['c', 'vala'],
  version: '2.0.0',
  meson_version: '>= 1.3',
  default_options: ['buildtype=debug'])

gnome = import('gnome')
i18n = import('i18n')
gettext_package = meson.project_name()
add_project_arguments('-DGETTEXT_PACKAGE="@0@"'.format(gettext_package), language: 'c')

gio = dependency('gio-2.0', version: '>= 2.66')
gtk = dependency('gtk4', version: '>= 4.14')
adwaita = dependency('libadwaita-1', version: '>= 1.6')
gtksourceview = dependency('gtksourceview-5')
json = dependency('json-glib-1.0')
math = meson.get_compiler('c').find_library('m')
fontconfig = dependency('fontconfig')
pangocairo = dependency('pangocairo')
gtk_x11 = dependency('gtk4-x11', required: false)
x11 = dependency('x11', required: false)
platform_deps = [fontconfig, pangocairo]
if gtk_x11.found() and x11.found()
  platform_deps += [gtk_x11, x11]
endif

config = configuration_data()
config.set_quoted('FROMSCRATCH_VERSION', meson.project_version())
config.set_quoted('FROMSCRATCH_LOCALEDIR', get_option('prefix') / get_option('localedir'))
config.set10('FROMSCRATCH_DEV', get_option('buildtype') == 'debug')
config.set10('FROMSCRATCH_X11', gtk_x11.found() and x11.found())
configure_file(output: 'config.h', configuration: config)
subdir('po')

resources = gnome.compile_resources('fromscratch-resources', 'resources.gresource.xml',
  source_dir: ['../shared', '../resources', '.'],
  c_name: 'fromscratch')

note_store = files('src/note-store.vala', 'src/fold-document.vala', 'src/preferences.vala')
navigation = files('src/jump-to-line.vala', 'src/note-search.vala')
line_editing = files('src/line-editing.vala')
platform = static_library('fromscratch-platform', 'src/platform.c',
  dependencies: [gtk] + platform_deps)

executable('fromscratch',
  ['src/main.vala', 'src/editor.vala', 'src/editor-search.vala', 'src/autosave.vala',
   'src/folding-view.vala', 'src/window-placement.vala', 'src/platform.vala',
   navigation, line_editing, note_store, resources],
  vala_args: ['--pkg=posix'],
  include_directories: include_directories('src'),
  dependencies: [gio, gtk, adwaita, gtksourceview, json, math],
  link_with: platform,
  install: true)

note_store_test = executable('note-store-test',
  ['tests/note-store-test.vala', note_store, navigation, line_editing],
  vala_args: ['--pkg=posix'],
  dependencies: [gio, gtk, gtksourceview, json, math])
test('note-store', note_store_test,
  args: [meson.current_source_dir() / '../shared/fixtures/data',
         meson.current_source_dir() / '../shared/fixtures/cases.json'])

app_id = 'eco.schmidt.FromScratch'
data_dir = get_option('datadir')
install_data('data' / (app_id + '.desktop'), install_dir: data_dir / 'applications')
install_data('data' / (app_id + '.metainfo.xml'), install_dir: data_dir / 'metainfo')
install_data('../resources/icon.svg', rename: app_id + '.svg',
  install_dir: data_dir / 'icons/hicolor/scalable/apps')
install_data('../LICENSE', '../shared/fonts/OFL.txt', install_dir: data_dir / 'licenses/fromscratch')
