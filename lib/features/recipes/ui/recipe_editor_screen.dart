import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ingredients/ingredient_parser.dart';
import '../../../core/photos/photo_service.dart';
import '../../../core/recipe_text.dart';
import '../../../core/router.dart';
import '../../../core/session.dart';
import '../../../core/theme.dart';
import '../../../core/units/quantity_format.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/recipe_photo.dart';
import '../data/recipe_import.dart';
import '../data/recipes_providers.dart';
import '../domain/ingredient.dart';
import '../domain/recipe.dart';
import 'browser_import_screen.dart';

/// Create a recipe (no [id]) or edit one. A full page rather than a bottom
/// sheet, so the keyboard never covers the field being typed in.
class RecipeEditorScreen extends ConsumerStatefulWidget {
  const RecipeEditorScreen({super.key, this.id});

  final String? id;

  @override
  ConsumerState<RecipeEditorScreen> createState() => _RecipeEditorScreenState();
}

class _RecipeEditorScreenState extends ConsumerState<RecipeEditorScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _source = TextEditingController();
  final _servings = TextEditingController();
  final _prep = TextEditingController();
  final _cook = TextEditingController();
  final _ingredients = TextEditingController();
  final _steps = TextEditingController();
  final _notes = TextEditingController();

  Recipe? _existing;
  var _loaded = false;
  var _collectionIds = <String>{};
  var _dietary = const Dietary();
  Difficulty? _difficulty;

  /// A newly picked photo, not uploaded until Save.
  PickedPhoto? _newPhoto;
  var _removePhoto = false;
  var _picking = false;

  /// The website's photo from a link import, already in Cloud Storage.
  UploadedPhoto? _importedPhoto;
  String? _description;
  String? _sourceName;
  var _importing = false;

  /// Id picked for a new recipe the first time it's needed (an import saves
  /// its photo under it), then used when saving.
  String? _newId;

  var _saving = false;
  var _leaving = false;
  String _initialSnapshot = '';

  List<TextEditingController> get _controllers =>
      [_title, _source, _servings, _prep, _cook, _ingredients, _steps, _notes];

  @override
  void initState() {
    super.initState();
    _ingredients.addListener(_onIngredientsChanged);
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _onIngredientsChanged() => setState(() {});

  /// Fills the form once, from the recipe being edited.
  void _load(Recipe? r) {
    _loaded = true;
    _existing = r;
    if (r != null) {
      _title.text = r.title;
      _source.text = r.sourceUrl ?? '';
      _servings.text = r.servings == null ? '' : formatDecimal(r.servings!);
      _prep.text = r.prepMinutes?.toString() ?? '';
      _cook.text = r.cookMinutes?.toString() ?? '';
      _ingredients.text = joinIngredientLines([
        for (final i in r.ingredients) (raw: i.raw, section: i.section),
      ]);
      _steps.text = r.steps.map((s) => s.text).join('\n\n');
      _notes.text = r.notes ?? '';
      _collectionIds = {...r.collectionIds};
      _dietary = r.dietary;
      _difficulty = r.difficulty;
      _description = r.description;
      _sourceName = r.sourceName;
    }
    _initialSnapshot = _snapshot();
  }

  String _snapshot() => [
        for (final c in _controllers) c.text,
        (_collectionIds.toList()..sort()).join(','),
        _dietary.toJson().toString(),
        _difficulty?.name ?? '',
        '${_newPhoto != null}|$_removePhoto|${_importedPhoto?.photoPath}',
      ].join('\u0000');

  bool get _dirty => _loaded && _snapshot() != _initialSnapshot;

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final router = GoRouter.of(context);
    final notifier = ref.read(recipesProvider.notifier);
    final old = _existing;

    try {
      final id = old?.id ?? _newId ?? await notifier.newId();

      // Photo: upload a new one, drop a removed one, or keep what's there.
      var photoPath = _removePhoto ? null : old?.photoPath;
      var thumbPath = _removePhoto ? null : old?.thumbPath;
      var photoUrl = _removePhoto ? null : old?.photoUrl;
      var thumbUrl = _removePhoto ? null : old?.thumbUrl;
      final picked = _newPhoto;
      final imported = _importedPhoto;
      if (picked == null && imported != null && !_removePhoto) {
        photoPath = imported.photoPath;
        thumbPath = imported.thumbPath;
        photoUrl = imported.photoUrl;
        thumbUrl = imported.thumbUrl;
      }
      if (picked != null) {
        final session = await ref.read(sessionProvider.future);
        if (session == null) throw StateError('Not signed in');
        final uploaded = await ref.read(photoServiceProvider).upload(
              householdId: session.householdId,
              recipeId: id,
              photo: picked,
            );
        photoPath = uploaded.photoPath;
        thumbPath = uploaded.thumbPath;
        photoUrl = uploaded.photoUrl;
        thumbUrl = uploaded.thumbUrl;
      }

      final lines = splitIngredientLines(_ingredients.text);
      final source = _source.text.trim();
      final recipe = Recipe(
        id: id,
        title: _title.text.trim(),
        description: _description,
        photoPath: photoPath,
        thumbPath: thumbPath,
        photoUrl: photoUrl,
        thumbUrl: thumbUrl,
        sourceUrl: source.isEmpty ? null : source,
        sourceName: (source == old?.sourceUrl || source == _importedSource)
            ? _sourceName
            : null,
        servings: double.tryParse(_servings.text.trim()),
        prepMinutes: int.tryParse(_prep.text.trim()),
        cookMinutes: int.tryParse(_cook.text.trim()),
        ingredients: [
          for (final (i, l) in lines.indexed)
            Ingredient.fromLine('i${i + 1}', l.text, section: l.section),
        ],
        steps: [
          for (final (i, t) in splitSteps(_steps.text).indexed)
            RecipeStep(id: 's${i + 1}', text: t),
        ],
        collectionIds: _collectionIds.toList(),
        tags: old?.tags ?? const [],
        dietary: _dietary,
        difficulty: _difficulty,
        cost: old?.cost,
        favorite: old?.favorite ?? false,
        rating: old?.rating,
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        timesCooked: old?.timesCooked ?? 0,
        lastCookedAt: old?.lastCookedAt,
        createdBy: old?.createdBy,
        sharedFrom: old?.sharedFrom,
        shareId: old?.shareId,
        legacyId: old?.legacyId,
        createdAt: old?.createdAt,
        updatedAt: old?.updatedAt,
      );
      await notifier.save(recipe);
      final photos = ref.read(photoServiceProvider);
      final replaced = picked != null || _removePhoto || imported != null;
      if (old != null && replaced && old.photoPath != photoPath) {
        // The old files are no longer used.
        await photos.delete([old.photoPath, old.thumbPath]);
      }
      if (imported != null && imported.photoPath != photoPath) {
        await photos.delete([imported.photoPath, imported.thumbPath]);
      }
      _leaving = true;
      router.pop();
      if (old == null) await router.push(Routes.recipe(id));
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, friendlyError(e));
      }
    }
  }

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: const Text('Discard changes?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (!(leave ?? false) || !mounted) return;
    _dropImportedPhoto();
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.pop();
    });
  }

  bool get _hasPhoto =>
      _newPhoto != null ||
      (!_removePhoto && (_importedPhoto != null || _existing?.photoUrl != null));

  /// The link an import came from, so its site name is kept on save.
  String? _importedSource;

  /// Deletes an imported photo that won't be used (best effort).
  void _dropImportedPhoto() {
    final p = _importedPhoto;
    if (p == null) return;
    _importedPhoto = null;
    unawaited(ref.read(photoServiceProvider).delete([p.photoPath, p.thumbPath]));
  }

  Future<void> _importFromLink() async {
    final typed = await showDialog<String>(
      context: context,
      builder: (ctx) => _LinkDialog(initial: findUrl(_source.text) ?? ''),
    );
    if (typed == null || typed.trim().isEmpty || !mounted) return;
    final url = findUrl(typed) ?? typed.trim();
    setState(() => _importing = true);
    String? photoId;
    try {
      final id = _existing?.id ??
          (_newId ??= await ref.read(recipesProvider.notifier).newId());
      // Only fetch the site's photo when the recipe doesn't have one yet.
      final wantPhoto = _newPhoto == null &&
          (_removePhoto || _existing?.photoUrl == null);
      photoId = wantPhoto ? id : null;
      final r = await ref
          .read(recipeImporterProvider)
          .importUrl(url, recipeId: photoId);
      if (mounted) _applyImport(r);
    } on ImportFailure catch (e) {
      if (!mounted) return;
      if (!e.browserMayWork) {
        showMessage(context, e.message);
        return;
      }
      // The site refused the server; a browser on the phone usually gets in.
      showMessage(context, "That site doesn't let apps read it directly, so it's opening here.");
      setState(() => _importing = false);
      final r = await openBrowserImport(context, url: url, recipeId: photoId);
      if (r != null && mounted) _applyImport(r);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _applyImport(ImportedRecipe r) {
    if (r.photo != null) _dropImportedPhoto();
    setState(() {
      if (_title.text.trim().isEmpty) _title.text = r.title;
      _source.text = r.sourceUrl;
      _importedSource = r.sourceUrl;
      if (r.servings != null) _servings.text = formatDecimal(r.servings!);
      if (r.prepMinutes != null) _prep.text = '${r.prepMinutes}';
      if (r.cookMinutes != null) _cook.text = '${r.cookMinutes}';
      _ingredients.text = r.ingredientLines.join('\n');
      _steps.text = r.steps.map((s) => s.text).join('\n\n');
      _description = _description ?? r.description;
      _sourceName = r.sourceName;
      if (r.photo != null) {
        _importedPhoto = r.photo;
        _removePhoto = false;
      }
    });
    showMessage(context, 'Imported. Check it over, then tap Save.');
  }

  Widget _importCard() {
    final theme = Theme.of(context);
    return AppCard(
      child: Row(
        children: [
          Icon(Icons.link, color: theme.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Import from a website',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  'Paste a link and the ingredients, steps and photo fill in.',
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _importing
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : FilledButton.tonal(
                  // The theme makes filled buttons full width; in a row that
                  // has no width to fill.
                  style: FilledButton.styleFrom(minimumSize: const Size(80, 40)),
                  onPressed: _saving ? null : _importFromLink,
                  child: const Text('Import'),
                ),
        ],
      ),
    );
  }

  Future<void> _choosePhoto() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from library'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            if (_hasPhoto)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Remove photo'),
                onTap: () => Navigator.pop(ctx, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'remove') {
      _dropImportedPhoto();
      setState(() {
        _newPhoto = null;
        _removePhoto = _existing?.photoUrl != null;
      });
      return;
    }
    setState(() => _picking = true);
    try {
      final photo = await ref.read(photoServiceProvider).pick(
            choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
          );
      if (photo != null && mounted) {
        _dropImportedPhoto();
        setState(() {
          _newPhoto = photo;
          _removePhoto = false;
        });
      }
    } catch (e) {
      if (mounted) showMessage(context, "Couldn't use that photo. Please try another.");
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Widget _photoArea() {
    final scheme = Theme.of(context).colorScheme;
    final Widget content;
    if (_picking) {
      content = const Center(child: CircularProgressIndicator());
    } else if (_newPhoto != null) {
      content = Image.memory(_newPhoto!.full, fit: BoxFit.cover);
    } else if (_importedPhoto != null && !_removePhoto) {
      content = RecipePhoto(url: _importedPhoto!.photoUrl, seed: 'import');
    } else if (_hasPhoto) {
      content = RecipePhoto(url: _existing!.photoUrl, seed: _existing!.id);
    } else {
      content = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.add_a_photo_outlined, color: scheme.onSurfaceVariant),
          const SizedBox(height: 6),
          Text(
            'Add a photo',
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      );
    }
    return Semantics(
      button: true,
      label: _hasPhoto ? 'Change photo' : 'Add a photo',
      child: InkWell(
        onTap: _picking || _saving ? null : _choosePhoto,
        borderRadius: BorderRadius.circular(16),
        child: AppCard(
          child: SizedBox(
            height: _hasPhoto ? 200 : 110,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                content,
                if (_hasPhoto && !_picking)
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Text(
                        'Change',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _newCollection() async {
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => const _NameDialog(),
    );
    if (name == null || name.trim().isEmpty) return;
    final existing = ref.read(collectionsProvider);
    final count = existing.hasValue ? existing.requireValue.length : 0;
    final color = AppColors.photoTints[count % AppColors.photoTints.length];
    try {
      final c = await ref
          .read(collectionsProvider.notifier)
          .create(name, color.toARGB32());
      setState(() => _collectionIds.add(c.id));
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final recipes = ref.watch(recipesProvider);
    if (!_loaded) {
      if (widget.id == null) {
        _load(null);
      } else if (recipes.hasValue) {
        _load(ref.read(recipesProvider.notifier).byId(widget.id!));
      } else {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
    }
    final isNew = _existing == null;
    final collections = ref.watch(collectionsProvider);
    final collectionList =
        collections.hasValue ? collections.requireValue : <RecipeCollection>[];

    return PopScope(
      canPop: !_dirty || _leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Cancel',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: Text(isNew ? 'New recipe' : 'Edit recipe'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(80, 40)),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save'),
              ),
            ),
          ],
        ),
        body: Form(
          key: _form,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              if (isNew || (_existing?.ingredients.isEmpty ?? false)) ...[
                _importCard(),
                const SizedBox(height: 12),
              ],
              _photoArea(),
              const SizedBox(height: 16),
              TextFormField(
                controller: _title,
                decoration: _field('Title'),
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Give the recipe a name' : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _numberField(_servings, 'Serves')),
                  const SizedBox(width: 8),
                  Expanded(child: _numberField(_prep, 'Prep (min)')),
                  const SizedBox(width: 8),
                  Expanded(child: _numberField(_cook, 'Cook (min)')),
                ],
              ),
              const SizedBox(height: 20),
              _Heading(
                'Ingredients',
                hint: 'One per line. Paste a whole list. "Sauce:" starts a section.',
              ),
              TextFormField(
                controller: _ingredients,
                decoration: _field(null).copyWith(
                  hintText: '2 cups flour\n1 tsp salt\n3 large eggs',
                ),
                keyboardType: TextInputType.multiline,
                minLines: 4,
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
              ),
              _ParsedPreview(text: _ingredients.text),
              const SizedBox(height: 20),
              _Heading('Steps', hint: 'One per line, or a blank line between steps.'),
              TextFormField(
                controller: _steps,
                decoration: _field(null).copyWith(
                  hintText: 'Preheat the oven to 400°F.\nMix the dry ingredients.',
                ),
                keyboardType: TextInputType.multiline,
                minLines: 4,
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 20),
              _Heading('Collections'),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final c in collectionList)
                    FilterChip(
                      label: Text(c.name.trim()),
                      selected: _collectionIds.contains(c.id),
                      onSelected: (on) => setState(() {
                        on ? _collectionIds.add(c.id) : _collectionIds.remove(c.id);
                      }),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 18),
                    label: const Text('New collection'),
                    onPressed: _newCollection,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _source,
                decoration: _field('Website (optional)'),
                keyboardType: TextInputType.url,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                validator: (v) {
                  final t = v?.trim() ?? '';
                  if (t.isEmpty) return null;
                  final uri = Uri.tryParse(t);
                  return (uri == null || !uri.hasScheme || uri.host.isEmpty)
                      ? 'Use a full link, starting with https://'
                      : null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notes,
                decoration: _field('Notes (optional)'),
                keyboardType: TextInputType.multiline,
                minLines: 2,
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  'More details',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                childrenPadding: const EdgeInsets.only(bottom: 8),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Difficulty'),
                  const SizedBox(height: 6),
                  SegmentedButton<Difficulty?>(
                    showSelectedIcon: false,
                    emptySelectionAllowed: true,
                    segments: const [
                      ButtonSegment(value: Difficulty.easy, label: Text('Easy')),
                      ButtonSegment(value: Difficulty.medium, label: Text('Medium')),
                      ButtonSegment(value: Difficulty.hard, label: Text('Hard')),
                    ],
                    selected: {if (_difficulty != null) _difficulty},
                    onSelectionChanged: (s) =>
                        setState(() => _difficulty = s.isEmpty ? null : s.first),
                  ),
                  const SizedBox(height: 14),
                  const Text('Dietary'),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      _dietChip('Vegetarian', _dietary.vegetarian,
                          (v) => _setDiet(vegetarian: v)),
                      _dietChip('Vegan', _dietary.vegan, (v) => _setDiet(vegan: v)),
                      _dietChip('Gluten-free', _dietary.glutenFree,
                          (v) => _setDiet(glutenFree: v)),
                      _dietChip('Dairy-free', _dietary.dairyFree,
                          (v) => _setDiet(dairyFree: v)),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _setDiet({bool? vegetarian, bool? vegan, bool? glutenFree, bool? dairyFree}) {
    setState(() {
      _dietary = Dietary(
        vegetarian: vegetarian ?? _dietary.vegetarian,
        vegan: vegan ?? _dietary.vegan,
        glutenFree: glutenFree ?? _dietary.glutenFree,
        dairyFree: dairyFree ?? _dietary.dairyFree,
      );
    });
  }

  Widget _dietChip(String label, bool on, ValueChanged<bool> onChanged) =>
      FilterChip(label: Text(label), selected: on, onSelected: onChanged);

  Widget _numberField(TextEditingController c, String label) => TextFormField(
        controller: c,
        decoration: _field(label),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        textInputAction: TextInputAction.next,
      );

  InputDecoration _field(String? label) => InputDecoration(
        labelText: label,
        filled: true,
        fillColor: Theme.of(context).brightness == Brightness.light
            ? Colors.white
            : null,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        alignLabelWithHint: true,
      );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.hint});

  final String text;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
          ),
          if (hint != null)
            Text(
              hint!,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

/// Shows how each typed ingredient line was understood, so mistakes are
/// caught before saving: [2 cups] [flour], [1 tsp] [salt].
class _ParsedPreview extends StatelessWidget {
  const _ParsedPreview({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final lines = splitIngredientLines(text);
    if (lines.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final l in lines) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Builder(builder: (context) {
                  final p = parseIngredient(l.text);
                  final amount = formatAmount(p.quantity, p.quantityMax, p.unit);
                  return Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (amount.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            amount,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                      Text(p.name),
                      if (p.note != null)
                        Text(
                          p.note!,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      if (l.section != null)
                        Text(
                          '· ${l.section}',
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  );
                }),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LinkDialog extends StatefulWidget {
  const _LinkDialog({required this.initial});

  final String initial;

  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Import from a website'),
      content: TextField(
        controller: _c,
        autofocus: true,
        keyboardType: TextInputType.url,
        autocorrect: false,
        decoration: const InputDecoration(hintText: 'Paste the recipe link'),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(80, 40)),
          onPressed: () => Navigator.pop(context, _c.text),
          child: const Text('Import'),
        ),
      ],
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New collection'),
      content: TextField(
        controller: _c,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(hintText: 'e.g. Weeknight dinners'),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(80, 40)),
          onPressed: () => Navigator.pop(context, _c.text),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
