/// 기기 공유 창을 띄운다. 띄우지 못하면 false (부르는 쪽이 링크 복사로 대신한다).
Future<bool> shareText({required String title, required String text, required String url}) async => false;
