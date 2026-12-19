import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/recipe_text.dart';
import '../data/recipes_providers.dart';
import '../domain/recipe.dart';

const _bg = Color(0xFF24170F);
const _panel = Color(0xFF3A281D);
const _line = Color(0xFF5A4335);
const _text = Color(0xFFFBF1EA);
const _soft = Color(0xFFD9C3B4);
const _accent = Color(0xFFFFB68A);

/// Full-screen, one step at a time, with the screen kept awake.
class CookModeScreen extends ConsumerStatefulWidget {
  const CookModeScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<CookModeScreen> createState() => _CookModeScreenState();
}

class _CookModeScreenState extends ConsumerState<CookModeScreen> {
  final _pages = PageController();
  var _index = 0;

  // One running timer at a time, shown on every step.
  Timer? _ticker;
  Duration? _remaining;
  String? _timerLabel;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
  }

  @override
  void dispose() {
    WakelockPlus.disable();
    _ticker?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _go(int index, int count) {
    if (index < 0 || index >= count) return;
    _pages.animateToPage(
      index,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  void _startTimer(Duration d, int stepNumber) {
    _ticker?.cancel();
    setState(() {
      _remaining = d;
      _timerLabel = 'Step $stepNumber';
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      final left = (_remaining ?? Duration.zero) - const Duration(seconds: 1);
      if (left <= Duration.zero) {
        t.cancel();
        setState(() => _remaining = Duration.zero);
        HapticFeedback.heavyImpact();
        SystemSound.play(SystemSoundType.alert);
        if (mounted) _timerDone();
      } else {
        setState(() => _remaining = left);
      }
    });
  }

  Future<void> _timerDone() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Time's up"),
        content: Text('The timer for ${_timerLabel ?? 'this step'} has finished.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
    if (mounted) setState(() => _remaining = null);
  }

  void _stopTimer() {
    _ticker?.cancel();
    setState(() => _remaining = null);
  }

  void _showIngredients(Recipe recipe) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.95,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text(
              'Ingredients',
              style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            for (final i in recipe.ingredients)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: '${i.amount()} ',
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                    TextSpan(text: i.description),
                  ]),
                  style: const TextStyle(fontSize: 17),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recipe = ref.watch(recipesProvider).hasValue
        ? ref.read(recipesProvider.notifier).byId(widget.id)
        : null;
    if (recipe == null || recipe.steps.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This recipe has no steps yet.')),
      );
    }
    final steps = recipe.steps;
    final count = steps.length;
    final last = _index == count - 1;

    return Theme(
      data: Theme.of(context).copyWith(
        scaffoldBackgroundColor: _bg,
        colorScheme: Theme.of(context).colorScheme.copyWith(
              surface: _bg,
              onSurface: _text,
              primary: _accent,
            ),
      ),
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton.filled(
                      tooltip: 'Exit cook mode',
                      style: IconButton.styleFrom(backgroundColor: _panel, foregroundColor: _text),
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Text(
                        'Step ${_index + 1} of $count',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: _soft, fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                    ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _text,
                        side: const BorderSide(color: _line),
                        minimumSize: const Size(0, 40),
                      ),
                      onPressed: recipe.ingredients.isEmpty ? null : () => _showIngredients(recipe),
                      child: const Text('Ingredients'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: (_index + 1) / count,
                    minHeight: 6,
                    backgroundColor: _panel,
                    color: _accent,
                  ),
                ),
                if (_remaining != null) ...[
                  const SizedBox(height: 12),
                  _RunningTimer(
                    label: _timerLabel ?? '',
                    remaining: _remaining!,
                    onStop: _stopTimer,
                  ),
                ],
                Expanded(
                  child: PageView.builder(
                    controller: _pages,
                    itemCount: count,
                    onPageChanged: (i) => setState(() => _index = i),
                    itemBuilder: (context, i) {
                      final timer = findTimer(steps[i].text);
                      return SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              recipe.title.toUpperCase(),
                              style: const TextStyle(
                                color: _accent,
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              steps[i].text,
                              style: const TextStyle(
                                color: _text,
                                fontSize: 28,
                                height: 1.3,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (timer != null) ...[
                              const SizedBox(height: 24),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: _accent,
                                  foregroundColor: const Color(0xFF2A1408),
                                  minimumSize: const Size(0, 56),
                                  padding: const EdgeInsets.symmetric(horizontal: 22),
                                ),
                                onPressed: () => _startTimer(timer, i + 1),
                                icon: const Icon(Icons.timer_outlined),
                                label: Text('Start ${formatDuration(timer)} timer'),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const Text(
                  'Screen stays on while you cook',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _soft, fontSize: 13),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _text,
                          side: const BorderSide(color: _line),
                          minimumSize: const Size.fromHeight(60),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        ),
                        onPressed: _index == 0 ? null : () => _go(_index - 1, count),
                        child: const Text('Back'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: _text,
                          foregroundColor: const Color(0xFF2A1408),
                          minimumSize: const Size.fromHeight(60),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        ),
                        onPressed: last
                            ? () => Navigator.of(context).pop()
                            : () => _go(_index + 1, count),
                        child: Text(last ? 'Done' : 'Next step'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RunningTimer extends StatelessWidget {
  const _RunningTimer({required this.label, required this.remaining, required this.onStop});

  final String label;
  final Duration remaining;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(color: _panel, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          const Icon(Icons.timer_outlined, color: _accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$label · ${formatClock(remaining)}',
              style: const TextStyle(color: _text, fontSize: 18, fontWeight: FontWeight.w900),
            ),
          ),
          TextButton(
            onPressed: onStop,
            style: TextButton.styleFrom(foregroundColor: _soft),
            child: const Text('Stop'),
          ),
        ],
      ),
    );
  }
}
