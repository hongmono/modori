import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:modori/features/chat/domain/conversations.dart';

part 'spaces.freezed.dart';
part 'spaces.g.dart';

Object? _htmlVersion(Map json, String key) => json['kind'] == 'html' ? json[key] : null;
DateTime? _attempt(int? ms) => ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);

@Freezed(toJson: false)
abstract class Space with _$Space {
  const Space._();
  const factory Space({
    required String id,
    required String title,
    required String placement,
    required int revision,
    required int contentVersion,
    @Default(false) bool forum,
    @Default(false) bool attached,
    @Default(false) bool visible,
    @JsonKey(name: 'refreshFailed', defaultValue: false) required bool failed,
    @JsonKey(fromJson: _attempt) required DateTime? lastAttempt,
    @JsonKey(readValue: _htmlVersion) required int? htmlVersion,
    required Json? schedule,
    required Json? screen,
    required Json? data,
    @Default([]) List<Json> posts,
    required Json? page,
    required Json? selected,
    required Json? summary,
  }) = _Space;
  factory Space.fromJson(Map<String, dynamic> json) => _$SpaceFromJson(json);
  bool get pinned => placement == 'pinned';
  bool matches(Space other) => id == other.id && revision == other.revision && contentVersion == other.contentVersion;
}



abstract interface class HtmlApi {
  Future<String> html(String id, int version);
}

abstract interface class SpaceApi {
  Future<List<Space>> spaces();
  Future<Space> space(String id);
  Future<void> archiveSpace(String id, int revision);
  Future<Space> updateSpace(String id, String command, Json data);

}

abstract interface class NavigationApi {
  Future<void> saveNavigation(Json change);
}

/// Long boards arrive a page at a time and are searched by the hub.
abstract interface class PagedSpaces {
  Future<Space> spacePage(String id, {String query, String? tag, int offset, String? focus});
}
