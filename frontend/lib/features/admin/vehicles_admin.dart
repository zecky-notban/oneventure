import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_chip.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/app_page_header.dart';
import '../../core/widgets/app_search_field.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/app_text_field.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';

/// Admin CRUD for the vehicle reference table.
///
/// The catalog is large, so it narrows the same way Destinations does: body
/// type chips (Motorcycle / Sedan / SUV / MPV / Van / Pickup) plus a search that matches the
/// model, fuel type, or body type.
class VehiclesAdmin extends StatefulWidget {
  const VehiclesAdmin({super.key});

  @override
  State<VehiclesAdmin> createState() => _VehiclesAdminState();
}

class _VehiclesAdminState extends State<VehiclesAdmin> {
  /// Chip label and the thesis body-type slug it keeps.
  static const _bodyTypes = <(String, String)>[
    ('All', ''),
    ('Motorcycle', 'motorcycle'),
    ('Sedan', 'sedan'),
    ('SUV', 'suv'),
    ('MPV', 'mpv'),
    ('Van', 'van'),
    ('Pickup', 'pickup'),
  ];

  final _searchCtrl = TextEditingController();
  String _query = '';
  String _bodyType = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Vehicle> _items() {
    final q = _query.trim().toLowerCase();
    final slug = _bodyTypes.firstWhere((t) => t.$1 == _bodyType).$2;
    return AppStore.instance.vehicles
        .where((vehicle) => slug.isEmpty || _isBodyType(vehicle, slug))
        .where(
          (vehicle) =>
              q.isEmpty ||
              vehicle.type.toLowerCase().contains(q) ||
              vehicle.fuelType.label.toLowerCase().contains(q) ||
              vehicle.vehicleType.toLowerCase().contains(q),
        )
        .toList(growable: false);
  }

  /// Matches the stored body-type slug, falling back to the display name for
  /// rows created before `vehicleType` was filled in.
  static bool _isBodyType(Vehicle vehicle, String slug) {
    if (vehicle.vehicleType.isNotEmpty) return vehicle.vehicleType == slug;
    final name = vehicle.type.toLowerCase();
    return switch (slug) {
      'motorcycle' => name.contains('motor'),
      'sedan' => name.contains('sedan') || name.contains('car'),
      _ => name.contains(slug),
    };
  }

