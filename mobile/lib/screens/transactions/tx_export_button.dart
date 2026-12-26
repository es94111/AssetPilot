import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../platform/exchange_folder.dart';
import '../../platform/file_exchange.dart';
import '../../ui/ui.dart';
import 'tx_export.dart';
import 'tx_filter.dart';
import 'tx_store.dart';

/// 「匯出」：把目前條件的全部交易存成 CSV，不只畫面上已經讀到的。
class TxExportButton extends StatefulWidget {
  const TxExportButton({super.key, required this.store, this.enabled = true});

  final TxStore store;
  final bool enabled;

  @override
  State<TxExportButton> createState() => _TxExportButtonState();
}

class _TxExportButtonState extends State<TxExportButton>
    with AutomaticKeepAliveClientMixin {
  TxExport? _job;
  bool _busy = false;

  /// 捲到看不見時也要做完。
  @override
  bool get wantKeepAlive => _busy;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_follow);
  }

  @override
  void dispose() {
    widget.store.removeListener(_follow);
    _job?.stop(TxExportStop.moved);
    super.dispose();
  }

  /// 畫面換了條件，正在做的那一份就不要了。
  void _follow() {
    final job = _job;
    if (job != null &&
        !mapEquals(job.filter.query, widget.store.filter.query)) {
      job.stop(TxExportStop.moved);
    }
  }

  void _set(bool busy) {
    if (!mounted) return;
    setState(() => _busy = busy);
    updateKeepAlive();
  }

  Future<void> _export() async {
    final job = _job = TxExport(widget.store.filter);
    _set(true);
    final navigator = Navigator.of(context, rootNavigator: true);
    Route<void>? sheet;
    void progress() {
      if (!job.long || sheet != null || !mounted) return;
      final route = sheet = ModalBottomSheetRoute<void>(
        useSafeArea: true,
        isScrollControlled: true,
        // 不小心點到旁邊不能算取消。
        isDismissible: false,
        enableDrag: false,
        showDragHandle: false,
        builder: (_) => _Progress(job),
      );
      unawaited(navigator.push(route).then((_) => job.stop()));
    }

    job.addListener(progress);
    try {
      final File file;
      try {
        file = await job.run();
      } finally {
        job.removeListener(progress);
        // 可能才剛要打開，還沒有畫出來，也可能有別的頁面疊在上面。
        if (sheet case final open? when open.isActive) {
          open.isCurrent ? navigator.pop() : navigator.removeRoute(open);
        }
      }
      if (!mounted) return await ExchangeFolder.remove(file);
      _job = null; // 檔案已經做好，之後換條件也還是這一份
      final saved = await FileExchange.instance.save(
        file,
        name: 'transactions-${txYmd(txToday())}.csv',
        mime: 'text/csv',
      );
      if (saved && mounted) apToast(context, trKey('uiInvestListExported'));
    } catch (error) {
      if (error != TxExportStop.cancelled && mounted) {
        apToast(
          context,
          txExportError(error),
          kind: error is TxExportStop ? ApToastKind.plain : ApToastKind.error,
        );
      }
    } finally {
      _job = null;
      _set(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final any = store.loaded && store.error == null && store.shownTotal > 0;
        return Tooltip(
          message: trKey('uiTxExportHint'),
          child: ApButton.text(
            label: trKey('uiTxExport'),
            icon: ApIcons.download, // 轉圈時換成一樣寬的，旁邊不會移動
            busy: _busy,
            onPressed: any && widget.enabled ? _export : null,
          ),
        );
      },
    );
  }
}

/// 一次讀不完時蓋住畫面，寫出讀到哪裡，可以取消。
class _Progress extends StatelessWidget {
  const _Progress(this.job);

  final TxExport job;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        24,
        20,
        MediaQuery.viewPaddingOf(context).bottom.clamp(16.0, 48.0),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            namesRoute: true,
            child: Text(trKey('uiAppTxExporting'), style: ApType.section),
          ),
          const SizedBox(height: 16),
          ListenableBuilder(
            listenable: job,
            builder: (_, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                ExcludeSemantics(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: job.total == 0 ? 0 : job.read / job.total,
                      minHeight: 8,
                      color: p.text,
                      backgroundColor: p.line,
                    ),
                  ),
                ),
                Text(
                  trKey('uiAppTxExportRead', {
                    'done': formatMoney(job.read),
                    'total': formatMoney(job.total),
                  }),
                  style: ApType.body.copyWith(color: p.text2),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          ApButton.outline(
            label: trKey('commonCancel'),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}
