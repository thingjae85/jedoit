import 'package:flutter/material.dart';

import '../models/mission.dart';
import '../services/space_store.dart';
import '../theme.dart';
import '../widgets/mission_parts.dart';
import '../widgets/pixel_ui.dart';

/// 오늘의 미션에 더할 미션을 고르는 시트. 갈래별 목록, 특별 미션, 내가 만든 미션.
/// 고른 미션을 돌려준다. 내 미션을 만들면 저장한 뒤 그 미션을 돌려준다.
Future<Mission?> showMissionPicker(
  BuildContext context, {
  required Set<String> inPlan,
  required List<Mission> custom,
  required Future<void> Function(List<Mission>) saveCustom,
  int initialTab = 0,
}) {
  return showModalBottomSheet<Mission>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _PickerSheet(inPlan: inPlan, custom: custom, saveCustom: saveCustom, initialTab: initialTab),
  );
}

class _PickerSheet extends StatefulWidget {
  const _PickerSheet({required this.inPlan, required this.custom, required this.saveCustom, required this.initialTab});

  final Set<String> inPlan;
  final List<Mission> custom;
  final Future<void> Function(List<Mission>) saveCustom;
  final int initialTab;

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  static const _tabs = ['일상', '성장', '발견', '기록', '특별', '내 미션'];
  late int _tab = widget.initialTab;
  late List<Mission> _custom = [...widget.custom];

  List<Mission> get _list {
    if (_tab < 4) {
      final c = MissionCategory.values[_tab];
      return [for (final m in kMissionCatalog) if (m.category == c && m.recommend) m];
    }
    if (_tab == 4) return [for (final m in kMissionCatalog) if (m.special) m];
    return _custom;
  }

  Future<void> _create() async {
    final made = await Navigator.of(context).push<Mission>(
      MaterialPageRoute(builder: (_) => const CustomMissionScreen()),
    );
    if (made == null || !mounted) return;
    final next = [..._custom, made];
    await widget.saveCustom(next);
    if (!mounted) return;
    Navigator.of(context).pop(made);
  }

  Future<void> _edit(Mission m) async {
    final edited = await Navigator.of(context).push<Mission>(
      MaterialPageRoute(builder: (_) => CustomMissionScreen(initial: m)),
    );
    if (edited == null || !mounted) return;
    final next = [for (final c in _custom) c.id == m.id ? edited : c];
    await widget.saveCustom(next);
    if (mounted) setState(() => _custom = next);
  }

