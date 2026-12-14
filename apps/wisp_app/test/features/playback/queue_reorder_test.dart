// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';

/// Simulates the exact post-removal list splice and `currentIndex` adjustment
/// performed by [WispAudioHandler.reorderQueue].
({List<String> queue, int currentIndex}) _simulateReorder({
  required List<String> queue,
  required int currentIndex,
  required int oldQueueIndex,
  required int newQueueIndex,
}) {
  final next = List<String>.from(queue);
  final item = next.removeAt(oldQueueIndex);
  var adjustedCurrent = currentIndex;
  if (oldQueueIndex < adjustedCurrent) {
    adjustedCurrent--;
  }
  final insertIndex = newQueueIndex.clamp(0, next.length);
  next.insert(insertIndex, item);
  if (adjustedCurrent >= 0 && insertIndex <= adjustedCurrent) {
    adjustedCurrent++;
  }
  return (queue: next, currentIndex: adjustedCurrent);
}

List<String> _wrappedOrder(List<String> queue, int currentIndex) {
  return List<String>.generate(
    queue.length,
    (offset) => queue[(currentIndex + offset) % queue.length],
  );
}

void main() {
  group('WispAudioHandler.computeWrappedReorderTargetIndex', () {
    test('unwrapped queue moves item to very last slot', () {
      const queue = ['A', 'B', 'C', 'D'];
      const currentIndex = 0;

      // Dragging B (queue index 1) past D (onReorder(1, 4) -> target offset 3)
      final target = WispAudioHandler.computeWrappedReorderTargetIndex(
        queueLength: queue.length,
        currentIndex: currentIndex,
        oldQueueIndex: 1,
        targetVisualOffset: 3,
      );
      final result = _simulateReorder(
        queue: queue,
        currentIndex: currentIndex,
        oldQueueIndex: 1,
        newQueueIndex: target,
      );

      expect(result.queue, ['A', 'C', 'D', 'B']);
      expect(result.currentIndex, 0);
      expect(_wrappedOrder(result.queue, result.currentIndex), [
        'A',
        'C',
        'D',
        'B',
      ]);
    });

    test('wrapped queue moves track after current to very end', () {
      // Visual wrapped order: [B (current), C, D, A]
      const queue = ['A', 'B', 'C', 'D'];
      const currentIndex = 1;

      // Drag C (queue index 2, offset 1) to last visual slot (offset 3, after A)
      final target = WispAudioHandler.computeWrappedReorderTargetIndex(
        queueLength: queue.length,
        currentIndex: currentIndex,
        oldQueueIndex: 2,
        targetVisualOffset: 3,
      );
      final result = _simulateReorder(
        queue: queue,
        currentIndex: currentIndex,
        oldQueueIndex: 2,
        newQueueIndex: target,
      );

      expect(result.queue[result.currentIndex], 'B');
      expect(_wrappedOrder(result.queue, result.currentIndex), [
        'B',
        'D',
        'A',
        'C',
      ]);
    });

    test('wrapped queue moves track from before current to immediately after current', () {
      // Visual wrapped order: [C (current), D, A, B]
      const queue = ['A', 'B', 'C', 'D'];
      const currentIndex = 2;

      // Drag A (queue index 0, offset 2) to offset 1 (right after C)
      final target = WispAudioHandler.computeWrappedReorderTargetIndex(
        queueLength: queue.length,
        currentIndex: currentIndex,
        oldQueueIndex: 0,
        targetVisualOffset: 1,
      );
      final result = _simulateReorder(
        queue: queue,
        currentIndex: currentIndex,
        oldQueueIndex: 0,
        newQueueIndex: target,
      );

      expect(result.queue[result.currentIndex], 'C');
      expect(_wrappedOrder(result.queue, result.currentIndex), [
        'C',
        'A',
        'D',
        'B',
      ]);
    });

    test('Apple Music offset mapping (newIndex + 1) moves last item to first up-next slot', () {
      // Visual wrapped order: [D (current), A, B, C]
      // Apple Music up-next list shows [A (0), B (1), C (2)].
      const queue = ['A', 'B', 'C', 'D'];
      const currentIndex = 3;

      // Drag C (up-next index 2, queue index 2) to up-next index 0 -> offset 1
      final target = WispAudioHandler.computeWrappedReorderTargetIndex(
        queueLength: queue.length,
        currentIndex: currentIndex,
        oldQueueIndex: 2,
        targetVisualOffset: 0 + 1,
      );
      final result = _simulateReorder(
        queue: queue,
        currentIndex: currentIndex,
        oldQueueIndex: 2,
        newQueueIndex: target,
      );

      expect(result.queue[result.currentIndex], 'D');
      expect(_wrappedOrder(result.queue, result.currentIndex), [
        'D',
        'C',
        'A',
        'B',
      ]);
    });
  });
}
