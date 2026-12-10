import 'package:flutter/material.dart';

import '../../core/map/location_field.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/listing_media.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../data/station_service.dart';

/// Add or edit one station, including the price of every fuel product it sells.
///
/// An LGU Admin can therefore manage every station in the municipality from
/// one account: the list screen pushes this form per station, and the backend
/// scopes every write to the account that submitted the row.
class StationFormScreen extends StatefulWidget {
  final Destination? station;

  const StationFormScreen({super.key, this.station});

  @override
  State<StationFormScreen> createState() => _StationFormScreenState();
}

/// Centres the form at a readable 880 px on wide screens.
double _contentSide(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  return width > 880 ? (width - 880) / 2 : AppSpacing.screenH;
}

class _StationFormScreenState extends State<StationFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final StationStore _store = StationStore.instance;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _townCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _hoursCtrl;
  late final TextEditingController _descriptionCtrl;
  final Map<String, TextEditingController> _priceCtrls = {};
  final List<UploadFileData> _newImages = [];
  final Set<int> _removedImageIds = {};

  /// Pinned on the map through [LocationField]; a new station starts with no
  /// pin and cannot be saved until the owner drops one.
  double? _latitude;
  double? _longitude;
  String? _locationError;

  bool _saving = false;
  String? _error;

  bool get _editing => widget.station != null;

  @override
  void initState() {
    super.initState();
    final station = widget.station;
    _nameCtrl = TextEditingController(text: station?.name ?? '');
    _townCtrl = TextEditingController(text: station?.town ?? '');
    _addressCtrl = TextEditingController(text: station?.address ?? '');
    _latitude = station?.latitude;
    _longitude = station?.longitude;
    _phoneCtrl = TextEditingController(text: station?.phone ?? '');
    _hoursCtrl = TextEditingController(text: station?.openingHours ?? '');
    _descriptionCtrl = TextEditingController(text: station?.description ?? '');
    for (final fuelType in StationFuelTypes.all) {
      final price = station?.stationPrices[fuelType];
      _priceCtrls[fuelType] = TextEditingController(
        text: price == null ? '' : price.toStringAsFixed(2),
      );
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _townCtrl.dispose();
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    _hoursCtrl.dispose();
    _descriptionCtrl.dispose();
    for (final controller in _priceCtrls.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _body() => {
        'name': _nameCtrl.text.trim(),
        'town': _townCtrl.text.trim().isEmpty ? null : _townCtrl.text.trim(),
        'address': _addressCtrl.text.trim().isEmpty
            ? null
            : _addressCtrl.text.trim(),
        'latitude': _latitude!,
        'longitude': _longitude!,
        'phone': _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
        'opening_hours':
            _hoursCtrl.text.trim().isEmpty ? null : _hoursCtrl.text.trim(),
        'description': _descriptionCtrl.text.trim().isEmpty
            ? null
            : _descriptionCtrl.text.trim(),
      };

  Map<String, double> _prices() => {
        for (final entry in _priceCtrls.entries)
          if (entry.value.text.trim().isNotEmpty)
            entry.key: double.parse(entry.value.text.trim()),
      };

  Future<void> _save() async {
    if (_saving) return;
    final locationOk = _latitude != null && _longitude != null;
    if (!_formKey.currentState!.validate() || !locationOk) {
      setState(() {
        _locationError = locationOk ? null : 'Pin the location on the map.';
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _locationError = null;
    });
    try {
      final existing = widget.station;
      final Destination saved;
      if (existing == null) {
        saved = await _store.create(_body());
      } else {
        saved = await _store.update(existing.serverId!, _body());
      }
      final prices = _prices();
      if (existing != null || prices.isNotEmpty) {
        await _store.setPrices(saved.serverId!, prices);
      }
      for (final file in _newImages) {
        await _store.uploadImage(saved.serverId!, file);
      }
      for (final imageId in _removedImageIds) {
        await _store.deleteImage(saved.serverId!, imageId);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _validatePrice(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final parsed = double.tryParse(text);
    if (parsed == null) return 'Enter a price';
    if (parsed <= 0 || parsed > 300) return 'Use ₱1 – ₱300';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        title: Text(
          _editing ? 'Edit station' : 'Add station',
          style: AppType.heading,
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: ColoredBox(
          color: AppColors.background,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenH,
              AppSpacing.sm,
              AppSpacing.screenH,
              AppSpacing.sm,
            ),
            child: SizedBox(
              height: 56,
              child: AppButton(
                key: const Key('station-save'),
                label: _saving
                    ? 'Saving…'
                    : _editing
                        ? 'Save station'
                        : 'Add station',
                icon: Icons.save_rounded,
                busy: _saving,
                onTap: _save,
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              _contentSide(context),
              AppSpacing.md,
              _contentSide(context),
              AppSpacing.xl + bottomInset,
            ),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Station details', style: AppType.bodyStrong),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      key: const Key('station-name'),
                      controller: _nameCtrl,
                      labelText: 'Station name',
                      textCapitalization: TextCapitalization.words,
                      validator: (value) => (value?.trim().length ?? 0) < 2
                          ? 'Enter the station name'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      key: const Key('station-town'),
                      controller: _townCtrl,
                      labelText: 'Town / city',
                      textCapitalization: TextCapitalization.words,
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter the municipality'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _addressCtrl,
                      labelText: 'Address',
                      textCapitalization: TextCapitalization.sentences,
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
                      controller: _phoneCtrl,
                      labelText: 'Phone (optional)',
                      keyboardType: TextInputType.phone,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _hoursCtrl,
                      labelText: 'Opening hours (optional)',
                      hintText: 'Open 24 hours',
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _descriptionCtrl,
                      labelText: 'Notes (optional)',
                      maxLines: 3,
                      alignLabelWithHint: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              ListingImagesEditor(
                existing: [
                  for (final image
                      in widget.station?.images ?? const <ListingImage>[])
                    if (!_removedImageIds.contains(image.imageId)) image,
                ],
                pending: _newImages,
                busy: _saving,
                onAdd: () async {
                  final files = await pickListingImages();
                  if (!mounted || files.isEmpty) return;
                  setState(() => _newImages.addAll(files));
                },
                onRemoveExisting: (image) => setState(
                  () => _removedImageIds.add(image.imageId),
                ),
                onRemovePending: (file) =>
                    setState(() => _newImages.remove(file)),
              ),
              const SizedBox(height: AppSpacing.lg),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.local_gas_station_rounded,
                          size: 18,
                          color: AppColors.amber,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text('Fuel prices', style: AppType.bodyStrong),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Enter the price per litre for every product you sell. '
                      'Leave a product blank if the station does not carry it.',
                      style: AppType.captionMuted,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    for (final fuelType in StationFuelTypes.all) ...[
                      AppTextField(
                        key: Key('station-price-$fuelType'),
                        controller: _priceCtrls[fuelType],
                        labelText: StationFuelTypes.label(fuelType),
                        prefixText: '₱ ',
                        suffixText: 'per litre',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: _validatePrice,
                      ),
                      if (fuelType != StationFuelTypes.all.last)
                        const SizedBox(height: AppSpacing.md),
                    ],
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  _error!,
                  style: AppType.captionIn(AppColors.coral),
                ),
              ],
                const SizedBox(height: AppSpacing.lg),
            ],
          ),
        ),
      ),
    );
  }
}
