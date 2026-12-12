import 'package:flutter/material.dart';

import '../../data/tutorial_steps.dart';

/// Registry GlobalKey per-widget agar tidak terjadi duplikasi GlobalKey
/// selama animasi transisi GoRouter antar halaman.
class TutorialTargetRegistry {
  TutorialTargetRegistry._();

  static final TutorialTargetRegistry instance = TutorialTargetRegistry._();

  final Map<TutorialTargetId, List<GlobalKey>> _keys = {};

  void register(TutorialTargetId id, GlobalKey key) {
    final list = _keys.putIfAbsent(id, () => []);
    if (!list.contains(key)) {
      list.add(key);
    }
  }

  void unregister(TutorialTargetId id, GlobalKey key) {
    final list = _keys[id];
    if (list == null) return;
    list.remove(key);
    if (list.isEmpty) {
      _keys.remove(id);
    }
  }

  GlobalKey? activeKeyFor(TutorialTargetId id) {
    final list = _keys[id];
    if (list == null || list.isEmpty) return null;
    for (var i = list.length - 1; i >= 0; i--) {
      final key = list[i];
      if (key.currentContext != null && key.currentContext!.mounted) {
        return key;
      }
    }
    return null;
  }
}

/// Pembungkus widget target agar posisinya dapat disorot oleh interactive tutorial.
class TutorialTarget extends StatefulWidget {
  const TutorialTarget({
    super.key,
    required this.id,
    required this.child,
  });

  final TutorialTargetId id;
  final Widget child;

  @override
  State<TutorialTarget> createState() => _TutorialTargetState();
}

class _TutorialTargetState extends State<TutorialTarget> {
  final GlobalKey _targetKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    TutorialTargetRegistry.instance.register(widget.id, _targetKey);
  }

  @override
  void didUpdateWidget(covariant TutorialTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      TutorialTargetRegistry.instance.unregister(oldWidget.id, _targetKey);
      TutorialTargetRegistry.instance.register(widget.id, _targetKey);
    }
  }

  @override
  void dispose() {
    TutorialTargetRegistry.instance.unregister(widget.id, _targetKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(
      key: _targetKey,
      child: widget.child,
    );
  }
}
