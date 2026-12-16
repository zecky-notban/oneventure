import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../data/api_client.dart';
import '../../data/models.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_type.dart';
import '../utils/date_format.dart';
import 'app_badge.dart';
import 'app_button.dart';
import 'app_card.dart';
import 'app_dialog.dart';
import 'app_snack_bar.dart';
import 'smart_image.dart';

/// Common document categories offered as suggestions. The field is free text,
/// so an owner is never limited to this list.
const List<String> commonDocumentTypes = [
  'Business permit',
  "Mayor's permit",
  'BIR registration',
  'DTI registration',
  'SEC registration',
  'Proof of ownership',
  'Other supporting document',
];

/// A document the owner picked but has not uploaded yet.
class PendingDocument {
  final UploadFileData file;
  final String documentType;

  const PendingDocument({required this.file, required this.documentType});
}

const XTypeGroup _imageTypes = XTypeGroup(
  label: 'Images',
  extensions: ['jpg', 'jpeg', 'png', 'webp'],
);

const XTypeGroup _documentTypes = XTypeGroup(
  label: 'Documents',
  extensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
);

/// Picks one image or PDF from the device.
Future<UploadFileData?> pickListingFile() async {
  final picked = await openFile(acceptedTypeGroups: const [_documentTypes]);
  if (picked == null) return null;
  return UploadFileData(name: picked.name, bytes: await picked.readAsBytes());
}

/// Picks several listing images at once.
Future<List<UploadFileData>> pickListingImages() async {
  final picked = await openFiles(acceptedTypeGroups: const [_imageTypes]);
  final files = <UploadFileData>[];
  for (final item in picked) {
    files.add(UploadFileData(name: item.name, bytes: await item.readAsBytes()));
  }
  return files;
}

/// Asks for a document category after a file is picked.
Future<PendingDocument?> pickSupportingDocument(BuildContext context) async {
  final file = await pickListingFile();
  if (file == null || !context.mounted) return null;
  final controller = TextEditingController(text: 'Business permit');
  final type = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Document category'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'What is this document? Examples: business permit, BIR '
            'registration, mayor\'s permit, proof of ownership.',
            style: context.text.caption,
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('document-type'),
            controller: controller,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Document category'),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final suggestion in commonDocumentTypes)
                ActionChip(
                  label: Text(suggestion),
                  onPressed: () => controller.text = suggestion,
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final value = controller.text.trim();
            Navigator.of(dialogContext).pop(
              value.isEmpty ? 'Supporting document' : value,
            );
          },
          child: const Text('Attach'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (type == null) return null;
  return PendingDocument(file: file, documentType: type);
}

/// Optional image editor used by the place and station forms.
class ListingImagesEditor extends StatelessWidget {
  final List<ListingImage> existing;
  final List<UploadFileData> pending;
  final bool busy;
  final VoidCallback onAdd;
  final ValueChanged<ListingImage> onRemoveExisting;
  final ValueChanged<UploadFileData> onRemovePending;

  const ListingImagesEditor({
    super.key,
    required this.existing,
    required this.pending,
    required this.busy,
    required this.onAdd,
    required this.onRemoveExisting,
    required this.onRemovePending,
  });

  @override
  Widget build(BuildContext context) {
    final total = existing.length + pending.length;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.photo_library_outlined,
                size: 18,
                color: context.appColors.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text('Photos (optional)', style: context.text.bodyStrong),
              ),
              AppBadge(
                label: total == 0 ? 'None yet' : '$total photo${total == 1 ? '' : 's'}',
                tone: BadgeTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Add several clear photos. JPG, PNG, or WebP, up to 5 MB each. '
            'The first photo is the cover travelers see.',
            style: context.text.captionMuted,
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final image in existing)
                _MediaTile(
                  onRemove: busy ? null : () => onRemoveExisting(image),
                  child: SmartImage(
                    url: image.url,
                    headers: ApiClient.instance.authHeaders,
                    cacheWidth: 400,
                  ),
                ),
              for (final file in pending)
                _MediaTile(
                  label: 'Ready to upload',
                  onRemove: busy ? null : () => onRemovePending(file),
                  child: Image.memory(
                    Uint8List.fromList(file.bytes),
                    fit: BoxFit.cover,
                    cacheWidth: 400,
                  ),
                ),
              _AddTile(
                label: 'Add photos',
                icon: Icons.add_photo_alternate_outlined,
                onTap: busy ? null : onAdd,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The mandatory supporting-document editor.
class ListingDocumentsEditor extends StatelessWidget {
  final List<SupportingDocument> existing;
  final List<PendingDocument> pending;
  final bool busy;
  final VoidCallback onAdd;
  final ValueChanged<SupportingDocument> onRemoveExisting;
  final ValueChanged<PendingDocument> onRemovePending;

  const ListingDocumentsEditor({
    super.key,
    required this.existing,
    required this.pending,
    required this.busy,
    required this.onAdd,
    required this.onRemoveExisting,
    required this.onRemovePending,
  });

  @override
  Widget build(BuildContext context) {
    final total = existing.length + pending.length;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 18,
                color: context.appColors.amber,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Supporting documents (required)',
                  style: context.text.bodyStrong,
                ),
              ),
              AppBadge(
                label: total == 0 ? 'Required' : '$total attached',
                tone: total == 0 ? BadgeTone.warning : BadgeTone.success,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Attach at least one: business permit, BIR registration, mayor\'s '
            'permit, DTI or SEC registration, or another government-issued '
            'document. These stay private and are shown only to the reviewers.',
            style: context.text.captionMuted,
          ),
          const SizedBox(height: AppSpacing.md),
          for (final document in existing)
            _DocumentRow(
              category: document.documentType,
              fileName: document.fileName,
              meta: [
                if (document.uploadedAt != null)
                  formatDateTime(document.uploadedAt!),
                _fileSize(document.sizeBytes),
              ].join(' · '),
              onRemove: busy ? null : () => onRemoveExisting(document),
            ),
          for (final document in pending)
            _DocumentRow(
              category: document.documentType,
              fileName: document.file.name,
              meta: 'Ready to upload',
              onRemove: busy ? null : () => onRemovePending(document),
            ),
          if (total == 0)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: context.appColors.amber.withValues(alpha: 0.08),
                borderRadius: AppRadius.allMd,
                border: Border.all(
                  color: context.appColors.amber.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                'A place cannot be submitted without at least one document.',
                style: context.text.captionIn(context.appColors.amber),
              ),
            ),
          const SizedBox(height: AppSpacing.md),
          AppButton(
            key: const Key('add-supporting-document'),
            label: 'Attach a document',
            icon: Icons.attach_file_rounded,
            variant: ButtonVariant.secondary,
            onTap: busy ? null : onAdd,
          ),
        ],
      ),
    );
  }
}

