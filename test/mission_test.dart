import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jeoduit/app.dart';
import 'package:jeoduit/models/mission.dart';
import 'package:jeoduit/models/mission_plan.dart';
import 'package:jeoduit/models/mission_record.dart';
import 'package:jeoduit/models/space.dart';
import 'package:jeoduit/screens/mission_screen.dart';
import 'package:jeoduit/services/location.dart';
import 'package:jeoduit/services/mission_store.dart';
import 'package:jeoduit/services/record_repository.dart';
import 'package:jeoduit/services/space_store.dart';
import 'package:jeoduit/utils/walk_meter.dart';
import 'package:shared_preferences/shared_preferences.dart';

MissionRecord _rec(String missionId, DateTime at, {int? reward, String? category}) => MissionRecord(
      id: '$missionId-${at.microsecondsSinceEpoch}-$reward',
      missionId: missionId,
      startedAt: at,
      completedAt: at,
      reward: reward,
      category: category,
    );

void _tall(WidgetTester tester, {Size size = const Size(800, 1600)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// 시계를 마음대로 돌리는 미션 화면.
class _Clock {
  _Clock(this.now);
  DateTime now;
  DateTime call() => now;
}

Widget _screen(Mission m, RecordRepository repo,
    {_Clock? clock, List<MissionRecord> records = const [], int? level, PositionWatcher? watch}) {
  return MaterialApp(
    home: MissionScreen(
      mission: m,
      repository: repo,
      records: records,
      level: level,
      clock: clock == null ? DateTime.now : clock.call,
      dayColor: dayColorFor(DateTime.now()),
      theme: discoveryThemeFor(DateTime.now()),
      watchPosition: watch ?? () => const Stream<GeoFix>.empty(),
      pickPhoto: () async => null,
      takePhoto: () async => null,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('미션 데이터', () {
    test('id가 겹치지 않고, 네 갈래마다 고를 미션이 충분하다', () {
      expect(kMissionCatalog.map((m) => m.id).toSet().length, kMissionCatalog.length);
      for (final c in MissionCategory.values) {
        expect(kMissionCatalog.where((m) => m.category == c && m.recommend).length, greaterThanOrEqualTo(7),
            reason: c.label);
      }
      // 난이도는 0개(단일 목표)거나 정확히 3개.
      for (final m in kMissionCatalog) {
        expect(m.goals.isEmpty || m.goals.length == 3, isTrue, reason: m.id);
      }
      expect(kMissionCatalog.where((m) => m.special).map((m) => m.id),
          containsAll(['letter', 'today_color', 'small_happiness', 'new_route', 'do_nothing']));
    });

    test('보상은 기본 + 작은 난이도 차이 + 특별 기록 보상', () {
      final reading = missionById('reading')!;
      expect([for (var l = 0; l < 3; l++) reading.rewardAt(l)], [10, 12, 14]);
      expect(missionById('water')!.rewardAt(2), 10, reason: '단일 목표 미션은 난이도 보너스가 없다');
      expect(missionById('letter')!.rewardAt(1), 10 + kSpecialBonus);
      expect(reading.goalAt(0)!.label, '1페이지 읽기');
      expect(missionById('walking')!.goalAt(2)!.minutes, 10);
    });

    test('예전 기록(보상 칸 없음)은 10코인, 같은 날 같은 미션은 한 번만 센다', () {
      final now = DateTime(2026, 12, 7, 10);
      final records = [
        _rec('water', now.subtract(const Duration(days: 2))), // 예전 기록
        _rec('reading', now, reward: 12),
        _rec('reading', now.add(const Duration(minutes: 5)), reward: 0), // 같은 날 다시 한 기록
      ];
      expect(totalCoins(records), 22);
      expect(countedRecords(records), 2);
      expect(rewardedOn(records, 'reading', now), isTrue);
      expect(rewardedOn(records, 'water', now), isFalse);
      final state = SpaceState.of(countedRecords(records), coins: totalCoins(records));
      expect(state.coins, 22);
      expect(state.missionCount, 2);
    });

    test('기록은 새 칸(갈래·난이도·보상·결과)까지 JSON으로 저장·복원되고, 사진은 서버로 안 보낸다', () {
      final r = MissionRecord(
        id: 'r',
        missionId: 'cleanup',
        startedAt: DateTime(2026, 12, 7, 9),
        completedAt: DateTime(2026, 12, 7, 9, 5),
        photo: 'AFTER',
        beforePhoto: 'BEFORE',
        category: 'daily',
        proof: 'beforeAfter',
        level: 2,
        reward: 14,
        data: const {'seconds': 300, 'change': 42},
      );
      final back = MissionRecord.fromJson(r.toJson());
      expect(back.beforePhoto, 'BEFORE');
      expect(back.level, 2);
      expect(back.reward, 14);
      expect(back.seconds, 300);
      expect(back.data['change'], 42);
      final light = r.withoutPhoto();
      expect(light.photo, isNull);
      expect(light.beforePhoto, isNull);
      expect(light.reward, 14);
    });
  });

  group('추천', () {
    const rec = MissionRecommender();

    test('일상 1, 성장 1, 발견·기록 1을 고르고 같은 날은 같은 결과', () {
      for (var d = 0; d < 20; d++) {
        final day = DateTime(2026, 12, 1 + d);
        final plan = rec.build(day: day, records: const []);
        final cats = [for (final s in plan.slots) missionById(s.missionId)!.category];
        expect(plan.slots.length, 3);
        expect(cats[0], MissionCategory.daily);
        expect(cats[1], MissionCategory.growth);
        expect([MissionCategory.discovery, MissionCategory.journal], contains(cats[2]));
        expect(rec.build(day: day, records: const []).slots.map((s) => s.missionId),
            plan.slots.map((s) => s.missionId));
      }
    });

    test('지친 날엔 가벼운 미션, 기본 난이도는 컨디션을 따른다', () {
      for (var d = 0; d < 20; d++) {
        final plan = rec.build(day: DateTime(2026, 12, 1 + d), records: const [], condition: Condition.tired);
        for (final s in plan.slots) {
          expect(missionById(s.missionId)!.effort, 1, reason: s.missionId);
          expect(plan.levelOf(s), 0);
        }
      }
      expect(Condition.lively.defaultLevel, 2);
    });

    test('최근 사흘 안에 한 미션과 어제 추천된 미션은 피한다', () {
      final day = DateTime(2026, 12, 10);
      var stats = const MissionStats();
      final first = rec.build(day: day.subtract(const Duration(days: 1)), records: const []);
      stats = stats.shown(missionDayKey(day.subtract(const Duration(days: 1))), first.slots.map((s) => s.missionId));
      final done = [for (final s in first.slots) _rec(s.missionId, day.subtract(const Duration(days: 1)))];
      final next = rec.build(day: day, records: done, stats: stats);
      for (final s in next.slots) {
        expect(first.slots.map((f) => f.missionId), isNot(contains(s.missionId)));
      }
    });

    test('특별 미션은 이틀 연속으로 추천되지 않는다', () {
      var stats = const MissionStats();
      String? lastSpecialDay;
      for (var d = 0; d < 60; d++) {
        final day = DateTime(2026, 12, 1).add(Duration(days: d));
        final plan = rec.build(day: day, records: const [], stats: stats);
        final ids = plan.slots.map((s) => s.missionId).toList();
        final special = ids.any((id) => missionById(id)!.special);
        if (special) {
          final key = missionDayKey(day);
          if (lastSpecialDay != null) {
            expect(key, isNot(missionDayKey(DateTime.parse(lastSpecialDay).add(const Duration(days: 1)))));
          }
          lastSpecialDay = key;
        }
        stats = stats.shown(missionDayKey(day), ids);
      }
    });

    test('반복 설정한 내 미션은 그날만 자동으로 들어오고 5개를 넘지 않는다', () {
      final monday = DateTime(2026, 12, 7);
      final mine = [
        Mission.custom(id: 'custom:a', title: '월수 운동', repeat: const MissionRepeat.weekdays({1, 3})),
        Mission.custom(id: 'custom:b', title: '매일 영양제'),
        Mission.custom(id: 'custom:c', title: '오늘만', repeat: MissionRepeat.once(missionDayKey(monday))),
      ];
      final mon = rec.build(day: monday, records: const [], mine: mine);
      expect(mon.slots.length, kMaxActiveMissions);
      expect(mon.slots.where((s) => s.source == SlotSource.mine).map((s) => s.missionId), ['custom:a', 'custom:b']);
      final tue = rec.build(day: monday.add(const Duration(days: 1)), records: const [], mine: mine);
      expect(tue.slots.where((s) => s.source == SlotSource.mine).map((s) => s.missionId), ['custom:b']);
      expect(mine[2].repeat!.expiredOn(monday.add(const Duration(days: 1))), isTrue);
    });
  });

  group('오늘의 미션 화면', () {
    testWidgets('앱을 다시 열어도 오늘의 미션이 그대로고, 날짜가 바뀌면 새로 만든다', (tester) async {
      _tall(tester);
      final repo = LocalRecordRepository();
      await tester.pumpWidget(JeoduitApp(repository: repo));
      await tester.pumpAndSettle();
      final first = (await MissionStore().loadPlan())!;
      expect(first.isFor(DateTime.now()), isTrue);
      expect(first.slots.length, 3);
      final title = missionById(first.slots.first.missionId)!.title;
      expect(find.text(title), findsWidgets);

      // 다시 열기
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(JeoduitApp(repository: repo));
      await tester.pumpAndSettle();
      expect((await MissionStore().loadPlan())!.slots.map((s) => s.missionId), first.slots.map((s) => s.missionId));

      // 어제 만든 계획이 남아 있으면 오늘 것으로 바꾼다.
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      await MissionStore().savePlan(DailyPlan(
          day: missionDayKey(yesterday), slots: const [PlanSlot(missionId: 'letter', group: SlotGroup.discoveryOrJournal)]));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(JeoduitApp(repository: repo));
      await tester.pumpAndSettle();
      final today = (await MissionStore().loadPlan())!;
      expect(today.isFor(DateTime.now()), isTrue);
      expect(today.slots.length, 3);
    });

    testWidgets('추천 미션 교체·컨디션 선택·목록에서 더하기(5개까지)·빼기', (tester) async {
      _tall(tester);
      await tester.pumpWidget(JeoduitApp(repository: LocalRecordRepository()));
      await tester.pumpAndSettle();
      final plan = (await MissionStore().loadPlan())!;
      final firstId = plan.slots.first.missionId;

      // 바꾸기·빼기는 미션 편집 중에만 보인다.
      expect(find.byKey(ValueKey('swap-$firstId')), findsNothing);
      await tester.tap(find.byKey(const Key('editMissions')));
      await tester.pumpAndSettle();
      expect(find.text('편집 완료'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('swap-$firstId')));
      await tester.pumpAndSettle();
      final swapped = (await MissionStore().loadPlan())!;
      expect(swapped.slots.first.missionId, isNot(firstId));
      expect(missionById(swapped.slots.first.missionId)!.category, MissionCategory.daily);
      expect(swapped.swapped, [firstId]);
      expect((await MissionStore().loadStats()).swappedOut[firstId], 1);

      await tester.tap(find.byKey(const Key('conditionButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('condition-tired')));
      await tester.pumpAndSettle();
      final tired = (await MissionStore().loadPlan())!;
      expect(tired.condition, Condition.tired);
      for (final s in tired.slots) {
        expect(missionById(s.missionId)!.effort, 1);
      }

      // 두 개를 더하면 5개가 되고 더하기 줄이 사라진다.
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.textContaining('미션 추가하기'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('pickerTab-특별')));
        await tester.pumpAndSettle();
        final pick = i == 0 ? '미래의 나에게' : '아무것도 하지 않기';
        await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text(pick)));
        await tester.pumpAndSettle();
      }
      final full = (await MissionStore().loadPlan())!;
      expect(full.slots.length, kMaxActiveMissions);
      expect(find.textContaining('미션 추가하기'), findsNothing);

      // 4개째부터는 '전체 보기' 판에서 보인다.
      await tester.tap(find.byKey(const Key('allMissions')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('remove-letter')));
      await tester.pumpAndSettle();
      expect((await MissionStore().loadPlan())!.slots.length, 4);
      expect(find.textContaining('미션 추가하기'), findsOneWidget);
    });

    testWidgets('이미 한 미션은 바꿀 수 없고 다시 열면 기록을 보여 준다 (보상은 한 번)', (tester) async {
      _tall(tester);
      final repo = LocalRecordRepository();
      await tester.pumpWidget(JeoduitApp(
          repository: repo, missionsFor: (_) => [missionById('water')!, missionById('stretch')!, missionById('emotion')!]));
      await tester.pumpAndSettle();
      await tester.tap(find.text('물 한 잔 마시기'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '미션 완료'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('resultDone')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('나중에'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('swap-water')), findsNothing);
      expect(tester.widget<Text>(find.byKey(const Key('coins'))).data, '10');

      // 다시 누르면 수행 화면 대신 남긴 기록이 열린다 (한 미션은 접혀 있다).
      await tester.tap(find.byKey(const Key('doneToggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('물 한 잔 마시기'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, '미션 완료'), findsNothing);
      // 홈에서는 남긴 기록이 아래 판으로 열린다. 바깥을 눌러 닫는다.
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect((await repo.loadAll()).length, 1);
      expect(tester.widget<Text>(find.byKey(const Key('coins'))).data, '10');
    });

    testWidgets('좁은 휴대폰(320px)에서 홈과 모든 수행 화면이 넘치지 않는다', (tester) async {
      _tall(tester, size: const Size(320, 640));
      await tester.pumpWidget(JeoduitApp(
          repository: LocalRecordRepository(),
          missionsFor: (_) => [missionById('new_route')!, missionById('reading')!, missionById('song')!]));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // 첫 방 아래 꾸미기 안내가 있어 오늘의 미션이 화면 아래에 있다.
      await tester.scrollUntilVisible(find.byKey(const Key('conditionButton')), 200);
      await tester.tap(find.byKey(const Key('conditionButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('condition-lively')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());

      final repo = LocalRecordRepository();
      for (final id in [
        'water', 'study', 'walking', 'today_color', 'cleanup', 'emotion', 'song', 'sounds', 'memory', 'letter',
        'do_nothing', 'new_route'
      ]) {
        await tester.pumpWidget(_screen(missionById(id)!, repo));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: id);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('수행 화면', () {
    testWidgets('타이머: 시작·일시 정지·이어하기, 화면을 나갔다 와도 시계 기준으로 이어서 재고 실제 시간을 남긴다', (tester) async {
      _tall(tester);
      final clock = _Clock(DateTime.now());
      final repo = LocalRecordRepository();
      final study = missionById('study')!;
      await tester.pumpWidget(_screen(study, repo, clock: clock, level: 0));
      await tester.pumpAndSettle();
      expect(find.text('00:00'), findsOneWidget);

      await tester.tap(find.byKey(const Key('timerStart')));
      await tester.pump();
      clock.now = clock.now.add(const Duration(seconds: 90));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('01:30'), findsOneWidget);

      // 다른 화면으로 나갔다가 (앱이 뒤로 가도) 시간은 계속 흐른다.
      await tester.pumpWidget(const SizedBox());
      clock.now = clock.now.add(const Duration(minutes: 2));
      await tester.pumpWidget(_screen(study, repo, clock: clock, level: 0));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('03:30'), findsOneWidget);
      expect(find.textContaining('목표 시간을 채웠어요'), findsOneWidget, reason: '작은 시작 3분');

      await tester.tap(find.byKey(const Key('timerPause')));
      await tester.pump();
      clock.now = clock.now.add(const Duration(minutes: 10));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('03:30'), findsOneWidget, reason: '멈춘 동안은 안 센다');

      await tester.tap(find.byKey(const Key('missionDone')));
      await tester.pumpAndSettle();
      final saved = (await repo.loadAll()).single;
      expect(saved.seconds, 210);
      expect(saved.data['goalMet'], isTrue);
      expect(saved.level, 0);
      expect(saved.reward, 10);
      expect(await MissionStore().loadSession('study'), isNull, reason: '끝나면 진행 상태를 지운다');
      expect(find.byKey(const Key('resultCoins')), findsOneWidget);
    });

    testWidgets('같은 날 이미 보상을 받은 미션은 기록만 남고 코인은 0', (tester) async {
      final repo = LocalRecordRepository();
      final now = DateTime.now();
      final earlier = _rec('water', now.subtract(const Duration(minutes: 1)), reward: 10);
      await tester.pumpWidget(_screen(missionById('water')!, repo, records: [earlier]));
      await tester.pumpAndSettle();
      expect(find.text('오늘 이미 보상을 받은 미션이라 기록만 남아요.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('missionDone')));
      await tester.pumpAndSettle();
      expect((await repo.loadAll()).single.reward, 0);
      expect(find.text('기록을 남겼어요'), findsOneWidget);
    });

    testWidgets('감정 기록: 기분과 글이 날짜별로 남고 지난 기록을 다시 본다', (tester) async {
      final repo = LocalRecordRepository();
      final old = MissionRecord(
        id: 'old',
        missionId: 'emotion',
        startedAt: DateTime(2026, 11, 30),
        completedAt: DateTime(2026, 11, 30),
        memo: '시험 끝나서 홀가분',
        data: const {'emotion': 'calm'},
      );
      await tester.pumpWidget(_screen(missionById('emotion')!, repo, records: [old]));
      await tester.pumpAndSettle();
      expect(find.text('시험 끝나서 홀가분'), findsOneWidget, reason: '지난 기록');
      await tester.tap(find.byKey(const Key('missionDone')));
      await tester.pumpAndSettle();
      expect(find.text('기분을 고르거나 한 줄을 적어 주세요'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('emotion-happy')));
      await tester.enterText(find.byKey(const Key('journalText')), '산책이 좋았다');
      await tester.tap(find.byKey(const Key('missionDone')));
      await tester.pumpAndSettle();
      final saved = (await repo.loadAll()).single;
      expect(saved.emotion, 'happy');
      expect(saved.memo, '산책이 좋았다');
      expect(saved.category, 'journal');
    });

    testWidgets('미래의 나에게: 30일 뒤 도착으로 봉인되고, 기록에는 내용을 남기지 않는다', (tester) async {
      _tall(tester);
      final repo = LocalRecordRepository();
      await tester.pumpWidget(_screen(missionById('letter')!, repo));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('letterTitle')), '겨울의 나에게');
      await tester.enterText(find.byKey(const Key('letterText')), '발표 잘 끝냈지?');
      await tester.tap(find.byKey(const ValueKey('letterDays-30')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('missionDone')));
      await tester.pumpAndSettle();

      final letter = (await SpaceStore().load()).letters.single;
      final now = DateTime.now();
      expect(letter.title, '겨울의 나에게');
      expect(letter.text, '발표 잘 끝냈지?');
      expect(letter.days, 30);
      expect(letter.arrived(now), isFalse);
      expect(letter.arrived(now.add(const Duration(days: 29))), isFalse);
      expect(letter.arrived(now.add(const Duration(days: 30, minutes: 1))), isTrue);
      expect(letter.daysLeft(now), 30);

      final record = (await repo.loadAll()).single;
      expect(record.memo, isNot(contains('발표')));
      expect(record.data['letterId'], letter.id);
      expect(record.reward, 10 + kSpecialBonus);
    });

    testWidgets('산책: 위치로 거리를 재고, 튀는 점은 버리며, 경로 대신 시간·거리만 남긴다', (tester) async {
      _tall(tester);
      final clock = _Clock(DateTime.now());
      final repo = LocalRecordRepository();
      final ctrl = StreamController<GeoFix>();
      addTearDown(ctrl.close);
      await tester.pumpWidget(_screen(missionById('walking')!, repo, clock: clock, watch: () => ctrl.stream, level: 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('timerStart')));
      await tester.pump();

      ctrl.add(const GeoFix(lat: 37.5, lng: 127.0, accuracy: 5));
      await tester.pump();
      clock.now = clock.now.add(const Duration(seconds: 60));
      ctrl.add(const GeoFix(lat: 37.5009, lng: 127.0, accuracy: 5)); // 약 100m
      await tester.pump();
      clock.now = clock.now.add(const Duration(seconds: 5));
      ctrl.add(const GeoFix(lat: 37.6, lng: 127.0, accuracy: 5)); // 5초에 11km: 버린다
      await tester.pump();
      clock.now = clock.now.add(const Duration(seconds: 120));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('100m'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('missionDone')));
      await tester.tap(find.byKey(const Key('missionDone')));
      await tester.pumpAndSettle();
      final saved = (await repo.loadAll()).single;
      expect(saved.meters, 100);
      expect(saved.seconds, 185);
      expect(saved.data['goalMet'], isTrue, reason: '작은 시작 3분');
      expect(saved.data.keys, isNot(contains('lat')));
    });

    testWidgets('산책: 위치를 못 쓰면 직접 적어서 완료한다', (tester) async {
      _tall(tester);
      final repo = LocalRecordRepository();
      await tester.pumpWidget(_screen(missionById('walking')!, repo,
          watch: () => Stream<GeoFix>.error(LocationException('위치 권한이 없어 거리를 잴 수 없어요.'))));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('timerStart')));
      await tester.pumpAndSettle();
      expect(find.textContaining('위치 권한이 없어'), findsOneWidget);
      await tester.tap(find.text('직접 적기'));
      await tester.pumpAndSettle();
      expect(find.text('위치로 재기'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('manualMinutes')), '12');
      await tester.tap(find.byKey(const Key('missionDone')));
      await tester.pumpAndSettle();
      final saved = (await repo.loadAll()).single;
      expect(saved.seconds, 720);
      expect(saved.data['manual'], isTrue);
    });
  });

  test('걸음 거리: 오차가 큰 점, 제자리 흔들림, 순간이동은 빼고 센다', () {
    final t0 = DateTime(2026, 12, 7, 10);
    final m = WalkMeter();
    m.add(const GeoFix(lat: 37.5, lng: 127.0, accuracy: 5), t0);
    expect(m.add(const GeoFix(lat: 37.50001, lng: 127.0, accuracy: 5), t0.add(const Duration(seconds: 5))), 0,
        reason: '1m 흔들림');
    expect(m.add(const GeoFix(lat: 37.501, lng: 127.0, accuracy: 120), t0.add(const Duration(seconds: 60))), 0,
        reason: '오차 120m');
    final d = m.add(const GeoFix(lat: 37.5009, lng: 127.0, accuracy: 8), t0.add(const Duration(seconds: 70)));
    expect(d, closeTo(100, 2));
    expect(m.add(const GeoFix(lat: 37.6, lng: 127.0, accuracy: 5), t0.add(const Duration(seconds: 75))), 0,
        reason: '5초에 11km');
    expect(m.meters, closeTo(100, 2));
  });
}