  Future<void> _openForm(
    BuildContext context, {
    Vehicle? vehicle,
  }) async {
    final result = await showModalBottomSheet<Vehicle>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _VehicleFormSheet(vehicle: vehicle),
    );
    if (result == null || !context.mounted) return;
    final store = AppStore.instance;
    if (vehicle == null) {
      store.addVehicle(result);
    } else {
      store.updateVehicle(result);
    }
    showAppSnack(
      context,
      vehicle == null
          ? '“${result.type}” added.'
          : '“${result.type}” updated.',
    );
  }

  Future<void> _delete(BuildContext context, Vehicle vehicle) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove vehicle?',
      message:
          '“${vehicle.type}” will no longer be selectable when planning a trip.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!confirmed) return;
    AppStore.instance.deleteVehicle(vehicle.id);
    if (!context.mounted) return;
    showAppSnack(context, '“${vehicle.type}” removed.');
  }

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final items = _items();
        return SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenH,
                  AppSpacing.lg,
                  AppSpacing.screenH,
                  AppSpacing.md,
                ),
                child: Column(
                  children: [
                    AppPageHeader(
                      title: 'Vehicle Data',
                      subtitle: _bodyType == 'All'
                          ? '${store.vehicles.length} vehicles'
                          : '${items.length} of ${store.vehicles.length} '
                              'vehicles',
                      trailing: SizedBox(
                        width: 46,
                        child: AppButton.icon(
                          icon: Icons.add_rounded,
                          tooltip: 'Add vehicle',
                          variant: ButtonVariant.primary,
                          onTap: () => _openForm(context),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppSearchField(
                      controller: _searchCtrl,
                      hintText: 'Search model or fuel type',
                      onChanged: (value) => setState(() => _query = value),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    SizedBox(
                      height: kMinTouchTarget,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final bodyType in _bodyTypes) ...[
                            AppFilterChip(
                              label: bodyType.$1,
                              selected: _bodyType == bodyType.$1,
                              onTap: () =>
                                  setState(() => _bodyType = bodyType.$1),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: items.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(AppSpacing.xl),
                          child: AppEmptyState(
                            icon: Icons.directions_car_outlined,
                            title: 'No vehicles found',
                            message: 'Try another type, model, or fuel type.',
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.screenH,
                          0,
                          AppSpacing.screenH,
                          AppSpacing.xl,
                        ),
                        itemCount: items.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (context, index) => _VehicleRow(
                          vehicle: items[index],
                          onEdit: () =>
                              _openForm(context, vehicle: items[index]),
                          onDelete: () => _delete(context, items[index]),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _VehicleRow extends StatelessWidget {
  final Vehicle vehicle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _VehicleRow({
    required this.vehicle,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.10),
              borderRadius: AppRadius.allSm,
            ),
            child: Icon(vehicle.icon, size: 21, color: AppColors.primary),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(vehicle.type, style: AppType.bodyStrong),
                const SizedBox(height: 2),
                Text(
                  '${vehicle.ratedKmPerLitre.toStringAsFixed(0)} km/L rated',
                  style: AppType.captionMuted,
                ),
              ],
            ),
          ),
          AppBadge(
            label: vehicle.fuelType.label,
            tone: vehicle.fuelType == FuelType.gasoline
                ? BadgeTone.warning
                : BadgeTone.neutral,
          ),
          IconButton(
            tooltip: 'Edit ${vehicle.type}',
            icon: const Icon(Icons.edit_outlined, size: 19),
            onPressed: onEdit,
          ),
          IconButton(
            tooltip: 'Remove ${vehicle.type}',
            icon: const Icon(
              Icons.delete_outline_rounded,
              size: 19,
              color: AppColors.coral,
            ),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

class _VehicleFormSheet extends StatefulWidget {
  final Vehicle? vehicle;

  const _VehicleFormSheet({this.vehicle});

  @override
  State<_VehicleFormSheet> createState() => _VehicleFormSheetState();
}

class _VehicleFormSheetState extends State<_VehicleFormSheet> {
  static const _icons = <(String, IconData)>[
    ('Motorcycle', Icons.two_wheeler_rounded),
    ('Car', Icons.directions_car_rounded),
    ('SUV / MPV', Icons.airport_shuttle_rounded),
    ('Pickup', Icons.local_shipping_rounded),
    ('Large van', Icons.directions_bus_rounded),
  ];

  static const _transmissions = <(String, String)>[
    ('', 'Not specified'),
    ('manual', 'Manual'),
    ('automatic', 'Automatic'),
    ('cvt', 'CVT'),
    ('dct', 'DCT'),
    ('other', 'Other'),
    ('unknown', 'Unknown'),
  ];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _typeCtrl;
  late final TextEditingController _makeCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _yearCtrl;
  late final TextEditingController _ccCtrl;
  late final TextEditingController _efficiencyCtrl;
  late FuelType _fuelType;
  late IconData _icon;
  String _transmission = '';

  bool get _editing => widget.vehicle != null;

  @override
  void initState() {
    super.initState();
    final v = widget.vehicle;
    _typeCtrl = TextEditingController(text: v?.type ?? '');
    _makeCtrl = TextEditingController(text: v?.make ?? '');
    _modelCtrl = TextEditingController(text: v?.model ?? '');
    _yearCtrl = TextEditingController(text: v?.modelYear?.toString() ?? '');
    _ccCtrl = TextEditingController(
      text: v?.engineDisplacementCc?.toString() ?? '',
    );
    _transmission = v?.transmission ?? '';
    _efficiencyCtrl = TextEditingController(
      text: (v?.ratedKmPerLitre ?? 12).toStringAsFixed(0),
    );
    _fuelType = v?.fuelType ?? FuelType.gasoline;
    _icon = v?.icon ?? Icons.directions_car_rounded;
  }

  @override
  void dispose() {
    _typeCtrl.dispose();
    _makeCtrl.dispose();
    _modelCtrl.dispose();
    _yearCtrl.dispose();
    _ccCtrl.dispose();
    _efficiencyCtrl.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final existing = widget.vehicle;
    final type = _typeCtrl.text.trim();
    final slug = type
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final vehicle = Vehicle(
      id: existing?.id ??
          '${slug.isEmpty ? 'vehicle' : slug}-'
              '${DateTime.now().microsecondsSinceEpoch}',
      type: type,
      fuelType: _fuelType,
      ratedKmPerLitre: double.parse(_efficiencyCtrl.text.trim()),
      icon: _icon,
      vehicleType: existing?.vehicleType ?? '',
      make: _makeCtrl.text.trim(),
      model: _modelCtrl.text.trim(),
      modelYear: int.tryParse(_yearCtrl.text.trim()),
      engineDisplacementCc: int.tryParse(_ccCtrl.text.trim()),
      transmission: _transmission.isEmpty ? null : _transmission,
    );
    Navigator.of(context).pop(vehicle);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenH,
            AppSpacing.lg,
            AppSpacing.screenH,
            AppSpacing.lg,
          ),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceBorder,
                      borderRadius: AppRadius.allPill,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  _editing ? 'Edit vehicle' : 'New vehicle',
                  style: AppType.title,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  controller: _typeCtrl,
                  labelText: 'Vehicle type',
                  hintText: 'e.g. Sedan / Car',
                  textCapitalization: TextCapitalization.words,
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Enter a vehicle type'
                      : null,
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: AppTextField(
                        controller: _makeCtrl,
                        labelText: 'Make',
                        hintText: 'e.g. Toyota',
                        textCapitalization: TextCapitalization.words,
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Enter the make'
                            : null,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: AppTextField(
                        controller: _modelCtrl,
                        labelText: 'Model',
                        hintText: 'e.g. Hilux',
                        textCapitalization: TextCapitalization.words,
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Enter the model'
                            : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _yearCtrl,
                  labelText: 'Model year',
                  hintText: 'e.g. 2022',
                  keyboardType: TextInputType.number,
                  validator: (v) {
                    final year = int.tryParse(v?.trim() ?? '');
                    if (year == null) return 'Enter the model year';
                    if (year < 1950 || year > 2100) return 'Use 1950–2100';
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                AppDropdown<FuelType>(
                  label: 'Fuel type',
                  value: _fuelType,
                  items: [
                    for (final fuel in FuelType.values)
                      DropdownMenuItem(value: fuel, child: Text(fuel.label)),
                  ],
                  onChanged: (v) => setState(() => _fuelType = v!),
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _efficiencyCtrl,
                  labelText: 'Fuel efficiency',
                  hintText: 'Required',
                  suffixText: 'km/L',
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) {
                    final text = v?.trim() ?? '';
                    if (text.isEmpty) return 'Fuel efficiency is required';
                    final parsed = double.tryParse(text);
                    if (parsed == null) return 'Enter a number';
                    if (parsed <= 0) return 'Must be greater than 0';
                    if (parsed > 100) return 'Use a value up to 100';
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _ccCtrl,
                  labelText: 'Engine displacement',
                  hintText: 'Optional',
                  suffixText: 'cc',
                  keyboardType: TextInputType.number,
                  validator: (v) {
                    final text = v?.trim() ?? '';
                    if (text.isEmpty) return null;
                    final cc = int.tryParse(text);
                    if (cc == null) return 'Enter a number';
                    if (cc < 50 || cc > 20000) return 'Use 50–20000 cc';
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                AppDropdown<String>(
                  label: 'Transmission',
                  value: _transmission,
                  items: [
                    for (final option in _transmissions)
                      DropdownMenuItem(
                        value: option.$1,
                        child: Text(option.$2),
                      ),
                  ],
                  onChanged: (v) => setState(() => _transmission = v ?? ''),
                ),
                const SizedBox(height: AppSpacing.md),
                Text('Map icon', style: AppType.captionMuted),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final option in _icons)
                      AppIconChoice(
                        icon: option.$2,
                        label: option.$1,
                        selected: _icon == option.$2,
                        onTap: () => setState(() => _icon = option.$2),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xl),
                AppButton(
                  label: _editing ? 'Save changes' : 'Add vehicle',
                  icon: Icons.check_rounded,
                  onTap: _save,
                ),
                const SizedBox(height: AppSpacing.sm),
                AppButton(
                  label: 'Cancel',
                  variant: ButtonVariant.ghost,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Selectable icon tile used by the vehicle form.
class AppIconChoice extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const AppIconChoice({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.10)
          : AppColors.surface,
      borderRadius: AppRadius.allMd,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: 76,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          decoration: BoxDecoration(
            borderRadius: AppRadius.allMd,
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.cardBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                size: 22,
                color: selected ? AppColors.primary : AppColors.textSecondary,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.caption.copyWith(
                  fontSize: 10,
                  color: selected ? AppColors.primary : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