String _fileSize(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024).ceil()} KB';
}

class _MediaTile extends StatelessWidget {
  final Widget child;
  final String? label;
  final VoidCallback? onRemove;

  const _MediaTile({required this.child, this.label, this.onRemove});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 132,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              ClipRRect(
                borderRadius: AppRadius.allMd,
                child: SizedBox(width: 132, height: 100, child: child),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: Material(
                  color: context.appColors.background.withValues(alpha: 0.9),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onRemove,
                    child: Padding(
                      padding: EdgeInsets.all(5),
                      child: Icon(
                        Icons.close_rounded,
                        size: 15,
                        color: context.appColors.coral,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (label != null) ...[
            const SizedBox(height: 3),
            Text(label!, style: context.text.captionMuted),
          ],
        ],
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  const _AddTile({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.allMd,
      child: Container(
        width: 132,
        height: 100,
        decoration: BoxDecoration(
          color: context.appColors.surfaceAlt.withValues(alpha: 0.6),
          borderRadius: AppRadius.allMd,
          border: Border.all(color: context.appColors.cardBorder),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: context.appColors.primary, size: 24),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              style: context.text.caption.copyWith(color: context.appColors.primary),
            ),
          ],
        ),
      ),
    );
  }
}

class _DocumentRow extends StatelessWidget {
  final String category;
  final String fileName;
  final String meta;
  final VoidCallback? onRemove;

