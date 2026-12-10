import 'package:flutter/material.dart';

import '../../core/map/location_field.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_info_note.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/listing_media.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../data/place_service.dart';
import '../../data/poi_categories.dart';

/// Add or edit one Place Owner listing.
///
/// The form changes with the category: a restaurant or cafe publishes a menu,
/// a transient or hotel publishes room/rate options, and every other category
/// keeps only the shared place details.
class PlaceFormScreen extends StatefulWidget {
  final Destination? place;

  const PlaceFormScreen({super.key, this.place});

  @override
  State<PlaceFormScreen> createState() => _PlaceFormScreenState();
}

/// Centres the form at a readable 880 px on wide screens.
double _contentSide(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  return width > 880 ? (width - 880) / 2 : AppSpacing.screenH;
}

class _PlaceFormScreenState extends State<PlaceFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final PlaceStore _store = PlaceStore.instance;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _townCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _hoursCtrl;
  late final TextEditingController _descriptionCtrl;

  /// Pinned on the map through [LocationField]; a new place starts with no
  /// pin and cannot be saved until the owner drops one.
  double? _latitude;
  double? _longitude;
  String? _locationError;

  late String _category;
  final List<_MenuRow> _menuRows = [];
  final List<_RateRow> _rateRows = [];

  final List<UploadFileData> _newImages = [];
  final List<PendingDocument> _newDocuments = [];
  final Set<int> _removedImageIds = {};
  final Set<int> _removedDocumentIds = {};
  List<SupportingDocument> _documents = const [];
  bool _loadingDocuments = false;

  bool _saving = false;
  String? _error;

  bool get _editing => widget.place != null;
  bool get _isFood => PoiCategories.isFood(_category);
  bool get _isLodging => PoiCategories.isLodging(_category);

  @override
  void initState() {
    super.initState();
    final place = widget.place;
    _nameCtrl = TextEditingController(text: place?.name ?? '');
    _townCtrl = TextEditingController(text: place?.town ?? '');
    _addressCtrl = TextEditingController(text: place?.address ?? '');
    _latitude = place?.latitude;
    _longitude = place?.longitude;
    _phoneCtrl = TextEditingController(text: place?.phone ?? '');
    _hoursCtrl = TextEditingController(text: place?.openingHours ?? '');
    _descriptionCtrl = TextEditingController(text: place?.description ?? '');

    final initial = place?.category ?? PoiCategories.restaurant;
    _category = PoiCategories.placeOwner.contains(initial)
        ? initial
        : PoiCategories.other;

    for (final item in place?.menu ?? const <MenuItem>[]) {
      _menuRows.add(
        _MenuRow(
          name: item.name,
          price: item.pricePhp.toStringAsFixed(2),
          category: item.category ?? '',
          description: item.description ?? '',
        ),
      );
    }
    for (final rate in place?.rates ?? const <PlaceRate>[]) {
      _rateRows.add(
        _RateRow(
          label: rate.label,
          capacity: rate.capacity.toString(),
          nightly: rate.pricePerNightPhp.toStringAsFixed(2),
          perPerson: rate.pricePerPersonPhp?.toStringAsFixed(2) ?? '',
          description: rate.description ?? '',
        ),
      );
    }
    _ensureRows();
    if (place?.serverId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadDocuments(place!.serverId!);
      });
    }
  }

  List<ListingImage> get _images => [
        for (final image in widget.place?.images ?? const <ListingImage>[])
          if (!_removedImageIds.contains(image.imageId)) image,
      ];

  Future<void> _loadDocuments(int placeId) async {
    setState(() => _loadingDocuments = true);
    try {
      final docs = await _store.documents(placeId);
      if (mounted) setState(() => _documents = docs);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loadingDocuments = false);
    }
  }

  Future<void> _addImages() async {
    final files = await pickListingImages();
    if (files.isEmpty || !mounted) return;
    setState(() => _newImages.addAll(files));
  }

  Future<void> _addDocument() async {
    final document = await pickSupportingDocument(context);
    if (document == null || !mounted) return;
    setState(() => _newDocuments.add(document));
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _townCtrl.dispose();
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    _hoursCtrl.dispose();
    _descriptionCtrl.dispose();
    for (final row in _menuRows) {
      row.dispose();
    }
    for (final row in _rateRows) {
      row.dispose();
    }
    super.dispose();
  }

  /// A food/lodging form always shows at least one editable row, so switching
  /// category never leaves the owner staring at an empty section.
  void _ensureRows() {
    if (_isFood && _menuRows.isEmpty) _menuRows.add(_MenuRow());
    if (_isLodging && _rateRows.isEmpty) _rateRows.add(_RateRow());
  }

  void _selectCategory(String? value) {
    if (value == null || value == _category) return;
    setState(() {
      _category = value;
      _ensureRows();
      _error = null;
    });
  }

  void _addMenuRow() => setState(() => _menuRows.add(_MenuRow()));

  void _removeMenuRow(int index) {
    setState(() {
      _menuRows.removeAt(index).dispose();
      _ensureRows();
    });
  }

  void _addRateRow() => setState(() => _rateRows.add(_RateRow()));

  void _removeRateRow(int index) {
    setState(() {
      _rateRows.removeAt(index).dispose();
      _ensureRows();
    });
  }

  Map<String, dynamic> _body() => {
        'name': _nameCtrl.text.trim(),
        'category': _category,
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

  /// Parses the menu rows, returning null (and setting [_error]) when a
  /// partially filled row is invalid.
  List<MenuItem>? _menuItems() {
    final items = <MenuItem>[];
    for (final row in _menuRows) {
      if (row.isBlank) continue;
      final name = row.name.text.trim();
      if (name.isEmpty) {
        _error = 'Every menu item needs a name.';
        return null;
      }
      final price = double.tryParse(row.price.text.trim());
      if (price == null || price < 0) {
        _error = 'Enter a valid price for "$name".';
        return null;
      }
      final category = row.category.text.trim();
      final description = row.description.text.trim();
      items.add(
        MenuItem(
          name: name,
          pricePhp: price,
          category: category.isEmpty ? null : category,
          description: description.isEmpty ? null : description,
          sortOrder: items.length + 1,
        ),
      );
    }
    return items;
  }

  /// Parses the room/rate rows. See [_menuItems] for the error convention.
  List<PlaceRate>? _rates() {
    final rates = <PlaceRate>[];
    for (final row in _rateRows) {
      if (row.isBlank) continue;
      final label = row.label.text.trim();
      if (label.isEmpty) {
        _error = 'Every rate option needs a label, e.g. "Solo" or "For two".';
        return null;
      }
      final capacity = int.tryParse(row.capacity.text.trim());
      if (capacity == null || capacity < 1) {
        _error = 'Enter how many guests "$label" is for.';
        return null;
      }
      final nightly = double.tryParse(row.nightly.text.trim());
      if (nightly == null || nightly < 0) {
        _error = 'Enter a valid nightly price for "$label".';
        return null;
      }
      final perPersonText = row.perPerson.text.trim();
      final perPerson =
          perPersonText.isEmpty ? null : double.tryParse(perPersonText);
      if (perPersonText.isNotEmpty && (perPerson == null || perPerson < 0)) {
        _error = 'Enter a valid per-person price for "$label", or leave it blank.';
        return null;
      }
      final description = row.description.text.trim();
      rates.add(
        PlaceRate(
          label: label,
          capacity: capacity,
          pricePerNightPhp: nightly,
          pricePerPersonPhp: perPerson,
          description: description.isEmpty ? null : description,
          sortOrder: rates.length + 1,
        ),
      );
    }
    return rates;
  }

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
      _error = null;
      _locationError = null;
    });

    final menu = _isFood ? _menuItems() : null;
    final rates = _isLodging ? _rates() : null;
    if ((_isFood && menu == null) || (_isLodging && rates == null)) {
      setState(() {});
      return;
    }

    setState(() => _saving = true);
    try {
      final existing = widget.place;
      final Destination saved;
      if (existing == null) {
        saved = await _store.create(_body());
      } else {
        saved = await _store.update(existing.serverId!, _body());
      }
      final id = saved.serverId!;
      if (_isFood) await _store.setMenu(id, menu ?? const []);
      if (_isLodging) await _store.setRates(id, rates ?? const []);

      // Media goes up after the row exists. Supporting documents are uploaded
      // before the submit call so the backend can validate them in one step.
      for (final file in _newImages) {
        await _store.uploadImage(id, file);
      }
      for (final imageId in _removedImageIds) {
        await _store.deleteImage(id, imageId);
      }
      final uploaded = <SupportingDocument>[];
      for (final document in _newDocuments) {
        uploaded.add(
          await _store.uploadDocument(id, document.file, document.documentType),
        );
      }
      for (final documentId in _removedDocumentIds) {
        await _store.deleteDocument(id, documentId);
      }
      final documentCount =
          _documents.length - _removedDocumentIds.length + uploaded.length;

      var result = 'updated';
      final canSubmit = saved.lguStatus == 'draft' || saved.isRejected;
      if (documentCount < 1) {
        result = 'draft';
      } else if (canSubmit) {
        await _store.submit(id);
        result = 'submitted';
      }
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
          _editing ? 'Edit place' : 'Add place',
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
                key: const Key('place-save'),
                label: _saving
                    ? 'Saving…'
                    : _editing
                        ? 'Save place'
                        : 'Save and submit for review',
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
              if (_editing &&
                  (widget.place!.isRejected ||
                      (widget.place!.isDraft))) ...[
                AppInfoNote(
                  message: widget.place!.isRejected
                      ? 'This place was returned. Fix the details, then save to '
                          'submit it again. Reviewer remarks: '
                          '${widget.place!.adminRemarks ?? widget.place!.lguRemarks ?? 'None'}'
                      : 'This place is a private draft. Attach at least one '
                          'supporting document and save to send it to your LGU.',
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Place details', style: AppType.bodyStrong),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      key: const Key('place-name'),
                      controller: _nameCtrl,
                      labelText: 'Place name',
                      textCapitalization: TextCapitalization.words,
                      validator: (value) => (value?.trim().length ?? 0) < 2
                          ? 'Enter the place name'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppDropdown<String>(
                      key: const Key('place-category'),
                      label: 'Category',
                      value: _category,
                      items: [
                        for (final category in PoiCategories.placeOwner)
                          DropdownMenuItem(
                            value: category,
                            child: Text(
                              category,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _saving ? (_) {} : _selectCategory,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      key: const Key('place-town'),
                      controller: _townCtrl,
                      labelText: 'Town / city',
                      textCapitalization: TextCapitalization.words,
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter the town or city'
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
                      hintText: 'Open 8:00 AM – 9:00 PM',
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _descriptionCtrl,
                      labelText: 'Description (optional)',
                      maxLines: 3,
                      alignLabelWithHint: true,
                    ),
                  ],
                ),
              ),
              if (_isFood) ...[
                const SizedBox(height: AppSpacing.lg),
                _menuCard(),
              ],
              if (_isLodging) ...[
                const SizedBox(height: AppSpacing.lg),
                _ratesCard(),
              ],
              const SizedBox(height: AppSpacing.lg),
              ListingImagesEditor(
                existing: _images,
                pending: _newImages,
                busy: _saving,
                onAdd: _addImages,
                onRemoveExisting: (image) => setState(
                  () => _removedImageIds.add(image.imageId),
                ),
                onRemovePending: (file) => setState(
                  () => _newImages.remove(file),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              if (_loadingDocuments)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: LinearProgressIndicator(),
                )
              else
                ListingDocumentsEditor(
                  existing: [
                    for (final document in _documents)
                      if (!_removedDocumentIds.contains(document.documentId))
                        document,
                  ],
                  pending: _newDocuments,
                  busy: _saving,
                  onAdd: _addDocument,
                  onRemoveExisting: (document) => setState(
                    () => _removedDocumentIds.add(document.documentId),
                  ),
                  onRemovePending: (document) => setState(
                    () => _newDocuments.remove(document),
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.md),
                Text(_error!, style: AppType.captionIn(AppColors.coral)),
              ],
                const SizedBox(height: AppSpacing.lg),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menuCard() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.restaurant_menu_rounded,
                size: 18,
                color: AppColors.coral,
              ),
              const SizedBox(width: AppSpacing.sm),
              Text('Menu', style: AppType.bodyStrong),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'List the dishes and drinks travelers can order. The average price '
            'becomes the meal estimate in their trip budget.',
            style: AppType.captionMuted,
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < _menuRows.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.md),
            _menuRowEditor(i),
          ],
          const SizedBox(height: AppSpacing.md),
          AppButton(
            key: const Key('place-add-menu-item'),
            label: 'Add menu item',
            icon: Icons.add_rounded,
            variant: ButtonVariant.secondary,
            onTap: _addMenuRow,
          ),
        ],
      ),
    );
  }

  Widget _menuRowEditor(int index) {
    final row = _menuRows[index];
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt.withValues(alpha: 0.55),
        borderRadius: AppRadius.allMd,
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Item ${index + 1}', style: AppType.captionMuted),
              const Spacer(),
              IconButton(
                tooltip: 'Remove item',
                visualDensity: VisualDensity.compact,
                onPressed: () => _removeMenuRow(index),
                icon: const Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: AppColors.coral,
                ),
              ),
            ],
          ),
          AppTextField(
            key: Key('place-menu-name-$index'),
            controller: row.name,
            labelText: 'Dish or drink',
            textCapitalization: TextCapitalization.words,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AppTextField(
                  key: Key('place-menu-price-$index'),
                  controller: row.price,
                  labelText: 'Price',
                  prefixText: '₱ ',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppTextField(
                  key: Key('place-menu-category-$index'),
                  controller: row.category,
                  labelText: 'Group (optional)',
                  hintText: 'Main, Drink…',
                  textCapitalization: TextCapitalization.words,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          AppTextField(
            controller: row.description,
            labelText: 'Description (optional)',
            maxLines: 2,
            alignLabelWithHint: true,
          ),
        ],
      ),
    );
  }

  Widget _ratesCard() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.bedroom_parent_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Text('Room & rates', style: AppType.bodyStrong),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Add each option a guest can book — solo, for two, family room, and '
            'so on. The cheapest nightly price becomes the lodging estimate in '
            'the trip budget.',
            style: AppType.captionMuted,
          ),
          const SizedBox(height: AppSpacing.md),
          for (var i = 0; i < _rateRows.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.md),
            _rateRowEditor(i),
          ],
          const SizedBox(height: AppSpacing.md),
          AppButton(
            key: const Key('place-add-rate'),
            label: 'Add rate option',
            icon: Icons.add_rounded,
            variant: ButtonVariant.secondary,
            onTap: _addRateRow,
          ),
        ],
      ),
    );
  }

  Widget _rateRowEditor(int index) {
    final row = _rateRows[index];
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt.withValues(alpha: 0.55),
        borderRadius: AppRadius.allMd,
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Option ${index + 1}', style: AppType.captionMuted),
              const Spacer(),
              IconButton(
                tooltip: 'Remove option',
                visualDensity: VisualDensity.compact,
                onPressed: () => _removeRateRow(index),
                icon: const Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: AppColors.coral,
                ),
              ),
            ],
          ),
          AppTextField(
            key: Key('place-rate-label-$index'),
            controller: row.label,
            labelText: 'Label',
            hintText: 'Solo, For two, Family room',
            textCapitalization: TextCapitalization.words,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AppTextField(
                  key: Key('place-rate-capacity-$index'),
                  controller: row.capacity,
                  labelText: 'Good for',
                  suffixText: 'guests',
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppTextField(
                  key: Key('place-rate-night-$index'),
                  controller: row.nightly,
                  labelText: 'Per night',
                  prefixText: '₱ ',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          AppTextField(
            key: Key('place-rate-person-$index'),
            controller: row.perPerson,
            labelText: 'Per person (optional)',
            prefixText: '₱ ',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppTextField(
            controller: row.description,
            labelText: 'Description (optional)',
            maxLines: 2,
            alignLabelWithHint: true,
          ),
        ],
      ),
    );
  }
}

