import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_chip.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/app_text_field.dart';
import '../../data/app_store.dart';
import '../../data/gps_service.dart';
import '../../data/models.dart';
import '../../data/planner_models.dart';
import '../../data/planner_service.dart';
import '../../data/vehicle_body_types.dart';
import '../../core/widgets/app_search_field.dart';
import 'planner_ui.dart';
import 'recommendations_screen.dart';

class _StartPoint {
  final String name;
  final double latitude;
  final double longitude;
  const _StartPoint(this.name, this.latitude, this.longitude);
}

const _startPoints = [
  _StartPoint('Vigan City Plaza', 17.5747, 120.3869),
  _StartPoint('Bantay', 17.5831, 120.3926),
  _StartPoint('Sinait', 17.8662, 120.4578),
  _StartPoint('Cabugao', 17.7929, 120.4556),
];

const _budgetPresets = [
  RangeValues(4000, 8000),
  RangeValues(8000, 12000),
  RangeValues(12000, 18000),
  RangeValues(18000, 25000),
];

/// Name given to the device position when it is the starting point.
const _currentLocationName = 'Current location';

/// Step 1 of planning: the whole trip's inputs, one screen at a time.
///
/// Trip length, party size, budget, interests, vehicle, and notes are collected
/// here. Nothing is scored locally: the next screen asks the backend.
class TripSetupScreen extends StatefulWidget {
  const TripSetupScreen({super.key});

  @override
  State<TripSetupScreen> createState() => _TripSetupScreenState();
}

class _TripSetupScreenState extends State<TripSetupScreen> {
  final PlannerStore _store = PlannerStore.instance;
  final GpsService _gps = GpsService();
  final TextEditingController _notes = TextEditingController();
  final TextEditingController _vehicleSearchCtrl = TextEditingController();

  late TripPreferences _draft;
  late Set<String> _interests;
  late _StartPoint _start;
  late RangeValues _budget;
  int _step = 0;

  GpsFix? _fix;
  bool _locating = false;
  bool _startFromHere = false;

  /// Vehicle catalog narrowing on the picker step, mirroring the Admin's
  /// vehicle manager: body-type chips plus a keyword search.
  String _vehicleQuery = '';
  String _vehicleBodyType = 'All';

  static const _steps = [
    'Your trip',
    'Budget & interests',
    'Vehicle & start',
    'Review',
  ];

