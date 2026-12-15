import 'package:flutter/material.dart';

import '../theme.dart';

/// 앱의 모든 팝업이 쓰는 한 가지 모양.
/// 크림색 둥근 창에 (그림) · 제목 · 설명 · 내용 · 맨 아래 버튼 줄 순서로 놓는다.
/// 버튼 줄은 [JdDialogButtons]로, 취소는 항상 왼쪽 아래에 온다.
class JdDialog extends StatelessWidget {
  const JdDialog({
    super.key,
    required this.title,
    this.message,
    this.icon,
    this.child,
    required this.actions,
  });

  final String title;
  final String? message;

  /// 제목 위 가운데에 놓는 그림(아이콘·도트 그림).
  final Widget? icon;
  final Widget? child;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (icon != null) ...[Center(child: icon), const SizedBox(height: 14)],
              JdSheetTitle(title, centered: icon != null),
              if (message != null) ...[
                const SizedBox(height: 8),
                Text(message!,
                    textAlign: icon != null ? TextAlign.center : TextAlign.start,
                    style: TextStyle(fontSize: 14, height: 1.5, color: JdColors.subtle)),
              ],
              if (child != null) ...[const SizedBox(height: 16), child!],
              const SizedBox(height: 22),
              actions,
            ],
          ),
        ),
      ),
    );
  }
}

/// 팝업·아래 판의 제목.
class JdSheetTitle extends StatelessWidget {
  const JdSheetTitle(this.text, {super.key, this.centered = false});
  final String text;
  final bool centered;

  @override
  Widget build(BuildContext context) => Text(text,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: JdColors.ink));
}

/// 팝업 맨 아래 버튼 줄: 왼쪽 취소(테두리 버튼), 오른쪽 확인(채운 버튼). 두 버튼은 같은 폭·같은 높이.
/// [cancelLabel]이 null이면 확인 버튼 하나만 꽉 채운다.
/// [cancelResult]·[confirmResult]는 버튼을 누르면 팝업을 닫으며 돌려줄 값이다 (onCancel·onConfirm이 없을 때).
class JdDialogButtons extends StatelessWidget {
  const JdDialogButtons({
    super.key,
    this.cancelLabel = '취소',
    required this.confirmLabel,
    this.onCancel,
    this.onConfirm,
    this.cancelResult = false,
    this.confirmResult = true,
    this.destructive = false,
    this.cancelKey,
    this.confirmKey,
  });

  final String? cancelLabel;
  final String confirmLabel;
  final VoidCallback? onCancel;
  final VoidCallback? onConfirm;
  final Object? cancelResult;
  final Object? confirmResult;

  /// 지우기·나가기처럼 되돌리기 어려운 동작이면 빨간 버튼.
  final bool destructive;
  final Key? cancelKey;
  final Key? confirmKey;

  @override
  Widget build(BuildContext context) {
    final confirm = FilledButton(
      key: confirmKey,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        backgroundColor: destructive ? Colors.red.shade700 : null,
      ),
      onPressed: onConfirm ?? () => Navigator.of(context).pop(confirmResult),
      child: Text(confirmLabel),
    );
    if (cancelLabel == null) return confirm;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            key: cancelKey,
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: onCancel ?? () => Navigator.of(context).pop(cancelResult),
            child: Text(cancelLabel!),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: confirm),
      ],
    );
  }
}

/// 묻고 답을 받는 기본 팝업. 확인을 누르면 true.
Future<bool> showJdConfirm(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = '확인',
  String cancelLabel = '취소',
  bool destructive = false,
  Widget? icon,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => JdDialog(
      title: title,
      message: message,
      icon: icon,
      actions: JdDialogButtons(cancelLabel: cancelLabel, confirmLabel: confirmLabel, destructive: destructive),
    ),
  );
  return ok ?? false;
}

/// 알리기만 하는 팝업 (확인 버튼 하나).
Future<void> showJdNotice(BuildContext context, {required String title, String? message, Widget? icon}) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => JdDialog(
        title: title,
        message: message,
        icon: icon,
        actions: const JdDialogButtons(cancelLabel: null, confirmLabel: '확인'),
      ),
    );
