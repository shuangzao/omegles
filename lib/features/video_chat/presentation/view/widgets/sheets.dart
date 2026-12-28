import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../core/theme.dart';
import '../../../domain/entities/session.dart';

/// Bottom sheet filter: gender saya, gender dicari, negara partner.
Future<Filters?> showFilterSheet(BuildContext context, Filters current) {
  return showModalBottomSheet<Filters>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _FilterSheet(current: current),
  );
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.current});
  final Filters current;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late Filters _draft = widget.current;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SheetTitle(icon: LucideIcons.globe, title: 'Filter partner'),
            const _SectionLabel('Saya'),
            Wrap(
              spacing: 8,
              children: [
                for (final gender in SelfGender.values)
                  _ChoiceChip(
                    icon: switch (gender) {
                      SelfGender.male => LucideIcons.mars,
                      SelfGender.female => LucideIcons.venus,
                      SelfGender.couple => LucideIcons.users,
                    },
                    label: gender.label,
                    selected: _draft.gender == gender,
                    onTap: () =>
                        setState(() => _draft = _draft.copyWith(gender: gender)),
                  ),
              ],
            ),
            const _SectionLabel('Cari'),
            Wrap(
              spacing: 8,
              children: [
                for (final gender in WantGender.values)
                  _ChoiceChip(
                    icon: switch (gender) {
                      WantGender.any => LucideIcons.users,
                      WantGender.male => LucideIcons.mars,
                      WantGender.female => LucideIcons.venus,
                    },
                    label: gender.label,
                    selected: _draft.wantGender == gender,
                    onTap: () => setState(
                      () => _draft = _draft.copyWith(wantGender: gender),
                    ),
                  ),
              ],
            ),
            const _SectionLabel('Negara partner'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _ChoiceChip(
                  label: anyCountry.name,
                  selected: _draft.wantCountry == anyCountry.code,
                  onTap: () => setState(
                    () => _draft = _draft.copyWith(wantCountry: anyCountry.code),
                  ),
                ),
                for (final country in countries)
                  _ChoiceChip(
                    label: '${country.code} · ${country.name}',
                    selected: _draft.wantCountry == country.code,
                    onTap: () => setState(
                      () => _draft = _draft.copyWith(wantCountry: country.code),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).pop(_draft),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                textStyle:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              icon: const Icon(LucideIcons.check, size: 20),
              label: const Text('Terapkan'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet alasan laporan partner.
Future<String?> showReportSheet(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SheetTitle(
              icon: LucideIcons.flag,
              title: 'Laporkan partner',
            ),
            for (final reason in reportReasons)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  LucideIcons.shieldAlert,
                  color: AppColors.accentSoft,
                  size: 20,
                ),
                title: Text(reason),
                onTap: () => Navigator.of(sheetContext).pop(reason),
              ),
          ],
        ),
      ),
    ),
  );
}

class _SheetTitle extends StatelessWidget {
  const _SheetTitle({required this.icon, required this.title});
  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, color: AppColors.accent, size: 22),
          const SizedBox(width: 10),
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
      child: Text(
        text,
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      avatar: icon == null
          ? null
          : Icon(
              icon,
              size: 16,
              color: selected ? Colors.white : AppColors.textSecondary,
            ),
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      backgroundColor: AppColors.panel,
      selectedColor: AppColors.accent,
      labelStyle: TextStyle(
        color: selected ? Colors.white : AppColors.textSecondary,
        fontWeight: FontWeight.w600,
      ),
      side: const BorderSide(color: AppColors.hairline),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    );
  }
}
