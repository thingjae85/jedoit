import 'mission.dart';
import 'space.dart';

/// 같이 사는 친구(곰인형·햄스터인형·운동화 신은 상어). 돌봐 달라고 하지 않고, 해낸 일에 혼잣말로 반응만 한다.
class Buddy {
  const Buddy(this.id, this.name);
  final String id;
  final String name;

  String get asset => 'assets/space/$id.png';
}

const kBuddies = [Buddy('bear', '곰돌이'), Buddy('hamster', '햄찌'), Buddy('shark', '샤키')];

Buddy buddyById(String id) => kBuddies.firstWhere((b) => b.id == id, orElse: () => kBuddies.first);

const Map<String, List<String>> _byMission = {
  'water': ['물 마셨구나. 나도 한 모금.', '몸이 조금 촉촉해진 느낌이야.'],
  'reading': ['책 냄새 좋다. 무슨 이야기였을까.', '조금이라도 읽었으면 충분하지.'],
  'walking': ['바람 냄새가 묻어 왔네.', '다녀왔구나. 밖은 어땠어?'],
  'stretch': ['쭉— 나도 따라 했어.', '몸이 조금 풀렸겠다.'],
  'sunlight': ['햇빛 받은 얼굴이다. 따뜻해 보여.', '방까지 환해진 것 같아.'],
  'wash': ['개운해 보인다.', '찬물 한 번이면 정신이 번쩍.'],
  'fruit': ['오, 먹었구나.', '달았을까, 셨을까.'],
  'cleanup': ['책상이 조금 넓어졌다.', '한 구역이면 충분해.'],
  'bed': ['이불이 반듯하다. 괜히 기분 좋아.', '오늘 밤엔 잘 잘 것 같아.'],
  'air': ['새 공기 들어온다.', '방이 숨 쉬는 것 같아.'],
  'trash': ['하나 줄었다. 그걸로 충분해.', '방이 조금 가벼워졌어.'],
  'dishes': ['컵이 반짝반짝.', '하나 씻은 것도 해낸 거야.'],
  'study': ['집중한 얼굴이었어.', '조금씩 쌓이는 거야.'],
  'do_nothing': ['잘 쉬었다. 이것도 해낸 거야.', '아무것도 안 하기, 생각보다 어렵지.'],
  'letter': ['편지는 내가 잘 지키고 있을게.', '미래의 너가 좋아하겠다.'],
  'today_color': ['오늘 색깔 찾았다!', '도감에 한 칸 늘었어.'],
  'new_route': ['처음 보는 길이었지?', '낯선 길도 걸어 보니 괜찮지.'],
  'small_happiness': ['작은 행복 하나 모았다.', '이런 순간, 좋다.'],
  'emotion': ['마음을 적어 두면 조금 가벼워져.', '어떤 기분이든 괜찮아.'],
  'compliment': ['맞아, 잘했어.', '나도 같은 생각이야.'],
  'gratitude': ['고마운 일이 있었구나.', '따뜻한 하루였네.'],
  'song': ['그 노래, 나도 들어 볼래.', '오늘이랑 잘 어울린다.'],
  'phone_down': ['푹 자자.', '휴대폰도 쉬는 중.'],
};

/// 미션을 마쳤을 때 한마디. 사진 내용이 아니라 미션에 반응한다.
String buddyReaction(Mission mission, {required bool withPhoto, int seed = 0}) {
  final lines = mission.isCustom
      ? const ['오늘 정한 거, 해냈네.', '스스로 정한 걸 했구나.']
      : _byMission[mission.id] ??
          switch (mission.category) {
            MissionCategory.discovery => withPhoto
                ? const ['오늘은 이런 걸 찾았구나.', '좋은 거 발견했다.']
                : const ['눈으로만 봐도 발견이야.', '찾아본 것만으로도 좋아.'],
            MissionCategory.journal => const ['적어 둔 건 오래 남아.', '오늘의 마음, 잘 넣어 뒀어.'],
            MissionCategory.growth => const ['조금 자랐다.', '해냈구나. 멋지다.'],
            _ => const ['해냈구나.', '오늘 하나 했다.'],
          };
  return lines[seed.abs() % lines.length];
}

/// 첫 미션을 마쳐 상자를 치웠을 때(꾸미기가 열릴 때) 한마디.
const buddyFirstMissionLine = '해냈다! 네가 미션을 하니까 방이 바뀌었어.';

/// 방 카드에 평소 떠 있는 혼잣말. 방 상태를 따라갈 뿐, 아무것도 요구하지 않는다.
/// 첫 방이 아직 상자뿐일 때(꾸미기가 열리기 전)는 미션을 하면 방이 바뀐다는 것을 알려 준다.
/// [firstVisit]이면 앱을 처음 연 날의 인사를 한다.
String buddyIdleLine(SpaceState state, String roomId,
    {required bool doneToday, bool night = false, bool firstVisit = false}) {
  final stage = state.stageOf(roomId);
  if (roomId == kSpaceRooms.first.id && stage == 0) {
    return firstVisit
        ? '어서 와! 아직 상자뿐이지만, 미션을 하나씩 하면 방이 달라질 거야.'
        : '조금 어둡지? 미션 하나만 하면 상자를 치울 수 있어. 그럼 꾸미기도 열려.';
  }
  if (night) return doneToday ? '오늘도 하나 했네. 푹 쉬자.' : '조용한 밤이다. 미션 하나면 방이 조금 밝아질 거야.';
  if (doneToday) return '오늘 방이 조금 밝아졌어.';
  if (stage <= 2) return '미션을 할 때마다 방이 조금씩 바뀌어. 꾸미기도 해 봐!';
  return '여기 꽤 아늑해졌다.';
}
