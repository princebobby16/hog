import 'dart:convert';
import 'dart:io';

import 'app_group.dart';
import 'known_apps.dart';

/// The apps to close for focus mode, remembered between runs by name.
class FocusList {
  /// Without a [file], the choices last only until hog quits.
  FocusList([this._file]) {
    try {
      final saved = jsonDecode(_file?.readAsStringSync() ?? '[]');
      names = {...(saved as List).whereType<String>()};
    } on Object {
      // No file yet, or a damaged one: start with nothing chosen.
    }
  }

  /// The user's own list, in their roaming app data.
  factory FocusList.saved() {
    final folder = Platform.environment['APPDATA'];
    return FocusList(folder == null ? null : File('$folder\\hog\\focus.json'));
  }

  final File? _file;
  Set<String> names = {};

  /// Adds the name, or removes it if it was there. Returns whether it was saved.
  bool toggle(String name) {
    if (!names.remove(name)) names.add(name);
    try {
      _file
        ?..parent.createSync(recursive: true)
        ..writeAsStringSync(jsonEncode([...names]..sort()));
      return true;
    } on FileSystemException {
      return false;
    }
  }
}

/// Programs focus mode never offers. Windows, the sound, the antivirus or the
/// network would stop working properly, and closing them frees no attention.
/// They can still be ended one at a time from the main screen.
const _neverOffered = {
  // Windows
  'applicationframehost', 'audiodg', 'backgroundtaskhost', 'conhost', //
  'crossdeviceservice', 'ctfmon', 'dllhost', 'explorer', 'fontdrvhost',
  'lockapp', 'memory compression', 'registry', 'runtimebroker',
  'searchfilterhost', 'searchhost', 'searchindexer', 'searchprotocolhost',
  'shellexperiencehost', 'sihost', 'spoolsv', 'startmenuexperiencehost',
  'taskhostw', 'textinputhost', 'vmms', 'widgetservice', 'wmiprvse',
  'wudfhost', 'vmmemwsl', 'wslservice',
  // Security and remote access
  'egui', 'eguiproxy', 'ekrn', 'eraagent', 'msmpeng', 'openvpnserv',
  'scgui', 'securityhealthservice', 'securityhealthsystray', 'smartscreen',
  'tailscale-ipn', 'tailscaled', 'vncserver',
  // Hardware
  'dax3api', 'intelaudioservice', 'lmgrd', 'rtkauduservice64',
};

bool offeredForFocus(AppGroup app) =>
    app.kind == AppKind.app &&
    !app.procs.any(
      (p) => _neverOffered.contains(withoutExe(p.name).toLowerCase()),
    );

/// "Chrome", "Chrome and Slack", or "Chrome, Slack and 3 more".
String joinNames(Iterable<String> names) => switch ([...names]..sort()) {
  [] => '',
  [final a] => a,
  [final a, final b] => '$a and $b',
  [final a, final b, final c] => '$a, $b and $c',
  [final a, final b, ...final rest] => '$a, $b and ${rest.length} more',
};
