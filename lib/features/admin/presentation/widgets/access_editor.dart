import 'package:flutter/material.dart';

import '../../../../models/access.dart';

const _colors = {
  AccessLevel.allow: Color(0xFF15803D),
  AccessLevel.ask: Color(0xFFB45309),
  AccessLevel.deny: Color(0xFFDC2626),
};

class AccessNote extends StatelessWidget {
  const AccessNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.all(14), child: Text(text)),
  );
}

/// Every screen with its actions and an Allow / Ask manager / No choice.
class AccessEditor extends StatelessWidget {
  const AccessEditor({
    super.key,
    required this.levelOf,
    required this.onChanged,
    this.ownOf,
    this.followsRole = false,
  });

  /// The effective level, shown in the summary and the result tag.
  final AccessLevel Function(String key) levelOf;

  /// Null = read only. A null level means "follow the role".
  final void Function(String key, AccessLevel? level)? onChanged;

  /// The user's own setting, when editing a user.
  final AccessLevel? Function(String key)? ownOf;
  final bool followsRole;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final screen in kAccessScreens)
        Card(
          child: ExpansionTile(
            key: PageStorageKey(screen.name),
            title: Text(screen.name),
            subtitle: Text(
              '${screen.group} · '
              '${screen.actions.where((a) => levelOf(a.key) != AccessLevel.deny).length}'
              ' of ${screen.actions.length} allowed',
            ),
            children: [for (final a in screen.actions) _row(a)],
          ),
        ),
    ],
  );

  Widget _row(AccessAction action) {
    final own = followsRole ? ownOf!(action.key) : levelOf(action.key);
    final result = levelOf(action.key);
    Widget chip(AccessLevel? level, String label) => ChoiceChip(
      label: Text(label),
      selected: own == level,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      onSelected: onChanged == null
          ? null
          : (_) => onChanged!(action.key, level),
    );
    return Padding(
      key: ValueKey('row-${action.key}'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            Text(action.label),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (followsRole) chip(null, 'Role'),
                chip(AccessLevel.allow, AccessLevel.allow.label),
                if (action.canAsk)
                  chip(AccessLevel.ask, AccessLevel.ask.label),
                chip(AccessLevel.deny, AccessLevel.deny.label),
                if (followsRole)
                  Text(
                    '→ ${result.label}',
                    style: TextStyle(
                      color: _colors[result],
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The menu and billing buttons a user will get.
class AccessPreview extends StatelessWidget {
  const AccessPreview({super.key, required this.name, required this.access});

  final String name;
  final Access access;

  @override
  Widget build(BuildContext context) {
    final tables = kAccessScreens.firstWhere((s) => s.viewKey == 'tab.view');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(title: Text('Menu for $name')),
              for (final s in kAccessScreens)
                if (access.can(s.viewKey))
                  ListTile(
                    key: ValueKey('menu-${s.name}'),
                    dense: true,
                    title: Text(s.name),
                  ),
              const ListTile(dense: true, title: Text('My Profile (always)')),
            ],
          ),
        ),
        Card(
          child: Column(
            children: [
              const ListTile(title: Text('Tables & KOT actions')),
              for (final a in tables.actions.skip(1))
                ListTile(
                  dense: true,
                  title: Text(a.label),
                  trailing: Text(
                    switch (access.level(a.key)) {
                      AccessLevel.allow => 'Allowed',
                      AccessLevel.ask => 'Asks a manager',
                      AccessLevel.deny => 'Not allowed',
                    },
                    style: TextStyle(color: _colors[access.level(a.key)]),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class NewRoleDialog extends StatefulWidget {
  const NewRoleDialog({super.key, required this.copyOf});
  final String copyOf;

  @override
  State<NewRoleDialog> createState() => _NewRoleDialogState();
}

class _NewRoleDialogState extends State<NewRoleDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New role'),
    content: TextField(
      key: const ValueKey('role-name'),
      controller: _name,
      autofocus: true,
      maxLength: 40,
      decoration: InputDecoration(
        labelText: 'Role name',
        helperText: 'Starts with the access of ${widget.copyOf}',
      ),
      onSubmitted: (v) => Navigator.of(context).pop(v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_name.text),
        child: const Text('Create'),
      ),
    ],
  );
}