  Future<void> _delete(Mission m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('이 미션을 지울까요?'),
        content: const Text('지금까지 남긴 기록은 그대로 있어요.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('지우기')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final next = [for (final c in _custom) if (c.id != m.id) c];
    await widget.saveCustom(next);
    if (mounted) setState(() => _custom = next);
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Row(
              children: [
                Text('미션 고르기', style: gameText(size: 18)),
                const Spacer(),
                Text('하루 $kMaxActiveMissions개까지', style: TextStyle(fontSize: 12, color: JdColors.subtle)),
              ],
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (var i = 0; i < _tabs.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: ValueKey('pickerTab-${_tabs[i]}'),
                      label: Text(_tabs[i]),
                      selected: _tab == i,
                      onSelected: (_) => setState(() => _tab = i),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                if (_tab == 4)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('특별 미션은 매일 나오지 않아요. 하고 싶은 날 직접 골라도 돼요.',
                        style: TextStyle(fontSize: 12, color: JdColors.subtle)),
                  ),
                if (_tab == 5) ...[
                  OutlinedButton.icon(
                    key: const Key('createCustom'),
                    onPressed: _custom.length >= maxCustomMissions ? null : _create,
                    icon: const Icon(Icons.add),
                    label: Text(_custom.length >= maxCustomMissions ? '내 미션은 $maxCustomMissions개까지예요' : '새 미션 만들기'),
                  ),
                  const SizedBox(height: 4),
                  Text('매일, 요일마다, 한 번만 중에서 정할 수 있어요. 정한 날엔 오늘의 미션에 저절로 들어와요.',
                      style: TextStyle(fontSize: 12, color: JdColors.subtle)),
                  const SizedBox(height: 8),
                  if (_custom.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text('아직 만든 미션이 없어요.',
                          textAlign: TextAlign.center, style: TextStyle(color: JdColors.faint)),
                    ),
                ],
                for (final m in list)
                  _PickRow(
                    mission: m,
                    inPlan: widget.inPlan.contains(m.id),
                    onTap: () => Navigator.of(context).pop(m),
                    onEdit: m.isCustom ? () => _edit(m) : null,
                    onDelete: m.isCustom ? () => _delete(m) : null,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PickRow extends StatelessWidget {
  const _PickRow({required this.mission, required this.inPlan, required this.onTap, this.onEdit, this.onDelete});

  final Mission mission;
  final bool inPlan;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final m = mission;
    return InkWell(
      onTap: inPlan ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Opacity(opacity: inPlan ? 0.5 : 1, child: MissionIcon(mission: m)),
            const SizedBox(width: 12),
            Expanded(
              child: Opacity(
                opacity: inPlan ? 0.5 : 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    Text(
                      inPlan
                          ? '오늘 목록에 있어요'
                          : m.isCustom
                              ? '${m.repeat?.label ?? '매일'} · ${m.proof.label} · 약 ${m.minutes}분'
                              : m.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: JdColors.subtle),
                    ),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        CategoryBadge(category: m.category, special: m.special, small: true),
                        if (!m.isCustom)
                          Text(missionMetaLine(m, 1), style: TextStyle(fontSize: 11, color: JdColors.faint)),
                        RewardTag(coins: m.rewardAt(1)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (onEdit != null)
              IconButton(tooltip: '고치기', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: onEdit),
            if (onDelete != null)
              IconButton(tooltip: '지우기', icon: const Icon(Icons.delete_outline, size: 20), onPressed: onDelete),
          ],
        ),
      ),
    );
  }
}

/// 내 미션 만들기·고치기.
class CustomMissionScreen extends StatefulWidget {
  const CustomMissionScreen({super.key, this.initial, this.clock = DateTime.now});

  final Mission? initial;
  final DateTime Function() clock;

  @override
  State<CustomMissionScreen> createState() => _CustomMissionScreenState();
}

class _CustomMissionScreenState extends State<CustomMissionScreen> {
  static const _minuteChoices = [1, 3, 5, 10, 20, 30, 60];

  late final _title = TextEditingController(text: widget.initial?.title ?? '');
  late MissionCategory _category = widget.initial?.category ?? MissionCategory.daily;
  late ProofType _proof = widget.initial?.proof ?? ProofType.quick;
  late int _minutes = widget.initial?.minutes ?? 5;
  late String _repeat = widget.initial?.repeat?.kind ?? 'daily';
  late final Set<int> _weekdays = {...?widget.initial?.repeat?.weekdays};

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  bool get _valid => _title.text.trim().isNotEmpty && (_repeat != 'weekdays' || _weekdays.isNotEmpty);

  void _save() {
    if (!_valid) return;
    final now = widget.clock();
    final repeat = switch (_repeat) {
      'weekdays' => MissionRepeat.weekdays(_weekdays),
      'once' => MissionRepeat.once(widget.initial?.repeat?.kind == 'once'
          ? widget.initial!.repeat!.onDay
          : missionDayKey(now)),
      _ => const MissionRepeat.daily(),
    };
    final mission = Mission.custom(
      id: widget.initial?.id ?? '$customMissionPrefix${now.microsecondsSinceEpoch}',
      title: _title.text.trim(),
      category: _category,
      proof: _proof,
      minutes: _minutes,
      repeat: repeat,
    );
    Navigator.of(context).pop(mission);
  }

  @override
  Widget build(BuildContext context) {
    const dayNames = ['월', '화', '수', '목', '금', '토', '일'];
    Widget label(String t) => Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 8),
          child: Text(t, style: gameText(size: 14)),
        );
    return Scaffold(
      appBar: AppBar(title: Text(widget.initial == null ? '내 미션 만들기' : '내 미션 고치기')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          TextField(
            key: const Key('customTitle'),
            controller: _title,
            autofocus: widget.initial == null,
            maxLength: customMissionTitleMax,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: '미션 이름', hintText: '예) 영양제 먹기'),
          ),
          label('갈래'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in MissionCategory.values)
                ChoiceChip(
                  label: Text(c.label),
                  avatar: Icon(c.icon, size: 16, color: c.color),
                  selected: _category == c,
                  onSelected: (_) => setState(() => _category = c),
                ),
            ],
          ),
          label('어떻게 할까요'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in kCustomProofs)
                ChoiceChip(
                  key: ValueKey('customProof-${p.name}'),
                  label: Text(p.label),
                  avatar: Icon(p.icon, size: 16),
                  selected: _proof == p,
                  onSelected: (_) => setState(() => _proof = p),
                ),
            ],
          ),
          label(_proof == ProofType.timer ? '목표 시간' : '예상 시간'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in _minuteChoices)
                ChoiceChip(label: Text('$m분'), selected: _minutes == m, onSelected: (_) => setState(() => _minutes = m)),
            ],
          ),
          label('언제 할까요'),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'daily', label: Text('매일')),
              ButtonSegment(value: 'weekdays', label: Text('요일마다')),
              ButtonSegment(value: 'once', label: Text('오늘 한 번')),
            ],
            selected: {_repeat},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _repeat = v.first),
          ),
          if (_repeat == 'weekdays') ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var d = 1; d <= 7; d++)
                  FilterChip(
                    label: Text(dayNames[d - 1]),
                    selected: _weekdays.contains(d),
                    onSelected: (on) => setState(() => on ? _weekdays.add(d) : _weekdays.remove(d)),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 28),
          FilledButton(key: const Key('customSave'), onPressed: _valid ? _save : null, child: const Text('저장')),
        ],
      ),
    );
  }
}