class _MenuRow {
  final TextEditingController name;
  final TextEditingController price;
  final TextEditingController category;
  final TextEditingController description;

  _MenuRow({
    String name = '',
    String price = '',
    String category = '',
    String description = '',
  })  : name = TextEditingController(text: name),
        price = TextEditingController(text: price),
        category = TextEditingController(text: category),
        description = TextEditingController(text: description);

  bool get isBlank =>
      name.text.trim().isEmpty &&
      price.text.trim().isEmpty &&
      category.text.trim().isEmpty &&
      description.text.trim().isEmpty;

  void dispose() {
    name.dispose();
    price.dispose();
    category.dispose();
    description.dispose();
  }
}

class _RateRow {
  final TextEditingController label;
  final TextEditingController capacity;
  final TextEditingController nightly;
  final TextEditingController perPerson;
  final TextEditingController description;

  _RateRow({
    String label = 'Solo',
    String capacity = '1',
    String nightly = '',
    String perPerson = '',
    String description = '',
  })  : label = TextEditingController(text: label),
        capacity = TextEditingController(text: capacity),
        nightly = TextEditingController(text: nightly),
        perPerson = TextEditingController(text: perPerson),
        description = TextEditingController(text: description);

  bool get isBlank =>
      label.text.trim().isEmpty &&
      capacity.text.trim().isEmpty &&
      nightly.text.trim().isEmpty &&
      perPerson.text.trim().isEmpty &&
      description.text.trim().isEmpty;

  void dispose() {
    label.dispose();
    capacity.dispose();
    nightly.dispose();
    perPerson.dispose();
    description.dispose();
  }
}
