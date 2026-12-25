import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import 'tx_actions.dart';

/// 一筆交易最多幾張照片，和記帳表單一樣。
const _maxPhotos = 5;

/// 明細裡的照片：看大圖、加、刪。照片的操作不會動到交易本身。
class TxPhotos extends StatefulWidget {
  const TxPhotos({
    super.key,
    required this.transactionId,
    required this.ids,
    required this.canWrite,
    required this.onChanged,
  });

  final String transactionId;
  final List<String> ids;
  final bool canWrite;
  final Future<void> Function() onChanged;

  @override
  State<TxPhotos> createState() => _TxPhotosState();
}

class _TxPhotosState extends State<TxPhotos> {
  bool _uploading = false;

  Future<void> _add() async {
    final source = await apPickOption<ImageSource>(
      context,
      title: trKey('uiAppTxAddPhoto'),
      options: [
        ApOption(
          ImageSource.camera,
          trKey('featuresTransactionsTakePhoto'),
          leading: const Icon(ApIcons.camera),
        ),
        ApOption(
          ImageSource.gallery,
          trKey('mobileLegacyChooseFromGallery'),
          leading: const Icon(ApIcons.images),
        ),
      ],
    );
    if (source == null) return;
    final room = _maxPhotos - widget.ids.length;
    final picker = ImagePicker();
    // 和網頁版一樣縮到最長邊 1600、品質 82，省流量。
    List<XFile> picked;
    try {
      if (source.value == ImageSource.camera || room == 1) {
        final one = await picker.pickImage(
          source: source.value,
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
    } catch (_) {
      if (mounted) {
        apToast(context, trKey('uiAppTxPhotoAccess'), kind: ApToastKind.error);
      }
      return;
    }
    if (picked.isEmpty || !mounted) return;
    setState(() => _uploading = true);
    try {
      await ApiClient.instance.uploadTransactionPhotos(widget.transactionId, [
        for (final photo in picked.take(room)) photo.path,
      ]);
      await widget.onChanged();
      if (mounted) apToast(context, trKey('uiAppTxPhotoAdded'));
    } catch (error) {
      if (mounted) {
        apToast(
          context,
          error is ApiException &&
                  error.statusCode >= 400 &&
                  error.statusCode < 500
              ? error.message
              : trKey('uiAppTxPhotoFailed'),
          kind: ApToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _open(int index) => Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _PhotoViewer(
        transactionId: widget.transactionId,
        ids: widget.ids,
        initial: index,
        canWrite: widget.canWrite,
        onDeleted: widget.onChanged,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final radius = BorderRadius.circular(ApCorner.control);
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final (index, id) in widget.ids.indexed)
          Semantics(
            button: true,
            label: trKey('uiAppTxPhotoN', {'n': index + 1}),
            child: Material(
              color: p.surface2,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _open(index),
                child: SizedBox(
                  width: 96,
                  height: 96,
                  child: _Photo(
                    transactionId: widget.transactionId,
                    id: id,
                    fit: BoxFit.cover,
                    cacheWidth: 288,
                  ),
                ),
              ),
            ),
          ),
        if (widget.canWrite && widget.ids.length < _maxPhotos)
          Semantics(
            button: true,
            label: trKey('uiAppTxAddPhoto'),
            child: Material(
              color: p.surface,
              shape: RoundedRectangleBorder(
                borderRadius: radius,
                side: BorderSide(color: p.lineStrong),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _uploading ? null : _add,
                child: SizedBox(
                  width: 96,
                  height: 96,
                  child: Center(
                    child: _uploading
                        ? const SizedBox.square(
                            dimension: 24,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(ApIcons.imagePlus, size: 24, color: p.text2),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({
    required this.transactionId,
    required this.id,
    required this.fit,
    this.cacheWidth,
    this.color,
  });

  final String transactionId;
  final String id;
  final BoxFit fit;
  final int? cacheWidth;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final api = ApiClient.instance;
    return Image.network(
      api.attachmentFileUrl(transactionId, id),
      headers: api.mediaHeaders(),
      fit: fit,
      cacheWidth: cacheWidth,
      excludeFromSemantics: true,
      errorBuilder: (context, _, _) => Center(
        child: Icon(
          ApIcons.imageOff,
          size: 24,
          color: color ?? context.ap.text3,
          semanticLabel: trKey('mobileLegacyFailedToLoadPhoto'),
        ),
      ),
    );
  }
}

class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({
    required this.transactionId,
    required this.ids,
    required this.initial,
    required this.canWrite,
    required this.onDeleted,
  });

  final String transactionId;
  final List<String> ids;
  final int initial;
  final bool canWrite;
  final Future<void> Function() onDeleted;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final _pages = PageController(initialPage: widget.initial);
  final _zoom = TransformationController();
  late int _index = widget.initial;
  bool _zoomed = false;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(() {
      final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
      if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    _zoom.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final confirmed = await apConfirm(
      context,
      title: trKey('uiAppTxPhotoDelete'),
      message: trKey('uiAppTxPhotoDeleteHint'),
      confirmLabel: trKey('commonDelete'),
      danger: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _deleting = true);
    try {
      await ApiClient.instance.deleteTransactionAttachment(
        widget.transactionId,
        widget.ids[_index],
      );
      await widget.onDeleted();
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      apToast(context, txErrorText(error), kind: ApToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 看照片時固定深色底，和系統相簿一樣。
    const p = ApPalette.dark;
    return Scaffold(
      backgroundColor: p.bg,
      body: Column(
        children: [
          ApTopBar(
            title: widget.ids.length > 1
                ? '${_index + 1}／${widget.ids.length}'
                : trKey('featuresTransactionsPhotos'),
            color: p.text,
            actions: [
              if (widget.canWrite)
                ApIconButton(
                  icon: ApIcons.trash2,
                  label: trKey('uiAppTxPhotoDelete'),
                  color: p.text,
                  onPressed: _deleting ? null : _delete,
                ),
            ],
          ),
          Expanded(
            child: PageView.builder(
              controller: _pages,
              // 放大時，左右滑是移動照片，不是換下一張。
              physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
              itemCount: widget.ids.length,
              onPageChanged: (index) {
                _zoom.value = Matrix4.identity();
                setState(() => _index = index);
              },
              itemBuilder: (context, index) => InteractiveViewer(
                transformationController: index == _index ? _zoom : null,
                panEnabled: _zoomed,
                maxScale: 5,
                child: SizedBox.expand(
                  child: _Photo(
                    transactionId: widget.transactionId,
                    id: widget.ids[index],
                    fit: BoxFit.contain,
                    color: p.text2,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