  const _DocumentRow({
    required this.category,
    required this.fileName,
    required this.meta,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: context.appColors.surfaceAlt.withValues(alpha: 0.55),
        borderRadius: AppRadius.allMd,
        border: Border.all(color: context.appColors.cardBorder),
      ),
      child: Row(
        children: [
          Icon(
            Icons.description_outlined,
            size: 20,
            color: context.appColors.primary,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(category, style: context.text.bodyStrong),
                Text(
                  fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.captionMuted,
                ),
                Text(meta, style: context.text.captionMuted),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove document',
            onPressed: onRemove,
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: context.appColors.coral,
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-screen preview of an approved listing's public images.
class ListingGallery extends StatelessWidget {
  final List<ListingImage> images;
  final IconData fallbackIcon;

  const ListingGallery({
    super.key,
    required this.images,
    this.fallbackIcon = Icons.landscape_rounded,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 16 / 10,
          child: ClipRRect(
            borderRadius: AppRadius.allLg,
            child: SmartImage(
              url: images.isEmpty ? null : images.first.url,
              fallbackIcon: fallbackIcon,
            ),
          ),
        ),
        if (images.length > 1) ...[
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            height: 78,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: images.length,
              separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
              itemBuilder: (context, index) => InkWell(
                onTap: () => openImagePreview(
                  context,
                  imageUrl: images[index].url,
                  caption: images[index].caption,
                ),
                child: ClipRRect(
                  borderRadius: AppRadius.allSm,
                  child: SizedBox(
                    width: 104,
                    child: SmartImage(
                      url: images[index].url,
                      fallbackIcon: fallbackIcon,
                      cacheWidth: 320,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Opens one image with pinch/scroll zoom.
Future<void> openImagePreview(
  BuildContext context, {
  required String imageUrl,
  String? caption,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      insetPadding: const EdgeInsets.all(AppSpacing.md),
      backgroundColor: context.appColors.background,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100, maxHeight: 820),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.xs,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      caption == null || caption.isEmpty
                          ? 'Listing photo'
                          : caption,
                      style: context.text.bodyStrong,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Flexible(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 5,
                child: SmartImage(
                  url: imageUrl,
                  fit: BoxFit.contain,
                  headers: ApiClient.instance.authHeaders,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A confidential document card. Image documents open in a zoomable viewer;
/// PDFs show their metadata, with an authorised download action.
class SecureDocumentTile extends StatelessWidget {
  final SupportingDocument document;

  const SecureDocumentTile({super.key, required this.document});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: context.appColors.surfaceAlt.withValues(alpha: 0.55),
        borderRadius: AppRadius.allMd,
        border: Border.all(color: context.appColors.cardBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: context.appColors.amber.withValues(alpha: 0.12),
              borderRadius: AppRadius.allSm,
            ),
            child: Icon(
              document.isPdf
                  ? Icons.picture_as_pdf_outlined
                  : Icons.image_outlined,
              color: context.appColors.amber,
              size: 22,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(document.documentType, style: context.text.bodyStrong),
                Text(
                  document.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.captionMuted,
                ),
                Text(
                  [
                    if (document.uploadedAt != null)
                      formatDateTime(document.uploadedAt!),
                    _fileSize(document.sizeBytes),
                  ].join(' · '),
                  style: context.text.captionMuted,
                ),
              ],
            ),
          ),
          if (document.isImage)
            TextButton(
              onPressed: () => openImagePreview(
                context,
                imageUrl: document.url,
                caption: document.documentType,
              ),
              child: const Text('View'),
            ),
          IconButton(
            tooltip: 'Download securely',
            onPressed: () => _download(context),
            icon: const Icon(Icons.download_outlined),
          ),
        ],
      ),
    );
  }

  Future<void> _download(BuildContext context) async {
    try {
      final bytes = await ApiClient.instance.downloadDocument(
        document.downloadUrl,
      );
      final parts = document.fileName.split('.');
      final extension = parts.length > 1 ? parts.last.toLowerCase() : 'pdf';
      final base = parts.length > 1
          ? parts.sublist(0, parts.length - 1).join('.')
          : document.fileName;
      await FileSaver.instance.saveFile(
        name: base.isEmpty ? 'document' : base,
        bytes: Uint8List.fromList(bytes),
        fileExtension: extension,
        mimeType: switch (extension) {
          'pdf' => MimeType.pdf,
          'png' => MimeType.png,
          'jpg' || 'jpeg' => MimeType.jpeg,
          _ => MimeType.other,
        },
      );
      if (!context.mounted) return;
      showAppSnack(context, 'Saved ${document.fileName}.');
    } on ApiException catch (error) {
      if (context.mounted) showAppSnack(context, error.message);
    } catch (_) {
      if (context.mounted) {
        showAppSnack(context, 'The document could not be saved.');
      }
    }
  }
}

/// Confirmation dialog used before an approval or rejection.
Future<bool> confirmReviewAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) =>
    showConfirmDialog(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      destructive: destructive,
      icon: destructive
          ? Icons.cancel_outlined
          : Icons.check_circle_outline_rounded,
    );
