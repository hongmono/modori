import 'package:flutter/material.dart';
import 'package:modori/core/ui/skeleton.dart';

/// One moving highlight for all visible rows. Only this paint layer changes
/// between frames, independent of task updates and the surrounding tab.
class TaskSkeleton extends StatelessWidget {
  const TaskSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const Skeleton(shape: SkeletonShape.tasks, label: '작업 불러오는 중');
}
