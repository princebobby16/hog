/// What hog knows about a program, looked up by its file name without ".exe".
///
/// Each one has its own name, because hog ends everything that shares a name.
const knownApps = <String, ({String name, String what})>{
  // Browsers
  'chrome': (name: 'Chrome', what: "Google's web browser"),
  'firefox': (name: 'Firefox', what: "Mozilla's web browser"),
  'msedge': (name: 'Edge', what: "Microsoft's web browser"),
  'msedgewebview2': (
    name: 'Edge WebView',
    what: 'Shows web pages inside other apps',
  ),

  // Work and chat
  'acrobat': (name: 'Acrobat', what: 'Opens and edits PDF files'),
  'adobecollabsync': (
    name: 'Acrobat sync',
    what: 'Keeps shared Acrobat reviews up to date',
  ),
  'claude': (name: 'Claude', what: "Anthropic's AI assistant"),
  'excel': (name: 'Excel', what: 'Microsoft spreadsheets'),
  'ms-teams': (name: 'Teams', what: 'Microsoft chat and meetings'),
  'notion': (name: 'Notion', what: 'Notes and documents'),
  'officeclicktorun': (
    name: 'Office updater',
    what: 'Installs and updates Microsoft Office',
  ),
  'olk': (name: 'Outlook', what: 'Microsoft email and calendar'),
  'outlook': (name: 'Outlook', what: 'Microsoft email and calendar'),
  'powerpnt': (name: 'PowerPoint', what: 'Microsoft presentations'),
  'slack': (name: 'Slack', what: 'Team chat'),
  'spotify': (name: 'Spotify', what: 'Plays music'),
  'vlc': (name: 'VLC', what: 'Plays videos and music'),
  'winword': (name: 'Word', what: 'Microsoft documents'),

  // Files and sync
  'filecoauth': (
    name: 'OneDrive sharing',
    what: 'Lets several people edit an Office file at once',
  ),
  'onedrive': (name: 'OneDrive', what: 'Syncs your files to Microsoft'),
  'onedrive.sync.service': (
    name: 'OneDrive sync',
    what: 'Does the syncing for OneDrive',
  ),
  'quickshareservice': (
    name: 'Quick Share',
    what: 'Sends files to nearby devices',
  ),

  // Building software
  'adb': (
    name: 'Android Debug Bridge',
    what: 'Connects Android phones and emulators for testing',
  ),
  'bash': (name: 'Bash', what: 'Runs typed commands and scripts'),
  'cmd': (name: 'Command Prompt', what: 'Runs typed commands and scripts'),
  'code': (name: 'VS Code', what: 'A code editor'),
  'com.docker.backend': (
    name: 'Docker backend',
    what: 'Runs containers for Docker Desktop',
  ),
  'conhost': (
    name: 'Console windows',
    what: 'Shows the text for command line programs',
  ),
  'dart': (name: 'Dart', what: 'Runs Dart and Flutter tools'),
  'dartvm': (name: 'Dart VM', what: 'Runs Dart programs'),
  'devenv': (name: 'Visual Studio', what: "Microsoft's code editor"),
  'docker desktop': (
    name: 'Docker Desktop',
    what: 'The window for managing containers',
  ),
  'fsnotifier': (
    name: 'JetBrains file watcher',
    what: 'Tells JetBrains editors when files change',
  ),
  'goland64': (name: 'GoLand', what: 'A code editor for Go'),
  'harper-ls': (name: 'Harper', what: 'Checks grammar inside code editors'),
  'idea64': (name: 'IntelliJ IDEA', what: 'A code editor for Java and Kotlin'),
  'java': (name: 'Java', what: 'Runs Java programs and build tools'),
  'jetbrains-toolbox': (
    name: 'JetBrains Toolbox',
    what: 'Installs and updates JetBrains editors',
  ),
  'mongod': (name: 'MongoDB', what: 'A database'),
  'node': (name: 'Node.js', what: 'Runs JavaScript programs and tools'),
  'powershell': (name: 'PowerShell', what: 'Runs typed commands and scripts'),
  'pycharm64': (name: 'PyCharm', what: 'A code editor for Python'),
  'python': (name: 'Python', what: 'Runs Python programs'),
  'sqlwriter': (
    name: 'SQL Server backup helper',
    what: 'Lets Windows back up SQL Server databases',
  ),
  'studio64': (name: 'Android Studio', what: 'A code editor for Android apps'),
  'vmmemwsl': (
    name: 'Linux (WSL)',
    what: 'Memory used by Linux and Docker on Windows',
  ),
  'webstorm64': (name: 'WebStorm', what: 'A code editor for JavaScript'),
  'windowsterminal': (name: 'Terminal', what: 'A window for typed commands'),
  'wslservice': (name: 'WSL service', what: 'Runs Linux on Windows'),

  // Security and remote access
  'egui': (name: 'ESET window', what: 'The screens for ESET antivirus'),
  'eguiproxy': (name: 'ESET icon', what: 'Shows ESET near the clock'),
  'ekrn': (name: 'ESET antivirus', what: 'Protects you from malware'),
  'eraagent': (
    name: 'ESET management',
    what: 'Lets your IT team manage ESET on this computer',
  ),
  'msmpeng': (name: 'Microsoft Defender', what: 'Protects you from malware'),
  'openvpnserv': (name: 'OpenVPN', what: 'Runs OpenVPN connections'),
  'scgui': (
    name: 'Sophos Connect',
    what: 'The window for Sophos VPN connections',
  ),
  'securityhealthservice': (
    name: 'Windows Security',
    what: 'Checks that your protection is working',
  ),
  'securityhealthsystray': (
    name: 'Windows Security icon',
    what: 'Shows Windows Security near the clock',
  ),
  'smartscreen': (
    name: 'SmartScreen',
    what: 'Checks downloads and apps for known dangers',
  ),
  'tailscale-ipn': (name: 'Tailscale', what: 'The menu for Tailscale'),
  'tailscaled': (
    name: 'Tailscale network',
    what: 'Connects your devices privately',
  ),
  'vncserver': (
    name: 'VNC Server',
    what: 'Lets this screen be controlled from elsewhere',
  ),

  // Parts of Windows
  'applicationframehost': (
    name: 'App windows',
    what: 'Draws the frame around Microsoft Store apps',
  ),
  'audiodg': (name: 'Windows sound', what: 'Plays sound for every app'),
  'backgroundtaskhost': (
    name: 'Background tasks',
    what: 'Runs small jobs for apps you have closed',
  ),
  'crossdeviceservice': (
    name: 'Phone connection',
    what: 'Links your phone with Windows',
  ),
  'ctfmon': (name: 'Text input', what: 'Handles keyboards and languages'),
  'dllhost': (name: 'COM host', what: 'Runs shared parts of other programs'),
  'explorer': (name: 'File Explorer', what: 'Your files, desktop and taskbar'),
  'fontdrvhost': (name: 'Font driver', what: 'Draws fonts safely'),
  'lockapp': (name: 'Lock screen', what: 'The screen before you sign in'),
  'memory compression': (
    name: 'Memory Compression',
    what: 'Squeezes unused memory to make room',
  ),
  'registry': (name: 'Registry', what: 'Keeps Windows settings in memory'),
  'runtimebroker': (
    name: 'Runtime Broker',
    what: 'Checks what Microsoft Store apps may access',
  ),
  'searchfilterhost': (
    name: 'Search file reader',
    what: 'Reads files so Windows can search them',
  ),
  'searchhost': (name: 'Windows Search', what: 'The search box on the taskbar'),
  'searchindexer': (
    name: 'Search index',
    what: 'Keeps a list of your files so searches are fast',
  ),
  'searchprotocolhost': (
    name: 'Search file finder',
    what: 'Finds files for the search index',
  ),
  'shellexperiencehost': (
    name: 'Taskbar panels',
    what: 'Shows panels that open from the taskbar',
  ),
  'sihost': (name: 'Windows shell', what: 'Runs parts of the desktop'),
  'spoolsv': (name: 'Printing', what: 'Sends documents to your printer'),
  'startmenuexperiencehost': (name: 'Start menu', what: 'The Start menu'),
  'systemsettings': (name: 'Settings', what: 'The Windows Settings app'),
  'taskhostw': (
    name: 'Scheduled tasks',
    what: 'Runs jobs that Windows does on a schedule',
  ),
  'taskmgr': (name: 'Task Manager', what: 'Shows what your computer is doing'),
  'textinputhost': (
    name: 'Emoji and touch keyboard',
    what: 'The emoji panel and on-screen keyboard',
  ),
  'vmms': (name: 'Hyper-V', what: 'Runs virtual machines on Windows'),
  'widgetservice': (name: 'Widgets', what: 'Runs the Windows widgets board'),
  'wmiprvse': (
    name: 'System information',
    what: 'Answers questions programs ask about this computer',
  ),
  'wudfhost': (name: 'Device drivers', what: 'Runs drivers for some devices'),

  // This computer's hardware
  'dax3api': (name: 'Dolby Audio', what: 'Improves the sound'),
  'intelaudioservice': (name: 'Intel audio', what: 'Part of the sound driver'),
  'lmgrd': (
    name: 'Licence manager',
    what: 'Checks licences for paid engineering software',
  ),
  'rtkauduservice64': (name: 'Realtek audio', what: 'Part of the sound driver'),
};

/// Looks up a program by its file name, such as "chrome.exe".
({String name, String what})? knownApp(String file) =>
    knownApps[withoutExe(file).toLowerCase()];

String withoutExe(String file) =>
    file.replaceFirst(RegExp(r'\.exe$', caseSensitive: false), '');
