import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import 'add_form.dart';
import 'add_loader.dart';
import 'plain_error.dart';

/// 一筆交易最多幾張照片。
const maxPhotos = 5;

/// 拍照或從相簿選，加進 [form]。回傳有沒有加到照片。
Future<bool> addPhotos(
  BuildContext context,
  AddForm form,
  AddLoader loader,
) async {
  final room = maxPhotos - form.photos.length - loader.uploaded.length;
  if (room <= 0) {
    apToast(
      context,
      trKey('mobileLegacyUpTo5PhotosPerTransaction'),
      kind: ApToastKind.plain,
    );
    return false;
  }
  final source = await apPickOption<ImageSource>(
    context,
    title: trKey('uiAddPhotos'),
    options: [
      ApOption(
        ImageSource.camera,
        trKey('featuresTransactionsTakePhoto'),
        leading: const Icon(ApIcons.camera, size: 22),
      ),
      ApOption(
        ImageSource.gallery,
        trKey('mobileLegacyChooseFromGallery'),
        leading: const Icon(ApIcons.images, size: 22),
      ),
    ],
  );
  if (source == null) return false;
  // 和網頁一樣縮到最長邊 1600、JPEG 品質 82，省流量也省空間。
  final picker = ImagePicker();
  try {
    final List<XFile> picked;
    if (source.value == ImageSource.camera) {
      final shot = await picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 82,
      );
      picked = [?shot];
    } else if (room == 1) {
      // 相簿的多選至少要能選兩張。
      final one = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 82,
      );
      picked = [?one];
    } else {
      picked = await picker.pickMultiImage(
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 82,
        limit: room,
      );
    }
    form.addPhotos(picked.take(room).map((file) => file.path));
    return picked.isNotEmpty;
  } on PlatformException catch (_) {
    if (context.mounted) {
      apToast(context, trKey('uiAddPhotoDenied'), kind: ApToastKind.error);
    }
    return false;
  }
}

/// 照片在系統的暫存區，過一陣子可能已經被清掉。拿掉找不到的，回傳有沒有少。
bool dropLostPhotos(AddForm form) {
  final lost = [
    for (final path in form.photos)
      if (!File(path).existsSync()) path,
  ];
  lost.forEach(form.removePhoto);
  return lost.isNotEmpty;
}

/// 已加的照片：看大圖、刪除、再加。
Future<void> showPhotos(BuildContext context, AddForm form, AddLoader loader) =>
    apShowSheet<void>(
      context,
      title: trKey('uiAddPhotos'),
      builder: (context) => ListenableBuilder(
        listenable: form,
        builder: (context, _) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final photo in loader.uploaded)
                    _Thumb(
                      image: _network(form, photo),
                      onRemove: () =>
                          _deleteUploaded(context, form, loader, photo),
                    ),
                  for (final path in form.photos)
                    _Thumb(
                      image: FileImage(File(path)),
                      onRemove: () => form.removePhoto(path),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              ApButton.outline(
                icon: ApIcons.plus,
                label: trKey('uiAddMorePhotos'),
                onPressed: () => addPhotos(context, form, loader),
              ),
            ],
          ),
        ),
      ),
    );

NetworkImage _network(AddForm form, Map<String, dynamic> photo) {
  final api = ApiClient.instance;
  return NetworkImage(
    api.attachmentFileUrl(form.existing!.id, '${photo['id']}'),
    headers: form.pin.run(api.mediaHeaders),
  );
}

/// 刪除已經上傳的照片，會馬上生效，所以先確認。
Future<void> _deleteUploaded(
  BuildContext context,
  AddForm form,
  AddLoader loader,
  Map<String, dynamic> photo,
) async {
  final sure = await apConfirm(
    context,
    title: trKey('mobileLegacyDeletePhoto'),
    message: trKey('mobileLegacyDeleteThisUploadedPhotoThisCannotBeUndone'),
    confirmLabel: trKey('commonDelete'),
    danger: true,
  );
  if (!sure) return;
  try {
    await form.pin.run(
      () => ApiClient.instance.deleteTransactionAttachment(
        form.existing!.id,
        '${photo['id']}',
      ),
    );
    loader.uploaded.remove(photo);
    form.touch();
  } catch (error) {
    if (context.mounted) {
      apToast(context, plainError(error), kind: ApToastKind.error);
    }
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.image, required this.onRemove});

  final ImageProvider image;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return SizedBox.square(
      dimension: 104,
      child: Stack(
        children: [
          Positioned.fill(
            child: Semantics(
              button: true,
              label: trKey('uiAddViewPhoto'),
              child: Material(
                color: p.surface2,
                borderRadius: BorderRadius.circular(ApCorner.control),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _view(context, image),
                  child: Image(
                    image: image,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        Icon(ApIcons.imageOff, color: p.text3),
                  ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            end: 0,
            top: 0,
            child: IconButton(
              tooltip: trKey('uiAddRemovePhoto'),
              onPressed: onRemove,
              icon: DecoratedBox(
                decoration: BoxDecoration(
                  color: p.raised,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.lineStrong),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(ApIcons.x, size: 16, color: p.text),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 全螢幕看照片，可以放大。
void _view(BuildContext context, ImageProvider image) {
  // 照片一律配深底，淺色主題也一樣。
  const p = ApPalette.dark;
  showDialog<void>(
    context: context,
    builder: (context) => Dialog.fullscreen(
      backgroundColor: p.bg,
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                maxScale: 5,
                child: Image(
                  image: image,
                  fit: BoxFit.contain,
                  loadingBuilder: (_, child, progress) => progress == null
                      ? child
                      : const Center(child: CircularProgressIndicator()),
                  errorBuilder: (_, _, _) => Center(
                    child: Text(
                      trKey('mobileLegacyFailedToLoadPhoto'),
                      style: ApType.body.copyWith(color: p.text),
                    ),
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              end: 4,
              top: 4,
              child: ApIconButton(
                icon: ApIcons.x,
                label: trKey('commonClose'),
                color: p.text,
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
