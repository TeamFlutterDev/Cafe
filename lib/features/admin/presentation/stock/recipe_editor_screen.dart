import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/backend/backend.dart';
import '../../../../core/utils/api_helper.dart';
import '../../../../core/utils/first_letter_caps_formatter.dart';
import '../../../../core/widgets/network_error_view.dart';
import '../../../../models/inventory_models.dart';
import '../../../../providers/providers.dart';
import '../../../../providers/inventory_providers.dart';
import '../../../../core/access/access_guard.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// BOM (Bill of Materials) editor for a single item variant. Edits are held
/// locally and written together by "Save recipe". Reached from the Item Variant
/// screen via a push route.
class RecipeEditorScreen extends ConsumerStatefulWidget {
  const RecipeEditorScreen({
    super.key,
    required this.itemVariantId,
    required this.variantName,
  });

  final String itemVariantId;
  final String variantName;

  @override
  ConsumerState<RecipeEditorScreen> createState() => _RecipeEditorScreenState();
}

class _RecipeEditorScreenState extends ConsumerState<RecipeEditorScreen> {
  /// Unsaved lines; null until the first edit.
  List<VariantRecipe>? _draft;
  String _query = '';
  bool _saving = false;

  List<VariantRecipe> get _saved =>
      ref.read(variantRecipeProvider(widget.itemVariantId)).value ?? const [];

  List<VariantRecipe> get _lines => _draft ?? _saved;

  bool get _dirty {
    final draft = _draft;
    if (draft == null) return false;
    final before = {for (final l in _saved) l.id: l.qtyPerUnit};
    return draft.length != before.length ||
        draft.any((l) => before[l.id] != l.qtyPerUnit);
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    AppFeedback.toast(context, msg, isError: isError);
  }

  VariantRecipe _line(String id, String materialId, double qty) =>
      VariantRecipe(
        id: id,
        itemVariantId: widget.itemVariantId,
        rawMaterialId: materialId,
        qtyPerUnit: qty,
      );

  void _add(RawMaterial m) {
    // Re-adding a removed ingredient reuses its saved row.
    final old = _saved.where((l) => l.rawMaterialId == m.id).firstOrNull;
    setState(
      () => _draft = [
        ..._lines,
        _line(old?.id ?? const Uuid().v4(), m.id, _stepFor(m.unit)),
      ],
    );
  }

  void _setQty(VariantRecipe line, double qty) => setState(
    () => _draft = [
      for (final l in _lines)
        l.id == line.id ? _line(l.id, l.rawMaterialId, qty) : l,
    ],
  );

  void _remove(VariantRecipe line) =>
      setState(() => _draft = _lines.where((l) => l.id != line.id).toList());

