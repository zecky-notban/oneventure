import 'package:flutter/material.dart';

import '../../core/map/location_field.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/app_page_header.dart';
import '../../core/widgets/app_search_field.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/app_text_field.dart';
import '../../data/app_store.dart';
import '../../data/models.dart';
import '../../data/poi_categories.dart';

/// Admin CRUD for the destination and restaurant table.
class DestinationsAdmin extends StatefulWidget {
  const DestinationsAdmin({super.key});

  @override
  State<DestinationsAdmin> createState() => _DestinationsAdminState();
}

class _DestinationsAdminState extends State<DestinationsAdmin> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  String _category = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Destination> _items(AppStore store) {
    final items = _query.trim().isEmpty ? store.destinations : store.search(_query);
    return items
        .where((d) => _category == 'All' || d.category == _category)
        .toList();
  }

  Future<void> _openForm({Destination? destination}) async {
    final result = await showModalBottomSheet<Destination>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DestinationFormSheet(destination: destination),
    );
    if (result == null) return;
    final store = AppStore.instance;
    if (destination == null) {
      store.addDestination(result);
    } else {
      store.updateDestination(result);
    }
    if (!mounted) return;
    showAppSnack(
      context,
      destination == null
          ? '“${result.name}” added.'
          : '“${result.name}” updated.',
    );
  }

  Future<void> _delete(Destination destination) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove destination?',
      message:
          '“${destination.name}” will be removed from Explore and from future '
          'trip planning.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!confirmed) return;
    AppStore.instance.deleteDestination(destination.id);
    if (!mounted) return;
    showAppSnack(context, '“${destination.name}” removed.');
  }

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final items = _items(store);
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
                      title: 'Destinations',
                      subtitle:
                          '${store.destinations.length} places available',
                      trailing: SizedBox(
                        width: 46,
                        child: AppButton.icon(
                          icon: Icons.add_rounded,
                          tooltip: 'Add destination',
                          variant: ButtonVariant.primary,
                          onTap: () => _openForm(),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    AppSearchField(
                      controller: _searchCtrl,
                      hintText: 'Search name, town, or category',
                      onChanged: (v) => setState(() => _query = v),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppDropdown<String>(
                      label: 'Category filter',
                      value: _category,
                      prefixIcon: Icons.category_outlined,
                      items: [
                        for (final category in PoiCategories.filterValues)
                          DropdownMenuItem(value: category, child: Text(category)),
                      ],
                      onChanged: (v) =>
                          setState(() => _category = v ?? 'All'),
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
                            icon: Icons.place_outlined,
                            title: 'No destinations found',
                            message:
                                'Try another search, or add a new place.',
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
                        itemBuilder: (context, i) {
                          final destination = items[i];
                          return _DestinationRow(
                            destination: destination,
                            onEdit: () => _openForm(destination: destination),
                            onDelete: () => _delete(destination),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DestinationRow extends StatelessWidget {
  final Destination destination;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _DestinationRow({
    required this.destination,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        destination.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodyStrong,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: AppBadge(
                        label: destination.category,
                        tone: destination.isRestaurant
                            ? BadgeTone.food
                            : BadgeTone.warning,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${destination.town} · ${destination.latitude.toStringAsFixed(4)}, '
                  '${destination.longitude.toStringAsFixed(4)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.captionMuted,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          IconButton(
            tooltip: 'Edit ${destination.name}',
            icon: const Icon(Icons.edit_outlined, size: 19),
            onPressed: onEdit,
          ),
          IconButton(
            tooltip: 'Remove ${destination.name}',
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 19,
              color: context.appColors.coral,
            ),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

/// Bottom-sheet form used for both create and edit.
///
/// Public so the OSM review queue can reuse the same editor when an imported
/// POI arrives with incomplete fields.
class DestinationFormSheet extends StatefulWidget {
  final Destination? destination;

  const DestinationFormSheet({super.key, this.destination});

  @override
  State<DestinationFormSheet> createState() => _DestinationFormSheetState();
}

class _DestinationFormSheetState extends State<DestinationFormSheet> {
  static const _categories = PoiCategories.all;

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _townCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _descriptionCtrl;

  /// Pinned on the map through [LocationField]; a new destination starts with
  /// no pin and cannot be saved until one is dropped.
  double? _latitude;
  double? _longitude;
  String? _locationError;

  late final TextEditingController _hoursCtrl;
  late final TextEditingController _closedCtrl;
  late final TextEditingController _websiteCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _visitCtrl;
  late final TextEditingController _entranceCtrl;
  late final TextEditingController _mealCtrl;
  late final TextEditingController _lodgingCtrl;
  late final TextEditingController _fuelPriceCtrl;
  late String _category;

  bool get _editing => widget.destination != null;

  @override
  void initState() {
    super.initState();
    final d = widget.destination;
    _nameCtrl = TextEditingController(text: d?.name ?? '');
    _townCtrl = TextEditingController(text: d?.town ?? 'Vigan City');
    _addressCtrl = TextEditingController(text: d?.address ?? '');
    _descriptionCtrl = TextEditingController(text: d?.description ?? '');
    _latitude = d?.latitude;
    _longitude = d?.longitude;
    _hoursCtrl = TextEditingController(text: d?.openingHours ?? '');
    _closedCtrl = TextEditingController(text: d?.closedDays ?? '');
    _websiteCtrl = TextEditingController(text: d?.website ?? '');
    _phoneCtrl = TextEditingController(text: d?.phone ?? '');
    _visitCtrl = TextEditingController(
      text: d?.estimatedVisitMinutes?.toString() ?? '',
    );
    _entranceCtrl = TextEditingController(
      text: d?.entranceFeePhp?.toString() ?? '',
    );
    _mealCtrl = TextEditingController(
      text: d?.avgMealCostPhp?.toString() ?? '',
    );
    _lodgingCtrl = TextEditingController(
      text: d?.lodgingCostPerNightPhp?.toString() ?? '',
    );
    _fuelPriceCtrl = TextEditingController(
      text: d?.fuelPricePhp?.toString() ?? '',
    );
    _category = d?.category ?? _categories.first;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _townCtrl.dispose();
    _addressCtrl.dispose();
    _descriptionCtrl.dispose();
    _hoursCtrl.dispose();
    _closedCtrl.dispose();
    _websiteCtrl.dispose();
    _phoneCtrl.dispose();
    _visitCtrl.dispose();
    _entranceCtrl.dispose();
    _mealCtrl.dispose();
    _lodgingCtrl.dispose();
    _fuelPriceCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final locationOk = _latitude != null && _longitude != null;
    if (!_formKey.currentState!.validate() || !locationOk) {
      setState(() {
        _locationError = locationOk ? null : 'Pin the location on the map.';
      });
      return;
    }
    setState(() => _locationError = null);
    final existing = widget.destination;
    final destination = Destination(
      id: existing?.id ??
          'destination-${DateTime.now().microsecondsSinceEpoch}',
      name: _nameCtrl.text.trim(),
      category: _category,
      town: _townCtrl.text.trim(),
      address: _addressCtrl.text.trim().isEmpty
          ? null
          : _addressCtrl.text.trim(),
      description: _descriptionCtrl.text.trim(),
      latitude: _latitude!,
      longitude: _longitude!,
      rating: existing?.rating ?? 0,
      ratingCount: existing?.ratingCount ?? 0,
      openingHours:
          _hoursCtrl.text.trim().isEmpty ? null : _hoursCtrl.text.trim(),
      closedDays:
          _closedCtrl.text.trim().isEmpty ? null : _closedCtrl.text.trim(),
      website:
          _websiteCtrl.text.trim().isEmpty ? null : _websiteCtrl.text.trim(),
      phone: _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
      estimatedVisitMinutes: _optionalInt(_visitCtrl.text),
      entranceFeePhp: _optionalDouble(_entranceCtrl.text),
      avgMealCostPhp: _optionalDouble(_mealCtrl.text),
      lodgingCostPerNightPhp: _optionalDouble(_lodgingCtrl.text),
      fuelPricePhp: _optionalDouble(_fuelPriceCtrl.text),
      // Review metadata survives an Admin edit: only the human-readable fields
      // above are being corrected.
      verificationStatus: existing?.verificationStatus,
      serverId: existing?.serverId,
    );
    Navigator.of(context).pop(destination);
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
                      color: context.appColors.surfaceBorder,
                      borderRadius: AppRadius.allPill,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  _editing ? 'Edit destination' : 'New destination',
                  style: context.text.title,
                ),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  controller: _nameCtrl,
                  labelText: 'Name',
                  textCapitalization: TextCapitalization.words,
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Enter a name'
                      : null,
                ),
                const SizedBox(height: AppSpacing.md),
                AppDropdown<String>(
                  label: 'Category',
                  value: _category,
                  items: [
                    for (final category in _categories)
                      DropdownMenuItem(value: category, child: Text(category)),
                  ],
                  onChanged: (v) => setState(() => _category = v!),
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _townCtrl,
                  labelText: 'Town / city',
                  textCapitalization: TextCapitalization.words,
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Enter a town'
                      : null,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _addressCtrl,
                  labelText: 'Address (optional)',
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _descriptionCtrl,
                  labelText: 'Description',
                  maxLines: 3,
                  alignLabelWithHint: true,
                ),
                const SizedBox(height: AppSpacing.md),
                LocationField(
                  latitude: _latitude,
                  longitude: _longitude,
                  errorText: _locationError,
                  onChanged: (picked) => setState(() {
                    _latitude = picked.latitude;
                    _longitude = picked.longitude;
                    _locationError = null;
                  }),
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _hoursCtrl,
                  labelText: 'Opening hours (optional)',
                  hintText: 'e.g. 8:00 AM – 6:00 PM',
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _closedCtrl,
                  labelText: 'Closure note (optional)',
                  hintText: 'e.g. Closed Mondays',
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _websiteCtrl,
                  labelText: 'Website (optional)',
                  hintText: 'https://',
                  keyboardType: TextInputType.url,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _phoneCtrl,
                  labelText: 'Phone (optional)',
                  keyboardType: TextInputType.phone,
                ),
                const SizedBox(height: AppSpacing.lg),
                Text('Itinerary estimates (optional)', style: context.text.label),
                const SizedBox(height: 4),
                Text(
                  'Leave blank to use the labelled category default. These '
                  'values price the auto-itinerary budget.',
                  style: context.text.captionMuted,
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: AppTextField(
                        controller: _visitCtrl,
                        labelText: 'Visit minutes',
                        hintText: 'e.g. 60',
                        keyboardType: TextInputType.number,
                        validator: (v) => _validateOptionalNumber(
                          v,
                          min: 5,
                          max: 1440,
                          label: 'visit time',
                          integer: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: AppTextField(
                        controller: _entranceCtrl,
                        labelText: 'Entrance ₱',
                        hintText: 'e.g. 50',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (v) => _validateOptionalNumber(
                          v,
                          min: 0,
                          label: 'entrance fee',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: AppTextField(
                        controller: _mealCtrl,
                        labelText: 'Meal ₱',
                        hintText: 'e.g. 250',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (v) => _validateOptionalNumber(
                          v,
                          min: 0,
                          label: 'meal cost',
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: AppTextField(
                        controller: _lodgingCtrl,
                        labelText: 'Lodging ₱ / night',
                        hintText: 'e.g. 1200',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (v) => _validateOptionalNumber(
                          v,
                          min: 0,
                          label: 'lodging cost',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _fuelPriceCtrl,
                  labelText: 'Fuel price ₱ / litre',
                  hintText: 'Gas stations only, e.g. 62.50',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: (v) => _validateOptionalNumber(
                    v,
                    min: 0,
                    label: 'fuel price',
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Shown on Track so the Traveler can compare stations along '
                  'the route. Leave empty for other categories.',
                  style: context.text.captionMuted,
                ),
                const SizedBox(height: AppSpacing.xl),
                AppButton(
                  label: _editing ? 'Save changes' : 'Add destination',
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

  static int? _optionalInt(String value) {
    final text = value.trim();
    if (text.isEmpty) return null;
    return int.tryParse(text) ?? double.tryParse(text)?.round();
  }

  static double? _optionalDouble(String value) {
    final text = value.trim();
    if (text.isEmpty) return null;
    return double.tryParse(text);
  }

  static String? _validateOptionalNumber(
    String? value, {
    required double min,
    double? max,
    required String label,
    bool integer = false,
  }) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final parsed = double.tryParse(text);
    if (parsed == null) return 'Enter a valid $label';
    if (integer && parsed != parsed.roundToDouble()) return 'Use whole $label';
    if (parsed < min) {
      return '$label must be at least ${min.toStringAsFixed(0)}';
    }
    if (max != null && parsed > max) {
      return '$label must be at most ${max.toStringAsFixed(0)}';
    }
    return null;
  }
}
