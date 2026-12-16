import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:modori/features/settings/domain/settings.dart';
import 'package:modori/features/tasks/domain/tasks.dart';

export 'package:modori/features/chat/domain/request.dart';
export 'package:modori/features/settings/domain/settings.dart';
export 'package:modori/features/tasks/domain/tasks.dart';

part 'models.freezed.dart';
part 'models.g.dart';

@Freezed(toJson: false)
abstract class ServiceHealth with _$ServiceHealth {
  const factory ServiceHealth({required String id, required String name, required bool ok, required String detail}) = _ServiceHealth;
  factory ServiceHealth.fromJson(Map<String, dynamic> json) => _$ServiceHealthFromJson(json);
}

@Freezed(toJson: false)
abstract class Dashboard with _$Dashboard {
  const factory Dashboard({
    required DateTime generatedAt,
    required List<Task> needsInput,
    required List<Task> active,
    required Map<String, int> counts,
    required Usage usage,
    required List<ServiceHealth> services,
  }) = _Dashboard;
  factory Dashboard.fromJson(Map<String, dynamic> json) => _$DashboardFromJson(json);
}
