import 'package:material_ui/material_ui.dart';

import 'apps_view.dart';
import 'hog_model.dart';
import 'models.dart';
import 'theme.dart';

/// Every app that focus mode can close, with a tick on the chosen ones.
class FocusView extends StatelessWidget {
  const FocusView({super.key, required this.model});
  final HogModel model;

  @override
  Widget build(BuildContext context) {
    final rows = model.focusRows;
    return Column(
      children: [
        SearchField(
          hint: 'Search apps',
          text: model.focusText,
          onChanged: model.searchFocus,
        ),
        const SizedBox(height: 8),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    'No app matches',
                    style: HogText.body.copyWith(color: HogColors.softText),
                  ),
                )
              : ListView.builder(
                  itemCount: rows.length,
                  itemExtent: 40,
                  itemBuilder: (context, i) => _row(rows[i]),
                ),
        ),
      ],
    );
  }

  Widget _row(FocusRow row) {
    final app = row.app;
    final color = app == null ? HogColors.softText : HogColors.text;
    return Semantics(
      key: ValueKey(row.name),
      checked: row.chosen,
      child: Material(
        color: row.chosen ? HogColors.selectedToggle : Colors.transparent,
        borderRadius: HogSpace.blockRadius,
        child: InkWell(
          onTap: () => model.toggleFocus(row.name),
          borderRadius: HogSpace.blockRadius,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(
                  row.chosen ? Icons.check_box : Icons.check_box_outline_blank,
                  size: 18,
                  color: row.chosen ? HogColors.dark : HogColors.softText,
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Text(
                    row.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HogText.body.copyWith(color: color),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 6,
                  child: MixedText(
                    app == null
                        ? 'Not running'
                        : [app.countText, ?app.what].join(' · '),
                    style: HogText.body.copyWith(color: HogColors.softText),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 72, // the same for every row, so the columns line up
                  child: Text(
                    app == null ? '' : formatBytes(app.memory),
                    textAlign: TextAlign.end,
                    style: HogText.number.copyWith(color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
