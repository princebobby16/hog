import 'package:material_ui/material_ui.dart';

import 'app_group.dart';
import 'hog_model.dart';
import 'layout_blocks.dart';
import 'theme.dart';

/// Each app as a block, sized by its share of use.
class BlocksView extends StatefulWidget {
  const BlocksView({super.key, required this.model, required this.animate});
  final HogModel model;
  final bool animate;

  @override
  State<BlocksView> createState() => _BlocksViewState();
}

class _BlocksViewState extends State<BlocksView> {
  Size? _lastSize;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final model = widget.model;
      final size = constraints.biggest;
      // Blocks glide to a new arrangement, but follow the window's edge at once.
      final resized = _lastSize != null && _lastSize != size;
      _lastSize = size;
      final duration = widget.animate && !resized
          ? HogMotion.duration
          : Duration.zero;

      // Lay out with one extra gap, then trim it off every block, so the outer
      // edges line up with the window padding.
      const gap = HogSpace.blockGap;
      final rects = layoutBlocks(
        model.weights,
        Size(size.width + gap, size.height + gap),
      );
      return Stack(
        children: [
          for (final (rank, app) in model.items.indexed)
            if (rects[rank] case final rect
                when rect.width > gap + 1 && rect.height > gap + 1)
              AnimatedPositioned(
                key: ValueKey(app.id),
                duration: duration,
                curve: HogMotion.curve,
                left: rect.left,
                top: rect.top,
                width: rect.width - gap,
                height: rect.height - gap,
                child: _Block(
                  app: app,
                  rank: rank,
                  metric: model.metric,
                  selected: app.id == model.selected?.id,
                  onTap: () => model.select(app),
                ),
              ),
        ],
      );
    },
  );
}

class _Block extends StatelessWidget {
  const _Block({
    required this.app,
    required this.rank,
    required this.metric,
    required this.selected,
    required this.onTap,
  });
  final AppGroup app;
  final int rank;
  final Metric metric;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final locked = app.kind == AppKind.windows;
    final color = selected
        ? HogColors.onDark
        : locked
        ? HogColors.lockedText
        : HogColors.text;
    return Semantics(
      button: true,
      selected: selected,
      label:
          '${app.name}, ${app.useText(metric)}, ${app.countText}'
          '${locked ? ', locked' : ''}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected
            ? HogColors.dark
            : locked
            ? HogColors.lockedBlock
            : HogColors.block(rank),
        borderRadius: HogSpace.blockRadius,
        clipBehavior: Clip.hardEdge,
        child: InkWell(
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final shorter = constraints.biggest.shortestSide;
              final (nameSize, numberSize) = switch (shorter) {
                > 150 => (16.0, 32.0),
                > 118 => (14.0, 22.0),
                _ => (13.0, 13.0),
              };
              final padding = shorter > 118 ? 14.0 : 8.0;
              final room = constraints.maxHeight - padding * 2;
              // Text that can't fit is left out. Selecting the block shows it.
              if (constraints.maxWidth < 44 || room < nameSize * 1.4) {
                return const SizedBox.expand();
              }
              return Padding(
                padding: EdgeInsets.all(padding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            app.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: HogText.body.copyWith(
                              fontSize: nameSize,
                              color: color,
                              height: 1.3,
                            ),
                          ),
                        ),
                        if (locked && constraints.maxWidth > 72) ...[
                          const SizedBox(width: 5),
                          Icon(Icons.lock_outline, size: 13, color: color),
                        ],
                      ],
                    ),
                    if (room >= (nameSize + numberSize + 13) * 1.4)
                      MixedText(
                        app.countText,
                        style: HogText.body.copyWith(
                          fontSize: 13,
                          height: 1.4,
                          color: selected
                              ? HogColors.quietOnDark
                              : HogColors.lockedText,
                        ),
                      ),
                    if (room >= (nameSize + numberSize) * 1.4) ...[
                      const Spacer(),
                      Text(
                        app.useText(metric),
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        softWrap: false,
                        style: HogText.number.copyWith(
                          fontSize: numberSize,
                          letterSpacing: numberSize > 13 ? -0.8 : 0,
                          color: color,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The same apps as full-width rows.
class AppRows extends StatelessWidget {
  const AppRows({super.key, required this.model, required this.apps});
  final HogModel model;
  final List<AppGroup> apps;

  @override
  Widget build(BuildContext context) => ListView.builder(
    itemCount: apps.length,
    itemExtent: 40,
    itemBuilder: (context, i) {
      final app = apps[i];
      final selected = app.id == model.selected?.id;
      final locked = app.kind == AppKind.windows;
      final color = selected
          ? HogColors.onDark
          : locked
          ? HogColors.lockedText
          : HogColors.text;
      return Semantics(
        key: ValueKey(app.id),
        button: true,
        selected: selected,
        child: Material(
          color: selected ? HogColors.dark : Colors.transparent,
          borderRadius: HogSpace.blockRadius,
          child: InkWell(
            onTap: () => model.select(app),
            borderRadius: HogSpace.blockRadius,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            app.name,
                            overflow: TextOverflow.ellipsis,
                            style: HogText.body.copyWith(color: color),
                          ),
                        ),
                        if (locked) ...[
                          const SizedBox(width: 6),
                          Icon(Icons.lock_outline, size: 14, color: color),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 6,
                    child: MixedText(
                      [app.countText, ?app.what].join(' · '),
                      style: HogText.body.copyWith(
                        color: selected
                            ? HogColors.quietOnDark
                            : HogColors.softText,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    app.useText(model.metric),
                    style: HogText.number.copyWith(color: color),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Everything inside "Other apps", with a search.
class OtherApps extends StatelessWidget {
  const OtherApps({super.key, required this.model});
  final HogModel model;

  @override
  Widget build(BuildContext context) {
    final apps = model.otherApps;
    return Column(
      children: [
        SearchField(
          hint: 'Search other apps',
          text: model.searchText,
          onChanged: model.search,
        ),
        const SizedBox(height: 8),
        Expanded(
          child: apps.isEmpty
              ? Center(
                  child: Text(
                    'No other app matches',
                    style: HogText.body.copyWith(color: HogColors.softText),
                  ),
                )
              : AppRows(model: model, apps: apps),
        ),
      ],
    );
  }
}

class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.hint,
    required this.text,
    required this.onChanged,
  });
  final String hint;
  final String text;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextFormField(
    initialValue: text,
    onChanged: onChanged,
    autofocus: true,
    style: HogText.body,
    decoration: InputDecoration(
      hintText: hint,
      hintStyle: HogText.body.copyWith(color: HogColors.softText),
      isDense: true,
      filled: true,
      fillColor: HogColors.selectedToggle,
      hoverColor: Colors.transparent,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: const OutlineInputBorder(
        borderRadius: HogSpace.buttonRadius,
        borderSide: BorderSide.none,
      ),
    ),
  );
}
