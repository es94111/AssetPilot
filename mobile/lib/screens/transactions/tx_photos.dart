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

  /// 縮圖和大圖用同一個標籤，打開時才會從縮圖放大。同一筆交易可能同時開在兩個分頁，
  /// 所以每一處各用自己的。
  final _scope = Object();

  /// 縮圖的長寬比。還沒讀好或讀不到時是 null，那一張就不從縮圖放大。
  double? _ratio(String id) {
    double? ratio;
    final listener = ImageStreamListener((image, _) {
      ratio = image.image.width / image.image.height;
      image.dispose();
    }, onError: (_, _) {});
    _photo(
        widget.transactionId,
        id,
        thumb: true,
      ).resolve(createLocalImageConfiguration(context))
      ..addListener(listener)
      ..removeListener(listener);
    return ratio;
  }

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

  /// 照片從縮圖放大，深色的底同時淡入。關掉時縮回正在看的那一張。
  void _open(int index) {
    final time = apTime(context, ApTime.sheet);
    final ratios = {for (final id in widget.ids) id: ?_ratio(id)};
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        fullscreenDialog: true,
        transitionDuration: time,
        reverseTransitionDuration: time,
        pageBuilder: (_, _, _) => _PhotoViewer(
          transactionId: widget.transactionId,
          ids: widget.ids,
          initial: index,
          canWrite: widget.canWrite,
          onDeleted: widget.onChanged,
          scope: _scope,
          ratios: ratios,
        ),
        // 關掉時底色先淡，照片縮回去的路上就看得到後面的明細。
        transitionsBuilder: (_, shown, _, child) => FadeTransition(
          opacity: shown.drive(
            CurveTween(
              curve: shown.status == AnimationStatus.reverse
                  ? ApTime.ease.flipped
                  : ApTime.ease,
            ),
          ),
          child: child,
        ),
      ),
    );
  }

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
                  child: Hero(
                    tag: (_scope, id),
                    createRectTween: _straight,
                    child: _Photo(
                      transactionId: widget.transactionId,
                      id: id,
                      fit: BoxFit.cover,
                      thumb: true,
                    ),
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
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              children: [
                                Icon(
                                  ApIcons.imagePlus,
                                  size: 24,
                                  color: p.text2,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  trKey('uiAppTxAddPhoto'),
                                  style: ApType.sub.copyWith(color: p.text2),
                                ),
                              ],
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 走直線。預設走弧線，照片會往旁邊晃一下。
RectTween _straight(Rect? from, Rect? to) => RectTween(begin: from, end: to);

/// 一張照片。[thumb] 是縮圖，解開時就縮小，省記憶體。
ImageProvider _photo(String transactionId, String id, {required bool thumb}) {
  final api = ApiClient.instance;
  final full = NetworkImage(
    api.attachmentFileUrl(transactionId, id),
    headers: api.mediaHeaders(),
  );
  return thumb ? ResizeImage(full, width: 288) : full;
}

class _Photo extends StatelessWidget {
  const _Photo({
    required this.transactionId,
    required this.id,
    required this.fit,
    this.thumb = false,
    this.color,
  });

  final String transactionId;
  final String id;
  final BoxFit fit;
  final bool thumb;
  final Color? color;

  @override
  Widget build(BuildContext context) => Image(
    image: _photo(transactionId, id, thumb: thumb),
    fit: fit,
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

class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({
    required this.transactionId,
    required this.ids,
    required this.initial,
    required this.canWrite,
    required this.onDeleted,
    required this.scope,
    required this.ratios,
  });

  final String transactionId;
  final List<String> ids;
  final int initial;
  final bool canWrite;
  final Future<void> Function() onDeleted;

  /// 和縮圖成對的標籤，以及已經讀好的縮圖的長寬比。
  final Object scope;
  final Map<String, double> ratios;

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
      if (mounted) apClose(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      apToast(context, txErrorText(error), kind: ApToastKind.error);
    }
  }

  Widget _page(String id, Color color) {
    final transactionId = widget.transactionId;
    final full = _Photo(
      transactionId: transactionId,
      id: id,
      fit: BoxFit.contain,
      color: color,
    );
    final ratio = widget.ratios[id];
    if (ratio == null) return SizedBox.expand(child: full);
    Widget thumb(BoxFit fit) =>
        _Photo(transactionId: transactionId, id: id, fit: fit, thumb: true);
    // 外框和照片一樣長寬，縮圖被裁掉的部分才會在放大時慢慢露出來，最後剛好對上。
    return Center(
      child: AspectRatio(
        aspectRatio: ratio,
        child: Hero(
          tag: (widget.scope, id),
          createRectTween: _straight,
          flightShuttleBuilder: (_, shown, _, _, _) => AnimatedBuilder(
            animation: shown,
            builder: (_, child) => ClipRRect(
              borderRadius: BorderRadius.circular(
                ApCorner.control * (1 - shown.value),
              ),
              child: child,
            ),
            child: thumb(BoxFit.cover),
          ),
          // 大圖讀好以前先看縮圖，不會變成一片黑。
          child: Stack(
            fit: StackFit.expand,
            children: [thumb(BoxFit.contain), full],
          ),
        ),
      ),
    );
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
                child: _page(widget.ids[index], p.text2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
