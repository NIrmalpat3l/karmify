import 'package:flutter/material.dart';

import '../core/categories.dart';
import 'theme.dart';
import 'widgets.dart';

IconData categoryIcon(SpendCategory c) => switch (c) {
      SpendCategory.food => Icons.restaurant_rounded,
      SpendCategory.groceries => Icons.local_grocery_store_outlined,
      SpendCategory.transport => Icons.directions_bus_outlined,
      SpendCategory.travel => Icons.flight_takeoff_rounded,
      SpendCategory.shopping => Icons.shopping_bag_outlined,
      SpendCategory.entertainment => Icons.movie_outlined,
      SpendCategory.bills => Icons.receipt_outlined,
      SpendCategory.health => Icons.medical_services_outlined,
      SpendCategory.education => Icons.menu_book_outlined,
      SpendCategory.personal => Icons.spa_outlined,
      SpendCategory.rent => Icons.home_outlined,
      SpendCategory.other => Icons.category_outlined,
    };

/// A swipeable row of categories. [auto] marks the one Karmify guessed.
class CategoryPicker extends StatefulWidget {
  const CategoryPicker({super.key, required this.selected, required this.auto, required this.onChanged, this.inset = 20});
  final SpendCategory selected;
  final bool auto;
  final ValueChanged<SpendCategory> onChanged;

  /// The space at the sides of the screen, which the row scrolls through.
  final double inset;

  @override
  State<CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<CategoryPicker> {
  final _keys = {for (final c in SpendCategory.values) c: GlobalKey()};

  @override
  void didUpdateWidget(CategoryPicker old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _reveal();
  }

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  SpendCategory? get _chosen => widget.auto && widget.selected == SpendCategory.other ? null : widget.selected;

  /// Keep the chosen category in view when a guess changes it.
  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _keys[_chosen]?.currentContext;
        if (c != null) showInRow(c, alignment: .3);
      });

  @override
  Widget build(BuildContext context) {
    // "Other" isn't a guess. It's what a payment gets when nothing matches.
    final chosen = _chosen;
    return SizedBox(
        height: grown(context, 48),
        // Not a lazy list: the chosen one has to exist to be scrolled to.
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: widget.inset == 0 ? Clip.none : Clip.hardEdge,
          padding: EdgeInsets.symmetric(horizontal: widget.inset),
          child: Row(children: [
            for (final c in SpendCategory.values)
              Padding(
                key: _keys[c],
                padding: const EdgeInsets.only(right: 8),
                child: KChip(
                  c.label,
                  icon: categoryIcon(c),
                  selected: c == chosen,
                  onTap: () => widget.onChanged(c),
                  trailing: c != chosen || !widget.auto
                      ? null
                      : Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Text('guessed', style: body(14, color: K.onAccent.withValues(alpha: .85))),
                        ),
                ),
              ),
          ]),
        ),
      );
  }
}
