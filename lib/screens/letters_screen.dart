import 'package:flutter/material.dart';

import '../services/space_store.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/pixel_ui.dart';

/// 편지함: 도착한 편지와 아직 봉인된 편지.
class LettersScreen extends StatefulWidget {
  const LettersScreen({super.key, required this.store, required this.onWrite, this.clock = DateTime.now});

  final SpaceStore store;

  /// 새 편지 쓰기 (미래의 나에게 미션). 다 쓰고 돌아오면 목록을 다시 읽는다.
  final Future<void> Function() onWrite;
  final DateTime Function() clock;

  @override
  State<LettersScreen> createState() => _LettersScreenState();
}

class _LettersScreenState extends State<LettersScreen> {
  List<FutureLetter>? _letters;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await widget.store.load();
    if (mounted) setState(() => _letters = prefs.letters);
  }

  Future<void> _write() async {
    await widget.onWrite();
    await _load();
  }

  Future<void> _read(FutureLetter letter) async {
    await showLetter(context, letter);
    final all = _letters ?? const [];
    if (!letter.opened) {
      await widget.store.saveLetters([for (final l in all) l.id == letter.id ? l.open() : l]);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.clock();
    final letters = _letters;
    final arrived = [for (final l in letters ?? const <FutureLetter>[]) if (l.arrived(now)) l]
      ..sort((a, b) => b.arrivesAt.compareTo(a.arrivesAt));
    final waiting = [for (final l in letters ?? const <FutureLetter>[]) if (!l.arrived(now)) l]
      ..sort((a, b) => a.arrivesAt.compareTo(b.arrivesAt));
    return Scaffold(
      appBar: AppBar(title: const Text('편지함')),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('writeLetter'),
        onPressed: _write,
        icon: const Icon(Icons.edit_outlined),
        label: const Text('새 편지 쓰기'),
      ),
      body: letters == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                SectionTitle(title: '도착한 편지', note: '${arrived.length}통'),
                if (arrived.isEmpty)
                  _empty('아직 도착한 편지가 없어요.')
                else
                  for (final l in arrived)
                    _LetterTile(
                      letter: l,
                      sealed: false,
                      subtitle: '${formatDateTime(l.writtenAt).substring(0, 10)}에 쓴 편지 · ${l.opened ? '읽음' : '새 편지'}',
                      onTap: () => _read(l),
                    ),
                const SizedBox(height: 18),
                SectionTitle(title: '기다리는 편지', note: '${waiting.length}통 · 도착할 때까지 봉인'),
                if (waiting.isEmpty)
                  _empty('미래의 나에게 편지를 써 보세요. 7일, 30일, 100일 뒤에 도착해요.')
                else
                  for (final l in waiting)
                    _LetterTile(
                      letter: l,
                      sealed: true,
                      subtitle:
                          '${l.arrivesAt.year}.${l.arrivesAt.month}.${l.arrivesAt.day} 도착 · D-${l.daysLeft(now)}',
                      onTap: () => ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(SnackBar(content: Text('아직 봉인돼 있어요. ${l.daysLeft(now)}일 뒤에 열 수 있어요'))),
                    ),
              ],
            ),
    );
  }

  Widget _empty(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(text, style: TextStyle(color: JdColors.faint, fontSize: 13)),
      );
}

class _LetterTile extends StatelessWidget {
  const _LetterTile({required this.letter, required this.sealed, required this.subtitle, required this.onTap});

  final FutureLetter letter;
  final bool sealed;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GamePanel(
        depth: 3,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: [
                Icon(
                  sealed ? Icons.lock_outline_rounded : (letter.opened ? Icons.drafts_outlined : Icons.mark_email_unread_outlined),
                  color: sealed ? JdColors.faint : JdColors.woodText,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        letter.title.isEmpty ? '${letter.days}일 전의 나에게서' : letter.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: !sealed && !letter.opened ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                      Text(subtitle, style: TextStyle(fontSize: 12, color: JdColors.subtle)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 도착한 편지를 펼쳐 본다.
Future<void> showLetter(BuildContext context, FutureLetter letter) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(letter.title.isEmpty ? '${letter.days}일 전의 내가 보낸 편지' : letter.title),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${formatDateTime(letter.writtenAt)}에 썼어요 · ${letter.days}일 만에 도착',
                style: TextStyle(fontSize: 12, color: JdColors.subtle)),
            const SizedBox(height: 12),
            Text(letter.text, style: const TextStyle(fontSize: 15, height: 1.5)),
          ],
        ),
      ),
      actions: [
        FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('간직하기')),
      ],
    ),
  );
}