  @override
  void initState() {
    super.initState();
    final prefs = _store.preferences;
    final vehicles = AppStore.instance.vehicles;
    _draft = prefs.vehicleId.isEmpty && vehicles.isNotEmpty
        ? prefs.copyWith(vehicleId: vehicles.first.id)
        : prefs;
    _notes.text = prefs.notes;
    _interests = {...prefs.interests};
    _startFromHere = prefs.startFromCurrentLocation;
    _start = _startFromHere
        ? _StartPoint(_currentLocationName, prefs.startLat, prefs.startLon)
        : _startPoints.firstWhere(
            (point) => point.name == prefs.startName,
            orElse: () => _startPoints.first,
          );
    _budget = budgetRangeFor(prefs);
    if (!_startFromHere && _start.name == _startPoints.first.name) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _locate(quiet: true));
    }
  }

  @override
  void dispose() {
    _notes.dispose();
    _vehicleSearchCtrl.dispose();
    _gps.dispose();
    super.dispose();
  }

  /// Reads the device position and makes it the trip's starting point.
  Future<void> _locate({bool quiet = false}) async {
    if (_locating) return;
    setState(() => _locating = true);
    final fix = await _gps.currentPosition();
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (fix == null || fix.latitude.isNaN || fix.longitude.isNaN) return;
      _fix = fix;
      _start = _StartPoint(_currentLocationName, fix.latitude, fix.longitude);
      _startFromHere = true;
    });
    if (_fix == null && !quiet) {
      showAppSnack(
        context,
        'Turn on location to start the trip from where you are.',
      );
    }
  }

  String get _locationDetail {
    if (_locating) return 'Finding your position…';
    final fix = _fix;
    if (fix == null) return 'Turn on location to start from your position';
    return '${fix.latitude.toStringAsFixed(4)}, '
        '${fix.longitude.toStringAsFixed(4)} · every leg and the fuel '
        'estimate start here';
  }

  void _apply() {
    _store.updatePreferences(_draft.copyWith(
      startName: _start.name,
      startLat: _start.latitude,
      startLon: _start.longitude,
      travelers: _draft.travelers,
      days: _draft.days,
      budget: _budget.end,
      budgetMin: _budget.start,
      interests: _interests,
      notes: _notes.text.trim(),
      vehicleId: _draft.vehicleId,
      startDate: DateTime.now(),
      startFromCurrentLocation: _startFromHere,
    ));
  }

  Future<void> _next() async {
    if (_step < _steps.length - 1) {
      _apply();
      setState(() => _step += 1);
      return;
    }
    _apply();
    await _store.load();
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const RecommendationsScreen()),
    );
  }

  void _back() {
    if (_step == 0) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _step -= 1);
  }

  @override
  Widget build(BuildContext context) {
    return PlannerScaffold(
      title: 'Plan a trip',
      subtitle: 'Step ${_step + 1} of ${_steps.length} · ${_steps[_step]}',
      bottomBar: Row(
        children: [
          if (_step > 0) ...[
            SizedBox(
              width: 96,
              child: AppButton(
                label: 'Back',
                variant: ButtonVariant.secondary,
                onTap: _back,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          Expanded(
            child: AppButton(
              label: _step == _steps.length - 1
                  ? 'Find destinations'
                  : 'Continue',
              icon: Icons.arrow_forward_rounded,
              onTap: _next,
            ),
          ),
        ],
      ),
      children: [
        PlannerStepDots(count: _steps.length, current: _step),
        const SizedBox(height: AppSpacing.lg),
        if (_step == 0) _tripStep(),
        if (_step == 1) _budgetStep(),
        if (_step == 2) _vehicleStep(),
        if (_step == 3) _reviewStep(),
        const SizedBox(height: AppSpacing.lg),
        const PlannerDemoNote(),
      ],
    );
  }

  Widget _tripStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          child: Column(
            children: [
              PlannerCounter(
                label: 'Travelers',
                helper: 'Everyone in the vehicle',
                value: _draft.travelers,
                min: 1,
                max: 12,
                onChanged: (value) =>
                    setState(() => _draft = _draft.copyWith(travelers: value)),
              ),
              const Divider(height: AppSpacing.xl),
              PlannerCounter(
                label: 'Travel days',
                helper: 'A 3-day trip sleeps two nights',
                value: _draft.days,
                min: 1,
                max: 6,
                onChanged: (value) =>
                    setState(() => _draft = _draft.copyWith(days: value)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _budgetStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlannerSection(
          title: 'Budget range',
          caption: 'Fuel, meals, rooms, entrance fees, and the return home '
              'all count against the top of this range. The server only '
              'proposes stops whose whole trip fits.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: PlannerStat(
                      label: 'At least',
                      value: peso(_budget.start),
                    ),
                  ),
                  Expanded(
                    child: PlannerStat(
                      label: 'At most',
                      value: peso(_budget.end),
                    ),
                  ),
                ],
              ),
              RangeSlider(
                values: _budget,
                min: budgetSliderMin,
                max: budgetSliderMax,
                divisions:
                    ((budgetSliderMax - budgetSliderMin) / budgetSliderStep)
                        .round(),
                labels: RangeLabels(peso(_budget.start), peso(_budget.end)),
                onChanged: (values) => setState(() => _budget = values),
              ),
              Text(
                '${_draft.travelers} '
                '${_draft.travelers == 1 ? 'traveler' : 'travelers'} · '
                '${_draft.days} days · at most '
                '${peso(_budget.end / _draft.travelers)} per traveler',
                style: context.text.captionMuted,
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final preset in _budgetPresets)
                    AppFilterChip(
                      label: '${peso(preset.start)}–${peso(preset.end)}',
                      selected: _budget == preset,
                      onTap: () => setState(() => _budget = preset),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        PlannerSection(
          title: 'What do you want to see?',
          caption: 'Leave all unselected to consider every category.',
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              for (final entry in plannerInterests.entries)
                AppFilterChip(
                  label: entry.value,
                  icon: Icons.category_rounded,
                  selected: _interests.contains(entry.key),
                  onTap: () => setState(() {
                    if (!_interests.add(entry.key)) {
                      _interests.remove(entry.key);
                    }
                  }),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        PlannerSection(
          title: 'Anything else?',
          caption: 'Optional. The server folds this into the ranking text.',
          child: AppTextField(
            controller: _notes,
            labelText: 'Notes for the recommender',
            hintText: 'e.g. quiet places, local food, no long walks',
            maxLines: 3,
            alignLabelWithHint: true,
            textCapitalization: TextCapitalization.sentences,
          ),
        ),
      ],
    );
  }

  Widget _vehicleStep() {
    final vehicles = AppStore.instance.vehicles;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlannerSection(
          title: 'Starting location',
          caption: 'Every leg, the fuel figure, and the return home count from '
              'this point.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppCard(
                onTap: _locating ? null : _locate,
                borderColor: _startFromHere ? context.appColors.primary : null,
                child: Row(
                  children: [
                    Icon(
                      Icons.my_location_rounded,
                      color: _startFromHere
                          ? context.appColors.primary
                          : context.appColors.textSecondary,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Where I am now', style: context.text.bodyStrong),
                          Text(_locationDetail, style: context.text.captionMuted),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    if (_locating)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      Icon(
                        _startFromHere
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: _startFromHere
                            ? context.appColors.primary
                            : context.appColors.textFaint,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text('Or start from a known place', style: context.text.captionMuted),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final point in _startPoints)
                    AppFilterChip(
                      label: point.name,
                      icon: Icons.trip_origin_rounded,
                      selected: !_startFromHere && _start.name == point.name,
                      onTap: () => setState(() {
                        _start = point;
                        _startFromHere = false;
                      }),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Builder(builder: (context) {
          // Narrow the catalog the same way the Admin's vehicle manager does:
          // body-type chips first, then a keyword search across the model,
          // fuel type, and body type. The picked vehicle stays picked even
          // when filters hide its row; the review step still shows it.
          final slug = VehicleBodyTypes.slugFor(_vehicleBodyType);
          final filtered = vehicles
              .where((vehicle) => VehicleBodyTypes.matches(vehicle, slug))
              .where(
                (vehicle) => VehicleBodyTypes.matchesQuery(
                  vehicle,
                  _vehicleQuery,
                ),
              )
              .toList(growable: false);
          final filtering =
              _vehicleQuery.trim().isNotEmpty || _vehicleBodyType != 'All';
          return PlannerSection(
            title: 'Vehicle',
            caption: filtering
                ? '${filtered.length} of ${vehicles.length} vehicles match'
                : 'The rated efficiency and engine details feed the server\'s '
                    'fuel prediction.',
            child: vehicles.isEmpty
                ? AppCard(
                    child: Text(
                      'No vehicles are in the catalog yet. Add one in Admin, '
                      'then reload the app.',
                      style: context.text.caption,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppSearchField(
                        controller: _vehicleSearchCtrl,
                        hintText: 'Search model or fuel type',
                        onChanged: (value) =>
                            setState(() => _vehicleQuery = value),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      SizedBox(
                        height: kMinTouchTarget,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final bodyType in VehicleBodyTypes.entries) ...[
                              AppFilterChip(
                                label: bodyType.$1,
                                selected: _vehicleBodyType == bodyType.$1,
                                onTap: () => setState(
                                  () => _vehicleBodyType = bodyType.$1,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      if (filtered.isEmpty)
                        AppCard(
                          child: Column(
                            children: [
                              Icon(
                                Icons.directions_car_outlined,
                                size: 24,
                                color: context.appColors.textFaint,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                'No vehicles match',
                                style: context.text.bodyStrong,
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                'Try another type, model, or fuel.',
                                style: context.text.captionMuted,
                              ),
                            ],
                          ),
                        )
                      else
                        Column(
                          children: [
                            for (final vehicle in filtered) ...[
                              _VehicleCard(
                                vehicle: vehicle,
                                selected: _draft.vehicleId == vehicle.id,
                                onTap: () => setState(
                                  () => _draft =
                                      _draft.copyWith(vehicleId: vehicle.id),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                            ],
                          ],
                        ),
                    ],
                  ),
          );
        }),
      ],
    );
  }

  Widget _reviewStep() {
    final vehicle = _draft.vehicle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PlannerStat(
                label: 'The trip',
                value: '${_draft.days} days · ${_draft.travelers} travelers',
                note: 'from '
                    '${_startFromHere ? 'where you are now' : _start.name}',
              ),
              const Divider(height: AppSpacing.xl),
              PlannerStat(
                label: 'Budget',
                value: '${peso(_budget.start)}–${peso(_budget.end)}',
                note: '${peso(_budget.end / _draft.travelers)} per traveler '
                    'at most · entire trip',
              ),
              const Divider(height: AppSpacing.xl),
              PlannerStat(
                label: 'Vehicle',
                value: vehicle?.type ?? 'Not selected',
                note: vehicle == null
                    ? 'Add a vehicle in Admin'
                    : '${vehicle.ratedKmPerLitre.toStringAsFixed(1)} km/L · '
                        '${vehicle.fuelType.label}',
              ),
              const Divider(height: AppSpacing.xl),
              PlannerStat(
                label: 'Interests',
                value: _interests.isEmpty
                    ? 'Everything'
                    : '${_interests.length} categories',
                note: _interests.isEmpty
                    ? 'All destination categories are considered'
                    : _interests
                        .map((key) => plannerInterests[key] ?? key)
                        .join(' · '),
              ),
              if (_notes.text.trim().isNotEmpty) ...[
                const Divider(height: AppSpacing.xl),
                PlannerStat(
                  label: 'Notes',
                  value: _notes.text.trim(),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppCard(
          color: context.appColors.surfaceAlt,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.auto_awesome_rounded,
                  size: 18, color: context.appColors.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Next, the oneVenture server ranks destinations for your trip. '
                  'Nothing is added to the plan until you select it, and every '
                  'stop stays replaceable.',
                  style: context.text.caption,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _VehicleCard extends StatelessWidget {
  final Vehicle vehicle;
  final bool selected;
  final VoidCallback onTap;

  const _VehicleCard({
    required this.vehicle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final detail = [
      '${vehicle.ratedKmPerLitre.toStringAsFixed(1)} km/L',
      vehicle.fuelType.label,
      if (vehicle.modelYear != null) '${vehicle.modelYear}',
      if (vehicle.engineDisplacementCc != null)
        '${vehicle.engineDisplacementCc} cc',
    ].join(' · ');
    return AppCard(
      onTap: onTap,
      borderColor: selected ? context.appColors.primary : null,
      child: Row(
        children: [
          Icon(
            vehicle.icon,
            color: selected ? context.appColors.primary : context.appColors.textSecondary,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(vehicle.type, style: context.text.bodyStrong),
                Text(detail, style: context.text.captionMuted),
              ],
            ),
          ),
          Icon(
            selected
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            color: selected ? context.appColors.primary : context.appColors.textFaint,
          ),
        ],
      ),
    );
  }
}
