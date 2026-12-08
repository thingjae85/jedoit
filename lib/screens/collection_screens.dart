import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/mission.dart';
import '../models/mission_record.dart';
import '../theme.dart';
import '../widgets/mission_parts.dart';
import '../widgets/pixel_ui.dart';
import 'records_screen.dart' show showRecordDetail;

/// 사진을 남긴 기록만 모은 앨범.
class PhotoAlbumScreen extends StatelessWidget {
  const PhotoAlbumScreen({super.key, required this.records});
  final List<MissionRecord> records;

  @override
  Widget build(BuildContext context) {
    final photos = [for (final r in records) if (r.hasPhoto) r];
    return Scaffold(
      appBar: AppBar(title: Text('사진 앨범 · ${photos.length}장')),
      body: photos.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('사진을 남긴 미션이 아직 없어요.\n발견 미션에서 오늘의 한 장을 남겨 보세요.',
                    textAlign: TextAlign.center, style: TextStyle(color: JdColors.subtle)),
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 140, mainAxisSpacing: 8, crossAxisSpacing: 8),
              itemCount: photos.length,
              itemBuilder: (ctx, i) {
                final r = photos[i];
                final t = r.completedAt.toLocal();
                return InkWell(
                  onTap: () => showRecordDetail(ctx, r),
                  child: ClipPath(
                    clipper: const ShapeBorderClipper(shape: PixelBorder(step: 2, steps: 1)),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.memory(base64Decode(r.photo!), fit: BoxFit.cover, gaplessPlayback: true),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            color: Colors.black45,
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            child: Text('${t.month}/${t.day} ${recordTitle(r)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 10, color: Colors.white)),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// 특별 미션 도감과 오늘의 색깔 도감. 한 번이라도 한 칸은 채워지고, 몇 번 했는지 보여 준다.
class MissionDexScreen extends StatelessWidget {
  const MissionDexScreen({super.key, required this.records});
  final List<MissionRecord> records;

  @override
  Widget build(BuildContext context) {
    final specials = [for (final m in kMissionCatalog) if (m.special) m];
    final byMission = <String, List<MissionRecord>>{};
    for (final r in records) {
      byMission.putIfAbsent(r.missionId, () => []).add(r);
    }
    final colorRecords = <String, MissionRecord>{};
    for (final r in byMission['today_color'] ?? const <MissionRecord>[]) {
      if (r.theme != null) colorRecords.putIfAbsent(r.theme!, () => r);
    }
    final found = specials.where((m) => byMission.containsKey(m.id)).length;
    return Scaffold(
      appBar: AppBar(title: const Text('미션 도감')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SectionTitle(title: '특별 미션', note: '$found/${specials.length} 해 봤어요'),
          for (final m in specials) _DexRow(mission: m, records: byMission[m.id] ?? const []),
          const SizedBox(height: 18),
          SectionTitle(title: '색깔 도감', note: '${colorRecords.length}/${kDayColors.length}색 모았어요'),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 0.85,
            children: [
              for (final c in kDayColors) _ColorCell(color: c, record: colorRecords[c.id]),
            ],
          ),
          const SizedBox(height: 8),
          Text('오늘의 색깔 미션을 하면 그날의 색이 채워져요.', style: TextStyle(fontSize: 12, color: JdColors.faint)),
        ],
      ),
    );
  }
}

class _DexRow extends StatelessWidget {
  const _DexRow({required this.mission, required this.records});
  final Mission mission;
  final List<MissionRecord> records;

  @override
  Widget build(BuildContext context) {
    final has = records.isNotEmpty;
    final last = has ? records.first.completedAt.toLocal() : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Opacity(opacity: has ? 1 : 0.35, child: MissionIcon(mission: mission)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(mission.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: has ? JdColors.ink : JdColors.faint)),
                Text(
                  has ? '${records.length}번 · 마지막 ${last!.month}/${last.day}' : mission.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: JdColors.subtle),
                ),
              ],
            ),
          ),
          if (has)
            TextButton(onPressed: () => showRecordDetail(context, records.first), child: const Text('보기')),
        ],
      ),
    );
  }
}

class _ColorCell extends StatelessWidget {
  const _ColorCell({required this.color, required this.record});
  final DayColor color;
  final MissionRecord? record;

  @override
  Widget build(BuildContext context) {
    final r = record;
    return InkWell(
      onTap: r == null ? null : () => showRecordDetail(context, r),
      child: Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              clipBehavior: Clip.antiAlias,
              decoration: ShapeDecoration(
                color: r == null ? JdColors.paperDeep : color.color,
                shape: PixelBorder(step: 2, steps: 1, side: BorderSide(color: color.color.computeLuminance() > 0.8 ? JdColors.seamDark : color.color, width: 2)),
              ),
              child: r != null && r.hasPhoto
                  ? Image.memory(base64Decode(r.photo!), fit: BoxFit.cover, width: double.infinity)
                  : r == null
                      ? Icon(Icons.help_outline_rounded, color: JdColors.faint)
                      : null,
            ),
          ),
          const SizedBox(height: 3),
          Text(color.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: r == null ? JdColors.faint : JdColors.ink)),
        ],
      ),
    );
  }
}
