import 'package:modori/features/chat/domain/conversations.dart';

abstract interface class LibraryApi {
  Future<List<Json>> schedules();
  Future<List<Json>> memories(String query);
  Future<String> memory(String file);
}
