import 'package:material_ui/material_ui.dart';

import 'apps_view.dart';
import 'hog_model.dart';
import 'theme.dart';

/// The ports in use and the app behind each one, with a search.
class PortsView extends StatelessWidget {
  const PortsView({super.key, required this.model});
  final HogModel model;

  @override
  Widget build(BuildContext context) {
    final rows = model.portRows;
    return Column(
      children: [
        SearchField(
          hint: 'Type a port, such as 8080, or an app',
          text: model.portText,
          onChanged: model.searchPorts,
        ),
        const SizedBox(height: 8),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    model.ports == null ? 'Looking…' : 'Nothing matches',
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

  Widget _row(PortRow row) {
    final selected = row.id == model.selectedId;
    final color = selected
        ? HogColors.onDark
        : row.locked
        ? HogColors.lockedText
        : HogColors.text;
    final soft = HogText.body.copyWith(
      color: selected ? HogColors.quietOnDark : HogColors.softText,
    );
    return Semantics(
      key: ValueKey(row.id),
      button: true,
      selected: selected,
      child: Material(
        color: selected ? HogColors.dark : Colors.transparent,
        borderRadius: HogSpace.blockRadius,
        child: InkWell(
          onTap: row.app == null ? null : () => model.selectPort(row),
          borderRadius: HogSpace.blockRadius,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 64,
                  child: Text(
                    '${row.use.port}',
                    style: HogText.number.copyWith(color: color),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          row.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: HogText.body.copyWith(color: color),
                        ),
                      ),
                      if (row.locked) ...[
                        const SizedBox(width: 6),
                        Icon(Icons.lock_outline, size: 14, color: color),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(flex: 5, child: MixedText(row.what, style: soft)),
                const SizedBox(width: 12),
                SizedBox(
                  width: 132, // the same for every row, so the columns line up
                  child: Text(
                    row.use.network ? 'Open to network' : 'This computer only',
                    textAlign: TextAlign.end,
                    style: soft,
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
