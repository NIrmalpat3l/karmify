import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  const CategoryPicker({super.key, required this.selected, required this.auto, required this.onChanged});
  final SpendCategory selected;
  final bool auto;
  final ValueChanged<SpendCategory> onChanged;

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

  /// Keep the chosen category in view when a guess changes it.
  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _keys[widget.selected]?.currentContext;
        if (c != null) Scrollable.ensureVisible(c, alignment: .3, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
      });

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          children: [
            for (final c in SpendCategory.values)
              Padding(
                key: _keys[c],
                padding: const EdgeInsets.only(right: 6),
                child: Semantics(
                  selected: c == widget.selected,
                  child: Pressable(
                    semanticLabel: c.label,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      widget.onChanged(c);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: c == widget.selected ? K.text : K.surface,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: c == widget.selected ? K.text : K.line2),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(categoryIcon(c), size: 17, color: c == widget.selected ? K.bg : K.muted),
                        const SizedBox(width: 6),
                        Text(c.label, style: body(13, weight: FontWeight.w600, color: c == widget.selected ? K.bg : K.text)),
                        if (c == widget.selected && widget.auto) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(color: K.bg, borderRadius: BorderRadius.circular(6)),
                            child: Text('auto', style: body(10, weight: FontWeight.w700, color: K.lime)),
                          ),
                        ],
                      ]),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}
