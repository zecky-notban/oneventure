import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_empty_state.dart';
import '../../core/widgets/app_loading.dart';
import '../../core/widgets/app_page_header.dart';
import '../../core/widgets/app_search_field.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/listing_media.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../data/place_service.dart';
import '../../data/poi_categories.dart';

/// Search the approved places that still have no owner and ask an Admin to
/// hand one over. A request is not ownership: the place only moves onto the
/// owner's account when the Admin approves it.
class PlaceClaimScreen extends StatefulWidget {
  const PlaceClaimScreen({super.key});

  @override
  State<PlaceClaimScreen> createState() => _PlaceClaimScreenState();
}

class _PlaceClaimScreenState extends State<PlaceClaimScreen> {
  final PlaceStore _store = PlaceStore.instance;
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  bool _searching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Deferred one frame: the shell's IndexedStack builds every tab at once,
    // and a store notification raised mid-build would mark a sibling dirty.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({String? search}) async {
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      await Future.wait([
        _store.loadClaims(),
        _store.loadClaimable(search: search),
      ]);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(_load(search: value));
    });
  }

  Future<void> _request(Destination place) async {
    final id = place.serverId;
    if (id == null) return;
    final result = await _askDetails(place);
    if (result == null || !mounted) return;
    try {
      await _store.requestClaim(
        id,
        message: result.message,
        documents: [for (final doc in result.documents) doc.file],
        documentTypes: [for (final doc in result.documents) doc.documentType],
      );
      if (!mounted) return;
      showAppSnack(
        context,
        'Request sent for ${place.name}. A reviewer will check your documents.',
      );
    } on ApiException catch (error) {
      if (mounted) showAppSnack(context, error.message);
    }
  }

  Future<({String message, List<PendingDocument> documents})?> _askDetails(
    Destination place,
  ) async {
    final controller = TextEditingController();
    final documents = <PendingDocument>[];
    String? validation;
    final submitted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Request ${place.name}'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tell the reviewer how you are connected to this place and '
                    'attach proof of ownership or authorization. At least one '
                    'document is required.',
                    style: context.text.caption,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    key: const Key('place-claim-message'),
                    controller: controller,
                    maxLines: 3,
                    style: context.text.body,
                    decoration: const InputDecoration(
                      hintText: 'e.g. I operate this restaurant',
                      labelText: 'Message (optional)',
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  for (final document in documents)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.description_outlined,
                        color: context.appColors.primary,
                      ),
                      title: Text(document.documentType, style: context.text.caption),
                      subtitle: Text(
                        document.file.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.captionMuted,
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () =>
                            setDialogState(() => documents.remove(document)),
                      ),
                    ),
                  OutlinedButton.icon(
                    key: const Key('claim-add-document'),
                    onPressed: () async {
                      final document = await pickSupportingDocument(
                        dialogContext,
                      );
                      if (document != null) {
                        setDialogState(() => documents.add(document));
                      }
                    },
                    icon: const Icon(Icons.attach_file_rounded, size: 18),
                    label: const Text('Attach supporting document'),
                  ),
                  if (validation != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      validation!,
                      style: context.text.captionIn(context.appColors.coral),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                if (documents.isEmpty) {
                  setDialogState(
                    () => validation =
                        'Attach at least one supporting document.',
                  );
                  return;
                }
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Send request'),
            ),
          ],
        ),
      ),
    );
    final message = controller.text.trim();
    controller.dispose();
    if (submitted != true) return null;
    return (message: message, documents: documents);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final places = _store.claimable;
        return SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: () => _load(search: _searchCtrl.text),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenH,
                AppSpacing.lg,
                AppSpacing.screenH,
                AppSpacing.xl,
              ),
              children: [
                const AppPageHeader(
                  title: 'Find a place',
                  subtitle:
                      'These approved places have no owner yet. Request one '
                      'and an Admin will review the transfer.',
                ),
                const SizedBox(height: AppSpacing.lg),
                AppSearchField(
                  controller: _searchCtrl,
                  hintText: 'Search by name, town, or category',
                  onChanged: _onSearchChanged,
                ),
                const SizedBox(height: AppSpacing.lg),
                if (_searching && places.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                    child: AppLoading(label: 'Looking for places…'),
                  )
                else if (_error != null && places.isEmpty)
                  AppEmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: 'Could not load places',
                    message: _error!,
                    action: AppButton(
                      label: 'Try again',
                      icon: Icons.refresh_rounded,
                      onTap: () => _load(search: _searchCtrl.text),
                    ),
                  )
                else if (places.isEmpty)
                  const AppEmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'No unowned places found',
                    message:
                        'Try a broader search. Places already managed by '
                        'another owner do not appear here.',
                  )
                else
                  for (final place in places)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: _ClaimableCard(
                        place: place,
                        claim: _store.claimFor(place.serverId ?? -1),
                        onRequest: () => _request(place),
                      ),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ClaimableCard extends StatelessWidget {
  final Destination place;
  final PlaceClaim? claim;
  final VoidCallback onRequest;

  const _ClaimableCard({
    required this.place,
    required this.claim,
    required this.onRequest,
  });

  @override
  Widget build(BuildContext context) {
    final location = place.town.isEmpty ? place.address : place.town;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: context.appColors.primary.withValues(alpha: 0.10),
                  borderRadius: AppRadius.allSm,
                ),
                child: Icon(
                  PoiCategories.iconFor(place.category),
                  size: 19,
                  color: context.appColors.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyStrong,
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        AppBadge(
                          label: place.category,
                          tone: place.isRestaurant
                              ? BadgeTone.food
                              : BadgeTone.neutral,
                        ),
                        if (location != null && location.isNotEmpty)
                          Text(
                            location,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.captionMuted,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (place.description.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              place.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.caption,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          if (claim != null && claim!.isPending)
            Row(
              children: [
                const AppBadge(
                  label: 'Request pending',
                  tone: BadgeTone.warning,
                  icon: Icons.hourglass_top_rounded,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'An Admin is reviewing your request.',
                    style: context.text.captionMuted,
                  ),
                ),
              ],
            )
          else
            AppButton(
              key: Key('place-claim-${place.serverId}'),
              label: 'Request this place',
              icon: Icons.assignment_turned_in_outlined,
              variant: ButtonVariant.secondary,
              onTap: onRequest,
            ),
        ],
      ),
    );
  }
}