  Future<void> _save() async {
    if (_saving) return;
    final draft = _lines;
    if (draft.any((l) => l.qtyPerUnit <= 0)) {
      _snack('Quantity must be greater than 0', isError: true);
      return;
    }
    setState(() => _saving = true);
    try {
      if (!await ensureAccess(context, 'stk.recipe') || !mounted) return;
      final before = {for (final l in _saved) l.id: l.qtyPerUnit};
      final kept = {for (final l in draft) l.id};
      for (final id in before.keys.where((id) => !kept.contains(id))) {
        await safeApiCall(
          () => Backend.deleteRecipeLine(id),
          timeout: const Duration(seconds: 20),
        );
      }
      for (final l in draft.where((l) => before[l.id] != l.qtyPerUnit)) {
        await safeApiCall(
          () => Backend.upsertRecipeLine(l.toJson()),
          timeout: const Duration(seconds: 20),
        );
      }
      ref.invalidate(variantRecipeProvider(widget.itemVariantId));
      await ref
          .read(variantRecipeProvider(widget.itemVariantId).future)
          .timeout(const Duration(seconds: 20));
      if (mounted) setState(() => _draft = null);
      _snack('Recipe saved');
    } catch (e) {
      // The draft is kept, so pressing Save again retries safely.
      _snack('Error: ${friendlyApiError(e)}', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your recipe changes are not saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = ref.watch(authStateProvider).value;
    if (user == null) return const SizedBox.shrink();

    final recipeAsync = ref.watch(variantRecipeProvider(widget.itemVariantId));
    final materialsAsync = ref.watch(rawMaterialsProvider(user.companyId));
    final error = recipeAsync.error ?? materialsAsync.error;

    return PopScope(
      canPop: !_dirty && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _confirmDiscard();
      },
      child: Scaffold(
        backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.variantName,
                style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                'Recipe for 1 unit sold',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: AppColors.textDarkMuted,
                ),
              ),
            ],
          ),
        ),
        body: error != null
            ? NetworkErrorView(
                error: error,
                onRetry: () {
                  ref.invalidate(variantRecipeProvider(widget.itemVariantId));
                  ref.invalidate(rawMaterialsProvider(user.companyId));
                },
              )
            : !recipeAsync.hasValue || !materialsAsync.hasValue
            ? const Center(child: CircularProgressIndicator())
            : _content(isDark, materialsAsync.requireValue),
      ),
    );
  }

  Widget _content(bool isDark, List<RawMaterial> materials) {
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 800;
        final picker = _picker(isDark, materials, wide ? 420 : 220);
        final recipe = _recipeCard(isDark, {
          for (final m in materials) m.id: m,
        });
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 340, child: picker),
                        const SizedBox(width: 16),
                        Expanded(child: recipe),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [picker, const SizedBox(height: 16), recipe],
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget _card(bool isDark, String title, List<Widget> children) {
    return Material(
      color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _picker(bool isDark, List<RawMaterial> materials, double height) {
    final used = {for (final l in _lines) l.rawMaterialId};
    final found = materials
        .where((m) => m.name.toLowerCase().contains(_query))
        .toList();
    return _card(isDark, 'Add ingredients', [
      TextField(
        textCapitalization: TextCapitalization.sentences,
        inputFormatters: const [FirstLetterCapsFormatter()],
        onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
        decoration: InputDecoration(
          hintText: 'Search raw material',
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: height,
        child: found.isEmpty
            ? Center(
                child: Text(
                  materials.isEmpty
                      ? 'Create raw materials first.'
                      : 'No material found',
                  style: GoogleFonts.inter(color: AppColors.textDarkMuted),
                ),
              )
            : ListView.builder(
                itemCount: found.length,
                itemBuilder: (context, i) {
                  final m = found[i];
                  final added = used.contains(m.id);
                  return ListTile(
                    dense: true,
                    enabled: !added && !_saving,
                    title: Text(m.name),
                    subtitle: MoneyText(
                      '₹${m.costPerUnit.toStringAsFixed(2)} per ${m.unit}',
                    ),
                    trailing: Icon(
                      added ? Icons.check_rounded : Icons.add_rounded,
                      color: AppColors.primaryOrange,
                    ),
                    onTap: () => _add(m),
                  );
                },
              ),
      ),
    ]);
  }

  Widget _recipeCard(bool isDark, Map<String, RawMaterial> byId) {
    final lines = _lines;
    final total = lines.fold<double>(
      0,
      (sum, l) =>
          sum + l.qtyPerUnit * (byId[l.rawMaterialId]?.costPerUnit ?? 0),
    );
    return _card(isDark, 'In this recipe · ${lines.length}', [
      if (lines.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Text(
            'No ingredients yet.\nTap a raw material to add it.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(color: AppColors.textDarkMuted),
          ),
        ),
      for (final l in lines)
        _RecipeLineTile(
          key: ValueKey(l.id),
          material: byId[l.rawMaterialId],
          qty: l.qtyPerUnit,
          enabled: !_saving,
          onChanged: (q) => _setQty(l, q),
          onDelete: () => _remove(l),
        ),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.primaryOrange.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            const Expanded(child: Text('Material cost per unit')),
            MoneyText(
              '₹${total.toStringAsFixed(2)}',
              style: GoogleFonts.inter(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.primaryOrange,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: _dirty && !_saving ? _save : null,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primaryOrange,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
        ),
        child: _saving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Save recipe'),
      ),
    ]);
  }
}

/// Quantity added per tap of − / +, and the starting quantity.
double _stepFor(String unit) => switch (unit) {
  'ml' || 'g' => 5,
  'kg' || 'l' => 0.01,
  _ => 1,
};

String _fmt(double v) =>
    v.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

/// One ingredient row with a − / + stepper that also accepts typing.
class _RecipeLineTile extends StatefulWidget {
  const _RecipeLineTile({
    super.key,
    required this.material,
    required this.qty,
    required this.enabled,
    required this.onChanged,
    required this.onDelete,
  });

  final RawMaterial? material;
  final double qty;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final VoidCallback onDelete;

  @override
  State<_RecipeLineTile> createState() => _RecipeLineTileState();
}

class _RecipeLineTileState extends State<_RecipeLineTile> {
  late final TextEditingController _controller = TextEditingController(
    text: _fmt(widget.qty),
  );

  @override
  void didUpdateWidget(covariant _RecipeLineTile old) {
    super.didUpdateWidget(old);
    // Only rewrite the text when the value changed from outside the field.
    if ((double.tryParse(_controller.text) ?? 0) != widget.qty) {
      _controller.text = _fmt(widget.qty);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _step(int direction) {
    final step = _stepFor(widget.material?.unit ?? '');
    final next = double.parse(
      (widget.qty + direction * step).toStringAsFixed(3),
    );
    if (next > 0) widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.material;
    final cost = widget.qty * (m?.costPerUnit ?? 0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  m?.name ?? 'Unknown material',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              MoneyText(
                '₹${cost.toStringAsFixed(2)}',
                style: GoogleFonts.inter(fontWeight: FontWeight.w600),
              ),
              IconButton(
                tooltip: 'Remove',
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: AppColors.error,
                ),
                onPressed: widget.enabled ? widget.onDelete : null,
              ),
            ],
          ),
          Row(
            children: [
              IconButton.filledTonal(
                tooltip: 'Less',
                icon: const Icon(Icons.remove_rounded),
                onPressed: widget.enabled ? () => _step(-1) : null,
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 130,
                child: TextField(
                  controller: _controller,
                  enabled: widget.enabled,
                  textAlign: TextAlign.right,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'^\d*\.?\d{0,3}'),
                    ),
                  ],
                  onChanged: (v) => widget.onChanged(double.tryParse(v) ?? 0),
                  decoration: InputDecoration(
                    isDense: true,
                    suffixText: ' ${m?.unit ?? ''}',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'More',
                icon: const Icon(Icons.add_rounded),
                onPressed: widget.enabled ? () => _step(1) : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
