import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/dates.dart';
import '../../../core/ingredients/ingredient_parser.dart';
import '../../../core/session.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/common.dart';
import '../data/shopping_providers.dart';
import '../domain/aisles.dart';
import '../domain/list_builder.dart';
import '../domain/merge.dart';
import '../domain/shopping_item.dart';
import 'add_to_list_sheet.dart';

class ShoppingScreen extends ConsumerStatefulWidget {
  const ShoppingScreen({super.key});

  @override
  ConsumerState<ShoppingScreen> createState() => _ShoppingScreenState();
}

class _ShoppingScreenState extends ConsumerState<ShoppingScreen> {
  final _add = TextEditingController();
  final _addFocus = FocusNode();

  @override
  void dispose() {
    _add.dispose();
    _addFocus.dispose();
    super.dispose();
  }

  ShoppingNotifier get _notifier => ref.read(shoppingProvider.notifier);

  Future<void> _quickAdd() async {
    final text = _add.text;
    if (text.trim().isEmpty) return;
    _add.clear();
    _addFocus.requestFocus(); // keep the keyboard up for the next item
    try {
      final added = await _notifier.quickAdd(text);
      if (!added && mounted) showMessage(context, "That's already on the list.");
    } catch (e) {
      if (!mounted) return;
      _add.text = text;
      showMessage(context, friendlyError(e));
    }
  }

  Future<void> _addFromPlan(Session session) async {
    final household = session.household;
    final week = keyOf(weekStartFor(DateTime.now(), household.weekStartsOn));
    final n = await showAddToListSheet(
      context,
      weekStart: week,
      weekStartsOn: household.weekStartsOn,
    );
    if (n != null && n > 0 && mounted) {
      showMessage(context, 'Added $n item${n == 1 ? '' : 's'} to the list.');
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    }
  }

