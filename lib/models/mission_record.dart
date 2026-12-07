/// 미션을 마친 뒤 남기는 개인 기록. 사진·메모·수행 결과는 이 기기에만 있고, 나만 본다.
class MissionRecord {
  const MissionRecord({
    required this.id,
    required this.missionId,
    required this.startedAt,
    required this.completedAt,
    this.memo = '',
    this.title,
    this.theme,
    this.photo,
    this.beforePhoto,
    this.category,
    this.proof,
    this.level,
    this.reward,
    this.data = const {},
  });

  final String id;
  final String missionId;
  final DateTime startedAt;
  final DateTime completedAt;
  final String memo;

  /// 직접 만든 미션의 이름. 미션을 지워도 기록에는 이름이 남는다.
  final String? title;

  /// 오늘의 발견 주제 id, 또는 오늘의 색깔 id.
  final String? theme;

  /// 작게 줄인 사진(JPEG, base64). 전후 비교 미션에서는 '한 뒤' 사진.
  /// 이 기기에만 저장하고 서버에는 올리지 않는다.
  final String? photo;

  /// 전후 비교 미션의 '하기 전' 사진.
  final String? beforePhoto;

  /// 갈래와 수행 방식 이름 ([MissionCategory.name], [ProofType.name]).
  /// 직접 만든 미션을 지워도 기록을 나눠 볼 수 있게 함께 남긴다. 예전 기록은 null.
  final String? category;
  final String? proof;

  /// 고른 난이도 0~2. 난이도가 없는 미션은 null.
  final int? level;

  /// 이 기록으로 받은 코인. 예전 기록(null)은 [legacyReward]로 본다.
  /// 같은 미션을 같은 날 또 해도 보상은 한 번만이라 0이 될 수 있다.
  final int? reward;

  /// 수행 결과: seconds(실제 한 시간), targetMinutes, meters, manual, goalMet,
  /// emotion, song, artist, letterId, arrivesAt, memoryOf 등. 상세 경로는 남기지 않는다.
  final Map<String, dynamic> data;

  static const legacyReward = 10;

  bool get hasPhoto => photo != null && photo!.isNotEmpty;
  bool get hasBefore => beforePhoto != null && beforePhoto!.isNotEmpty;

  /// 코인 계산에 쓸 보상.
  int get coins => reward ?? legacyReward;

  /// 방이 자라는 데 세는 기록인지 (보상을 받은 기록만 센다).
  bool get counts => coins > 0;

  int? get seconds => (data['seconds'] as num?)?.toInt();
  int? get meters => (data['meters'] as num?)?.toInt();
  String? get emotion => data['emotion'] as String?;

  MissionRecord copyWith({String? photo, String? beforePhoto, bool dropPhotos = false, int? reward}) => MissionRecord(
        id: id,
        missionId: missionId,
        startedAt: startedAt,
        completedAt: completedAt,
        memo: memo,
        title: title,
        theme: theme,
        photo: dropPhotos ? null : (photo ?? this.photo),
        beforePhoto: dropPhotos ? null : (beforePhoto ?? this.beforePhoto),
        category: category,
        proof: proof,
        level: level,
        reward: reward ?? this.reward,
        data: data,
      );

  /// 서버나 임시 초안에 보낼 때는 사진을 뺀다.
  MissionRecord withoutPhoto() => copyWith(dropPhotos: true);

  Map<String, dynamic> toJson() => {
        'id': id,
        'missionId': missionId,
        'startedAt': startedAt.toIso8601String(),
        'completedAt': completedAt.toIso8601String(),
        'memo': memo,
        if (title != null) 'title': title,
        if (theme != null) 'theme': theme,
        if (photo != null) 'photo': photo,
        if (beforePhoto != null) 'beforePhoto': beforePhoto,
        if (category != null) 'category': category,
        if (proof != null) 'proof': proof,
        if (level != null) 'level': level,
        if (reward != null) 'reward': reward,
        if (data.isNotEmpty) 'data': data,
      };

  /// 형식이 맞지 않으면 예외를 던진다. 저장소에서 잡아서 해당 기록만 건너뛴다.
  factory MissionRecord.fromJson(Map<String, dynamic> json) {
    final data = json['data'];
    return MissionRecord(
      id: json['id'] as String,
      missionId: json['missionId'] as String,
      startedAt: DateTime.parse(json['startedAt'] as String),
      completedAt: DateTime.parse(json['completedAt'] as String),
      memo: (json['memo'] as String?) ?? '',
      title: json['title'] as String?,
      theme: json['theme'] as String?,
      photo: json['photo'] as String?,
      beforePhoto: json['beforePhoto'] as String?,
      category: json['category'] as String?,
      proof: json['proof'] as String?,
      level: (json['level'] as num?)?.toInt(),
      reward: (json['reward'] as num?)?.toInt(),
      data: data is Map ? Map<String, dynamic>.from(data) : const {},
    );
  }
}

/// 같은 날(기기 시각)인지.
bool sameDay(DateTime a, DateTime b) {
  final x = a.toLocal(), y = b.toLocal();
  return x.year == y.year && x.month == y.month && x.day == y.day;
}

/// [day]에 [missionId]로 보상을 이미 받았는지. 중복 보상을 막는 기준.
bool rewardedOn(Iterable<MissionRecord> records, String missionId, DateTime day) =>
    records.any((r) => r.missionId == missionId && r.counts && sameDay(r.completedAt, day));

/// 지금까지 받은 코인 합계.
int totalCoins(Iterable<MissionRecord> records) => records.fold(0, (s, r) => s + r.coins);

/// 방이 자라는 데 세는 기록 수.
int countedRecords(Iterable<MissionRecord> records) => records.where((r) => r.counts).length;
