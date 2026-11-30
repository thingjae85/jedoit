import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'config.dart';
import 'services/account_service.dart';
import 'services/draft_store.dart';
import 'services/profile_photos.dart';
import 'services/room_service.dart';
import 'services/skin_store.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final drafts = DraftStore()..captureInviteFromUrl();

  AccountService? account;
  RoomService? rooms;
  try {
    await Supabase.initialize(url: supabaseUrl, publishableKey: supabasePublishableKey);
    account = SupabaseAccountService(drafts: drafts);
    rooms = SupabaseRoomService();
    final photos = ProfilePhotos.instance = ProfilePhotos(SupabaseProfilePhotoBackend());
    // 로그아웃하거나 다른 계정으로 들어오면 앞 계정의 사진을 비운다.
    String? lastUser = Supabase.instance.client.auth.currentUser?.id;
    Supabase.instance.client.auth.onAuthStateChange.listen((state) {
      final user = state.session?.user.id;
      if (user != lastUser) photos.clear();
      lastUser = user;
    });
  } catch (_) {
    // 서버에 연결하지 못해도 개인 체험은 이 기기에 기록할 수 있게 한다.
  }
  JdColors.use(await const SkinStore().load());
  runApp(JeoduitApp(account: account, rooms: rooms, drafts: drafts));
}
