import 'package:material_ui/material_ui.dart';

import 'big_files_model.dart';
import 'caches_model.dart';
import 'cleanup_model.dart';
import 'hog_model.dart';
import 'models.dart';
import 'theme.dart';
import 'widgets.dart';

enum CleanView { temp, caches, big }

typedef _Content = ({
  String first,
  String second,
  String soft,
  Widget? list,
  String message,
  List<Widget> buttons,
});

/// Frees disk space: old temp files, caches, and big files to look at.
class CleanScreen extends StatelessWidget {
  const CleanScreen({
    super.key,
    required this.temp,
    required this.caches,
    required this.big,
    required this.hog,
    required this.view,
    required this.onView,
  });
  final CleanupModel temp;
  final CachesModel caches;
  final BigFilesModel big;
  final HogModel hog; // for the disk meter
  final CleanView view;
  final ValueChanged<CleanView> onView;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([temp, caches, big, hog]),
    builder: (context, _) {
      final content = switch (view) {
        CleanView.temp => _temp(),
        CleanView.caches => _caches(),
        CleanView.big => _big(),
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: HogSpace.window),
            child: Headline(content.first, content.second, content.soft),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              HogSpace.window - 12, // the text meets the edge
              14,
              HogSpace.window,
              6,
            ),
            child: Row(
              spacing: 4,
              children: [
                for (final (label, option) in const [
                  ('Temp files', CleanView.temp),
                  ('Caches', CleanView.caches),
                  ('Big files', CleanView.big),
                ])
                  Toggle(
                    label: label,
                    selected: view == option,
                    onTap: () => onView(option),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: HogSpace.window - 12,
              ),
              child: content.list,
            ),
          ),
          const SizedBox(height: 12),
          DarkBase(
            disk: true,
            stats: hog.stats,
            message: content.message,
            buttons: content.buttons,
          ),
        ],
      );
    },
  );

  static String _checked(int files) => files == 0
      ? 'This can take a moment'
      : '${plural(files, 'file', 'files')} checked';

  _Content _temp() {
    const title = 'Old temp files';
    const promise = 'Nothing is deleted until you confirm';
    final again = BaseButton.quiet('Scan again', onTap: temp.scan);
    _Content content(
      String second,
      String soft,
      String message, {
      String first = title,
      Widget? list,
      List<Widget> buttons = const [],
    }) => (
      first: first,
      second: second,
      soft: soft,
      list: list,
      message: message,
      buttons: buttons,
    );

    switch (temp.phase) {
      case CleanupPhase.idle:
      case CleanupPhase.scanning:
        final error = temp.error;
        if (error == null) {
          return content('Scanning…', _checked(temp.checked), promise);
        }
        return content(
          'Unknown',
          error,
          "The scan or clean didn't finish",
          buttons: [again],
        );
      case CleanupPhase.cleaned:
        final clean = temp.cleaned!;
        final freed = '${formatBytes(clean.freed)} freed';
        final skipped = clean.skipped == 0
            ? ''
            : ' Skipped ${formatCount(clean.skipped)} in use or changed.';
        return content(
          first: 'All clean',
          freed,
          'Deleted ${plural(clean.files, 'file', 'files')}.$skipped',
          freed,
          buttons: [again],
        );
      case CleanupPhase.scanned:
      case CleanupPhase.confirming:
      case CleanupPhase.cleaning:
        final scan = temp.scanned!;
        if (scan.files == 0) {
          return content(
            'None',
            'No files older than 24 hours',
            'Nothing to clean',
            buttons: [again],
          );
        }
        final size = formatBytes(scan.size);
        final files = plural(scan.files, 'file', 'files');
        return content(
          size,
          '$files, all older than 24 hours. Files in use are skipped.',
          switch (temp.phase) {
            CleanupPhase.scanned => promise,
            CleanupPhase.confirming => 'Delete $files for good?',
            _ => 'Deleting $files…',
          },
          list: _folders(scan.folders),
          buttons: switch (temp.phase) {
            CleanupPhase.scanned => [
              again,
              BaseButton.remove('Clean $size', onTap: temp.askToClean),
            ],
            CleanupPhase.confirming => [
              BaseButton.quiet('Keep them', onTap: temp.keep),
              BaseButton.remove('Delete them', onTap: temp.clean),
            ],
            _ => const [],
          },
        );
    }
  }

  Widget _folders(List<ScanFolder> folders) => ListView.builder(
    itemCount: folders.length,
    itemExtent: 36,
    itemBuilder: (context, i) {
      final folder = folders[i];
      return _FileRow(
        name: folder.name.isEmpty ? 'Not in a folder' : folder.name,
        detail: plural(folder.files, 'file', 'files'),
        size: folder.size,
      );
    },
  );

  _Content _caches() {
    const title = 'Caches and logs';
    const promise = 'Nothing is cleared until you confirm';
    final again = BaseButton.quiet('Scan again', onTap: caches.look);
    final phase = caches.phase;
    if (phase == CachesPhase.idle || phase == CachesPhase.looking) {
      final error = caches.error;
      return (
        first: title,
        second: error == null ? 'Scanning…' : 'Unknown',
        soft: error ?? 'This can take a minute',
        list: null,
        message:
            caches.done ?? (error == null ? promise : "The scan didn't finish"),
        buttons: [if (error != null) again],
      );
    }

    final item = caches.selected;
    return (
      first: title,
      second: caches.clearable == 0 ? 'None' : formatBytes(caches.clearable),
      soft: 'Select an item to see more or clear it',
      list: ListView.builder(
        itemCount: caches.items.length,
        itemExtent: 36,
        itemBuilder: (context, i) => _FileRow(
          name: caches.items[i].name,
          detail: caches.items[i].detail,
          size: caches.items[i].size,
          selected: caches.items[i].id == item?.id,
          onTap: () => caches.select(caches.items[i]),
        ),
      ),
      message: switch (phase) {
        CachesPhase.confirming =>
          '${item!.shrink ? 'Shrink' : 'Clear'} ${item.name}? ${item.warning}'
              .trim(),
        CachesPhase.clearing when item!.shrink =>
          'Shrinking… Windows will ask for permission. This takes minutes.',
        CachesPhase.clearing => 'Clearing ${item!.name}…',
        _ =>
          caches.error ??
              caches.done ??
              switch (item) {
                null => promise,
                final i => '${i.name}: ${i.detail}.',
              },
      },
      buttons: switch (phase) {
        CachesPhase.confirming => [
          BaseButton.quiet(
            item!.shrink ? 'Not now' : 'Keep it',
            onTap: caches.keep,
          ),
          BaseButton.remove(
            item.shrink ? 'Shrink it' : 'Clear it',
            onTap: caches.clear,
          ),
        ],
        CachesPhase.clearing => const [],
        _ => [
          again,
          if (item != null && item.clearable)
            BaseButton.remove(
              item.shrink ? 'Shrink' : 'Clear ${formatBytes(item.size)}',
              onTap: caches.askToClear,
            ),
        ],
      },
    );
  }

  _Content _big() {
    const title = 'Biggest files';
    final files = big.files;
    final again = BaseButton.quiet('Scan again', onTap: big.search);
    if (files == null) {
      final error = big.searching ? null : big.error;
      return (
        first: title,
        second: error == null ? 'Scanning…' : 'Unknown',
        soft: error ?? _checked(big.checked),
        list: null,
        message: error == null
            ? 'hog only looks, and never deletes these'
            : "The scan didn't finish",
        buttons: [if (error != null) again],
      );
    }

    final selected = big.selected;
    return (
      first: title,
      second: files.isEmpty ? 'None' : formatBytes(big.totalSize),
      soft: files.isEmpty
          ? 'No files over 50 MB in your user folder'
          : '${plural(files.length, 'file', 'files')} over 50 MB in your user '
                'folder. Some may belong to apps you use.',
      list: ListView.builder(
        itemCount: files.length,
        itemExtent: 36,
        itemBuilder: (context, i) => _FileRow(
          name: files[i].name,
          detail: files[i].folder,
          size: files[i].size,
          selected: i == selected,
          onTap: () => big.select(i),
        ),
      ),
      message:
          big.error ??
          (selected == null
              ? 'hog only looks, and never deletes these'
              : files[selected].folder),
      buttons: [
        again,
        if (selected != null)
          BaseButton.quiet('Show in folder', onTap: big.show),
      ],
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({
    required this.name,
    required this.detail,
    required this.size,
    this.selected = false,
    this.onTap,
  });
  final String name;
  final String detail;
  final int size;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    selected: selected,
    child: Material(
      color: selected ? HogColors.dark : Colors.transparent,
      borderRadius: HogSpace.blockRadius,
      child: InkWell(
        onTap: onTap,
        borderRadius: HogSpace.blockRadius,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: HogText.body.copyWith(
                    color: selected ? HogColors.onDark : HogColors.text,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 4,
                child: MixedText(
                  detail,
                  style: HogText.body.copyWith(
                    color: selected
                        ? HogColors.quietOnDark
                        : HogColors.softText,
                  ),
                ),
              ),
              SizedBox(
                width: 84,
                child: Text(
                  formatBytes(size),
                  textAlign: TextAlign.end,
                  style: HogText.number.copyWith(
                    color: selected ? HogColors.onDark : HogColors.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
