import 'package:material_ui/material_ui.dart';

/// 做危險的事之前先確認是本人：五分鐘內登入過就直接通過，否則請他用 Passkey 或 Google 再確認一次。
///
/// 通過才回傳 true。取消、失敗或登入成別人都是 false，原因由這裡自己說明。
/// 要在送出以前呼叫，填好的內容留在原本的頁面上。測試時換掉 [confirmIdentity]。
Future<bool> Function(BuildContext context) confirmIdentity = askIdentity;

Future<bool> askIdentity(BuildContext context) => throw UnimplementedError();
