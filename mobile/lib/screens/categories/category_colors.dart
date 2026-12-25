import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'category_model.dart';

/// 固定的幾種顏色，深色和淺色主題都看得清楚。自己調過的舊顏色會留著，
/// 直到選了別的。
class CategoryColors extends StatelessWidget {
  const CategoryColors({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final kind = swatchKind(value);
    final names = [
      trKey('uiCategoriesFormColor1'),
      trKey('uiCategoriesFormColor2'),
      trKey('uiCategoriesFormColor3'),
      trKey('uiCategoriesFormColor4'),
      trKey('uiCategoriesFormColor5'),
      trKey('uiCategoriesFormColor6'),
      trKey('uiCategoriesFormColor7'),
      trKey('uiCategoriesFormColor8'),
      trKey('uiCategoriesFormColor9'),
      trKey('uiCategoriesFormColor10'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          trKey('uiCategoriesFormColor'),
          style: ApType.body.copyWith(
            fontSize: 14,
            height: 20 / 14,
            fontWeight: FontWeight.w500,
            color: p.text2,
          ),
        ),
        const SizedBox(height: 4),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ApChip(
            label: trKey('uiCategoriesFormAuto'),
            icon: kind == SwatchKind.auto ? ApIcons.check : null,
            selected: kind == SwatchKind.auto,
            onTap: () => onChanged(autoColor),
          ),
        ),
        const SizedBox(height: 4),
        Transform.translate(
          // 圓點外面有觸控的留白，往左移才和上下的字對齊。
          offset: const Offset(-8, 0),
          child: Wrap(
            children: [
              if (kind == SwatchKind.custom)
                _Swatch(
                  label: trKey('uiCategoriesFormCustom'),
                  color: _parse(value) ?? p.catOther,
                  selected: true,
                  onTap: () {},
                ),
              for (final (index, hex) in swatches.indexed)
                _Swatch(
                  label: names[index],
                  color: p.categories[index],
                  selected:
                      value.toLowerCase() == hex && kind != SwatchKind.auto,
                  onTap: () => onChanged(hex),
                ),
              _Swatch(
                label: trKey('uiCategoriesFormOther'),
                color: p.catOther,
                selected: kind == SwatchKind.grey,
                onTap: () => onChanged(greyColor),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static Color? _parse(String hex) {
    final value = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
    return value == null ? null : Color(0xFF000000 | value);
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Semantics(
      label: label,
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox.square(
          dimension: ApLayout.touch,
          child: Center(
            child: Container(
              width: 36,
              height: 36,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: selected ? Border.all(color: p.text, width: 2) : null,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: selected
                    ? Icon(ApIcons.check, size: 18, color: p.surface)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
