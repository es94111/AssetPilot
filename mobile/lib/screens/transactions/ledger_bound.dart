import 'package:flutter/widgets.dart';

import '../../api_client.dart';

/// 從別頁帶著帳戶、日期或分類打開的清單。
///
/// 那些條件是另一本帳的，所以不管在哪裡換了帳本，都用 [builder] 整頁重建；
/// `switched` 是 true 時不能再用原本的條件。
class LedgerBound extends StatefulWidget {
  const LedgerBound({super.key, required this.builder});

  final Widget Function(BuildContext context, bool switched) builder;

  @override
  State<LedgerBound> createState() => _LedgerBoundState();
}

class _LedgerBoundState extends State<LedgerBound> {
  final _ledger = ApiClient.instance.activeLedgerChanges;
  int _switches = 0;

  @override
  void initState() {
    super.initState();
    _ledger.addListener(_onSwitch);
  }

  @override
  void dispose() {
    _ledger.removeListener(_onSwitch);
    super.dispose();
  }

  void _onSwitch() => setState(() => _switches++);

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: ValueKey(_switches),
    child: widget.builder(context, _switches > 0),
  );
}