  void _showUndo(String message, Future<void> Function() undo) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(message),
        action: SnackBarAction(label: 'Undo', onPressed: () => _run(undo)),
      ));
  }

  Future<void> _remove(ShoppingItem item) async {
    try {
      await _notifier.remove(item);
      if (mounted) _showUndo('Removed ${item.name}.', () => _notifier.restore(item));
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    }
  }

  Future<void> _clearChecked() async {
    try {
      final removed = await _notifier.clearChecked();
      if (!mounted || removed.isEmpty) return;
      final n = removed.length;
      _showUndo(
        'Cleared $n item${n == 1 ? '' : 's'}.',
        () => _notifier.restoreAll(removed),
      );
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    }
  }

  Future<void> _edit(ShoppingItem item, ShoppingPrefs prefs) async {
    final key = keyFor(item.foodKey, item.name);
    final wasStaple = prefs.staples.contains(key);
    final result = await showModalBottomSheet<_EditResult>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => _EditSheet(item: item, staple: wasStaple),
    );
    if (result == null || !mounted) return;
    if (result.delete) return _remove(item);
    final prefsNotifier = ref.read(shoppingPrefsProvider.notifier);
    await _run(() async {
      if (result.item.aisle != item.aisle) {
        await prefsNotifier.setAisle(key, result.item.aisle);
      }
      if (result.staple != wasStaple) {
        await prefsNotifier.setStaple(key, result.staple);
      }
      if (result.changed) await _notifier.saveItem(result.item);
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    return AsyncView<Session?>(
      value: session,
      onRetry: () => ref.invalidate(sessionProvider),
      data: (s) => s == null ? const SizedBox.shrink() : _buildList(s),
    );
  }

  Widget _buildList(Session session) {
    final items = ref.watch(shoppingProvider);
    final prefsValue = ref.watch(shoppingPrefsProvider);
    final prefs =
        prefsValue.hasValue ? prefsValue.requireValue : const ShoppingPrefs();
    final list = items.hasValue ? items.requireValue : const <ShoppingItem>[];
    final toBuy = list.where((i) => !i.checked).toList();
    final inCart = list.where((i) => i.checked).toList();
    final showWho = session.household.memberUids.length > 1;

    final byAisle = <String, List<ShoppingItem>>{};
    for (final item in toBuy) {
      byAisle.putIfAbsent(item.aisle, () => []).add(item);
    }
    final aisles = [
      ...kAisles.where(byAisle.containsKey),
      ...byAisle.keys.where((a) => !kAisles.contains(a)),
    ];

    Widget row(ShoppingItem item) => _ItemRow(
          key: ValueKey(item.id),
          item: item,
          who: showWho && item.checked ? session.nameOf(item.checkedBy) : '',
          onToggle: () => _run(() => _notifier.toggle(item)),
          onEdit: () => _edit(item, prefs),
          onDelete: () => _remove(item),
        );

    return TabPage(
      title: 'Shopping',
      subtitle: items.hasValue
          ? (toBuy.isEmpty ? 'All done' : '${toBuy.length} to buy')
          : null,
      trailing: PopupMenuButton<String>(
        tooltip: 'Shopping options',
        onSelected: (v) {
          if (v == 'plan') _addFromPlan(session);
          if (v == 'clear') _clearChecked();
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'plan', child: Text("Add this week's meals")),
          if (inCart.isNotEmpty)
            const PopupMenuItem(value: 'clear', child: Text('Clear checked items')),
        ],
      ),
      onRefresh: _notifier.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          TextField(
            controller: _add,
            focusNode: _addFocus,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.sentences,
            onSubmitted: (_) => _quickAdd(),
            decoration: InputDecoration(
              hintText: 'Add an item, e.g. 2 lb chicken',
              prefixIcon: const Icon(Icons.add),
              suffixIcon: IconButton(
                tooltip: 'Add',
                icon: const Icon(Icons.keyboard_return),
                onPressed: _quickAdd,
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (items.hasError && !items.hasValue)
            EmptyState(
              icon: Icons.cloud_off_outlined,
              title: "Couldn't load the list",
              message: friendlyError(items.error),
              actionLabel: 'Try again',
              onAction: () => ref.invalidate(shoppingProvider),
            )
          else if (!items.hasValue)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (list.isEmpty)
            EmptyState(
              icon: Icons.shopping_cart_outlined,
              title: 'Your list is empty',
              message: "Add this week's planned meals and their ingredients are "
                  'combined and sorted by aisle, or type items above.',
              actionLabel: "Add this week's meals",
              onAction: () => _addFromPlan(session),
            )
          else ...[
            for (final aisle in aisles) ...[
              SectionLabel(aisle),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(children: [for (final i in byAisle[aisle]!) row(i)]),
              ),
              const SizedBox(height: 16),
            ],
            if (inCart.isNotEmpty) ...[
              Row(
                children: [
                  Expanded(child: SectionLabel('In the cart · ${inCart.length}')),
                  TextButton(onPressed: _clearChecked, child: const Text('Clear')),
                ],
              ),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(children: [for (final i in inCart) row(i)]),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    super.key,
    required this.item,
    required this.who,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final ShoppingItem item;
  final String who;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final from = sourceSummary(item.sources);
    final details = [
      if (from.isNotEmpty) from,
      if (who.isNotEmpty) 'got it: $who',
    ].join(' · ');
    final amount = item.amountLabel;

    return Dismissible(
      key: ValueKey('dismiss-${item.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: theme.colorScheme.errorContainer,
        child: Icon(Icons.delete_outline, color: theme.colorScheme.onErrorContainer),
      ),
      child: InkWell(
        onTap: onToggle,
        onLongPress: onEdit,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 0, 2),
          child: Row(
            children: [
              Checkbox(
                value: item.checked,
                onChanged: (_) => onToggle(),
                activeColor: AppColors.checked,
                shape: const CircleBorder(),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(children: [
                          TextSpan(
                            text: item.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if (amount.isNotEmpty)
                            TextSpan(
                              text: '  $amount',
                              style: TextStyle(color: muted, fontWeight: FontWeight.w500),
                            ),
                        ]),
                        style: TextStyle(
                          fontSize: 15,
                          decoration: item.checked ? TextDecoration.lineThrough : null,
                          color: item.checked ? muted : null,
                        ),
                      ),
                      if (details.isNotEmpty)
                        Text(
                          details,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: muted),
                        ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Edit ${item.name}',
                icon: Icon(Icons.more_horiz, color: muted),
                onPressed: onEdit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditResult {
  const _EditResult({
    required this.item,
    required this.staple,
    this.changed = false,
    this.delete = false,
  });

  final ShoppingItem item;
  final bool staple;

  /// The name, aisle or amount was changed, so the line needs saving.
  final bool changed;
  final bool delete;
}

class _EditSheet extends StatefulWidget {
  const _EditSheet({required this.item, required this.staple});

  final ShoppingItem item;
  final bool staple;

  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late final _name = TextEditingController(text: widget.item.name);
  late final _amount = TextEditingController(text: widget.item.amountLabel);
  late String _aisle =
      kAisles.contains(widget.item.aisle) ? widget.item.aisle : 'Other';
  late bool _staple = widget.staple;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final item = widget.item;
    final name = _name.text.trim().isEmpty ? item.name : _name.text.trim();
    var updated = item.copyWith(name: name, aisle: _aisle);
    final amountText = _amount.text.trim();
    final amountChanged = amountText != item.amountLabel;
    if (amountChanged) {
      // A typed amount replaces the combined one. The meals stay listed (so
      // adding the week again still skips them) but no longer add amounts.
      final p = parseIngredient('$amountText x');
      final q = amountText.isEmpty ? null : (p.quantityMax ?? p.quantity);
      final unit = q == null ? null : p.unit;
      updated = updated.copyWith(
        clearAmount: true,
        quantity: q,
        unit: unit,
        sources: [
          for (final s in item.sources)
            if (s.recipeTitle.isNotEmpty)
              ShoppingSource(
                recipeTitle: s.recipeTitle,
                recipeId: s.recipeId,
                planEntryId: s.planEntryId,
              ),
          if (q != null) ShoppingSource(recipeTitle: '', quantity: q, unit: unit),
        ],
      );
    }
    Navigator.pop(
      context,
      _EditResult(
        item: updated,
        staple: _staple,
        changed: amountChanged || name != item.name || _aisle != item.aisle,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      // Lift the sheet above the keyboard so the fields stay visible.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Edit item',
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Item'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amount,
                decoration: const InputDecoration(
                  labelText: 'Amount',
                  hintText: 'e.g. 2 lb, 1 can, 3',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _aisle,
                decoration: const InputDecoration(labelText: 'Aisle'),
                items: [
                  for (final a in kAisles) DropdownMenuItem(value: a, child: Text(a)),
                ],
                onChanged: (v) => setState(() => _aisle = v ?? _aisle),
              ),
              const SizedBox(height: 4),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _staple,
                onChanged: (v) => setState(() => _staple = v),
                title: const Text('We usually have this'),
                subtitle: const Text("Left unticked when adding the week's meals."),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () => Navigator.pop(
                      context,
                      _EditResult(item: widget.item, staple: widget.staple, delete: true),
                    ),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Remove'),
                  ),
                  const Spacer(),
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
                    onPressed: _save,
                    child: const Text('Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
