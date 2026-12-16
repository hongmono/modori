import 'package:freezed_annotation/freezed_annotation.dart';

part 'request.freezed.dart';
part 'request.g.dart';

enum RequestState { queued, answered, untracked }

@Freezed(toJson: false)
abstract class AssistantRequest with _$AssistantRequest {
  const factory AssistantRequest({
    required String id,
    required DateTime at,
    required String source,
    required String title,
    required String text,
    required String? thread,
    required RequestState state,
    required String? answer,
    required DateTime? answeredAt,
  }) = _AssistantRequest;
  factory AssistantRequest.fromJson(Map<String, dynamic> json) => _$AssistantRequestFromJson(json);
}
