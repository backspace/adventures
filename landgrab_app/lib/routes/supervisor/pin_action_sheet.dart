import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:landgrab/api/landgrab_api.dart';
import 'package:landgrab/models/draft.dart';
import 'package:landgrab/routes/supervisor/attachment_sheets.dart';
import 'package:landgrab/routes/supervisor/pole_supervision_detail_route.dart';
import 'package:landgrab/routes/supervisor/puzzlet_supervision_detail_route.dart';
import 'package:landgrab/routes/supervisor/validator_picker.dart';
import 'package:landgrab/widgets/action_snackbar.dart';
import 'package:landgrab/widgets/status_badge.dart';

/// Returned to the map view: tells the parent whether to refresh.
enum PinActionResult { unchanged, changed }

Future<PinActionResult> showPolePinSheet(
  BuildContext context, {
  required LandgrabApi api,
  required DraftPole pole,
  List<DraftPuzzlet> allPuzzlets = const [],
  Future<void> Function()? onUndone,
}) async {
  final result = await showModalBottomSheet<PinActionResult>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _PolePinSheet(
      api: api,
      pole: pole,
      allPuzzlets: allPuzzlets,
      onUndone: onUndone,
    ),
  );
  return result ?? PinActionResult.unchanged;
}

Future<PinActionResult> showPuzzletPinSheet(
  BuildContext context, {
  required LandgrabApi api,
  required DraftPuzzlet puzzlet,
  List<DraftPole> allPoles = const [],
  List<DraftPuzzlet> allPuzzlets = const [],
  Future<void> Function()? onUndone,
}) async {
  final result = await showModalBottomSheet<PinActionResult>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _PuzzletPinSheet(
      api: api,
      puzzlet: puzzlet,
      allPoles: allPoles,
      allPuzzlets: allPuzzlets,
      onUndone: onUndone,
    ),
  );
  return result ?? PinActionResult.unchanged;
}

class _PolePinSheet extends StatefulWidget {
  final LandgrabApi api;
  final DraftPole pole;
  final List<DraftPuzzlet> allPuzzlets;
  final Future<void> Function()? onUndone;

  const _PolePinSheet({
    required this.api,
    required this.pole,
    this.allPuzzlets = const [],
    this.onUndone,
  });

  @override
  State<_PolePinSheet> createState() => _PolePinSheetState();
}

class _PolePinSheetState extends State<_PolePinSheet> {
  bool _busy = false;

  Future<void> _quickAssign() async {
    final picked = await pickValidator(
      context,
      api: widget.api,
      excludeUserId: widget.pole.creatorId,
    );
    if (picked == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final validation =
          await widget.api.assignPoleValidation(widget.pole.id, picked.id);
      if (!mounted) return;
      // Capture before pop: the sheet's BuildContext won't be valid for
      // the snackbar action callback, but ScaffoldMessenger/Api/onUndone
      // references survive.
      final api = widget.api;
      final messenger = ScaffoldMessenger.of(context);
      final onUndone = widget.onUndone;
      Navigator.of(context).pop(PinActionResult.changed);
      showActionSnackBar(messenger, SnackBar(
        content: Text('Assigned to ${picked.name ?? picked.email}.'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              await api.unassignPoleValidation(validation.id);
              await onUndone?.call();
            } on DioException catch (e) {
              final detail = e.response?.data?['error']?['detail'] ?? e.message;
              messenger.showSnackBar(
                  SnackBar(content: Text('Undo failed: $detail')));
            }
          },
        ),
      ));
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final detail = e.response?.data?['error']?['detail'] ?? e.message;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Assign failed: $detail')));
    }
  }

  Future<void> _openDetail() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PoleSupervisionDetailRoute(
          api: widget.api,
          pole: widget.pole,
          onChanged: widget.onUndone,
        ),
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pop(
      changed == true ? PinActionResult.changed : PinActionResult.unchanged,
    );
  }

  Future<void> _setStatus(String status, String label) async {
    setState(() => _busy = true);
    try {
      await widget.api.bulkSetStatus(status: status, poleIds: [widget.pole.id]);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop(PinActionResult.changed);
      messenger.showSnackBar(SnackBar(
          content: Text('$label ${widget.pole.label ?? widget.pole.barcode}.')));
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final detail = e.response?.data?['error']?['detail'] ?? e.message;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$label failed: $detail')));
    }
  }

  Future<void> _manageAttachments() async {
    final changed = await showSupervisorPoleAttachments(
      context,
      api: widget.api,
      pole: widget.pole,
      allPuzzlets: widget.allPuzzlets,
    );
    if (!mounted) return;
    if (changed) Navigator.of(context).pop(PinActionResult.changed);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pole;
    final isDraft = p.status == DraftStatus.draft;
    final attachedCount =
        widget.allPuzzlets.where((x) => x.poleId == p.id).length;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    p.label ?? p.barcode,
                    style: Theme.of(context).textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                StatusBadge(label: draftStatusLabel(p.status), color: statusColorFor(draftStatusLabel(p.status))),
              ],
            ),
            const SizedBox(height: 4),
            Text(p.barcode, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            Text(
              '${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}'
              '${p.positionMeta}',
            ),
            if (p.notes != null) ...[
              const SizedBox(height: 8),
              Text(p.notes!),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                if (isDraft) ...[
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _quickAssign,
                      icon: const Icon(Icons.assignment_ind),
                      label: const Text('Assign…'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _busy ? null : _openDetail,
                    child: const Text('Open'),
                  ),
                ] else
                  Expanded(
                    child: FilledButton(
                      onPressed: _busy ? null : _openDetail,
                      child: const Text('Open'),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            // Quick supervisor state changes — the same actions the
            // draw-an-area gesture offers, for one item.
            Wrap(
              spacing: 8,
              children: [
                if (p.status != DraftStatus.validated)
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _setStatus('validated', 'Approved'),
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: const Text('Approve'),
                  ),
                if (p.status != DraftStatus.draft)
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _setStatus('draft', 'Sent to draft'),
                    icon: const Icon(Icons.edit_note, size: 18),
                    label: const Text('Draft'),
                  ),
                if (p.status != DraftStatus.retired)
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _setStatus('retired', 'Removed'),
                    icon: const Icon(Icons.block, size: 18),
                    label: const Text('Remove'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
            const Divider(height: 24),
            // Pole↔puzzlet attachments — attach/detach the same way the
            // author does, but usable on not-yet-validated items too.
            OutlinedButton.icon(
              onPressed: _busy ? null : _manageAttachments,
              icon: const Icon(Icons.link, size: 18),
              label: Text('Puzzlets · $attachedCount attached'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PuzzletPinSheet extends StatefulWidget {
  final LandgrabApi api;
  final DraftPuzzlet puzzlet;
  final List<DraftPole> allPoles;
  final List<DraftPuzzlet> allPuzzlets;
  final Future<void> Function()? onUndone;

  const _PuzzletPinSheet({
    required this.api,
    required this.puzzlet,
    this.allPoles = const [],
    this.allPuzzlets = const [],
    this.onUndone,
  });

  @override
  State<_PuzzletPinSheet> createState() => _PuzzletPinSheetState();
}

class _PuzzletPinSheetState extends State<_PuzzletPinSheet> {
  bool _busy = false;

  Future<void> _quickAssign() async {
    final picked = await pickValidator(
      context,
      api: widget.api,
      excludeUserId: widget.puzzlet.creatorId,
    );
    if (picked == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final validation =
          await widget.api.assignPuzzletValidation(widget.puzzlet.id, picked.id);
      if (!mounted) return;
      final api = widget.api;
      final messenger = ScaffoldMessenger.of(context);
      final onUndone = widget.onUndone;
      Navigator.of(context).pop(PinActionResult.changed);
      showActionSnackBar(messenger, SnackBar(
        content: Text('Assigned to ${picked.name ?? picked.email}.'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              await api.unassignPuzzletValidation(validation.id);
              await onUndone?.call();
            } on DioException catch (e) {
              final detail = e.response?.data?['error']?['detail'] ?? e.message;
              messenger.showSnackBar(
                  SnackBar(content: Text('Undo failed: $detail')));
            }
          },
        ),
      ));
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final detail = e.response?.data?['error']?['detail'] ?? e.message;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Assign failed: $detail')));
    }
  }

  Future<void> _openDetail() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            PuzzletSupervisionDetailRoute(
          api: widget.api,
          puzzlet: widget.puzzlet,
          onChanged: widget.onUndone,
        ),
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pop(
      changed == true ? PinActionResult.changed : PinActionResult.unchanged,
    );
  }

  Future<void> _setStatus(String status, String label) async {
    setState(() => _busy = true);
    try {
      await widget.api
          .bulkSetStatus(status: status, puzzletIds: [widget.puzzlet.id]);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop(PinActionResult.changed);
      messenger.showSnackBar(SnackBar(content: Text('$label this puzzlet.')));
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final detail = e.response?.data?['error']?['detail'] ?? e.message;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$label failed: $detail')));
    }
  }

  DraftPole? get _attachedPole {
    final id = widget.puzzlet.poleId;
    if (id == null) return null;
    for (final pole in widget.allPoles) {
      if (pole.id == id) return pole;
    }
    return null;
  }

  Future<void> _managePole() async {
    final changed = await showSupervisorPuzzletPole(
      context,
      api: widget.api,
      puzzlet: widget.puzzlet,
      allPoles: widget.allPoles,
      allPuzzlets: widget.allPuzzlets,
    );
    if (!mounted) return;
    if (changed) Navigator.of(context).pop(PinActionResult.changed);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.puzzlet;
    final isDraft = p.status == DraftStatus.draft;
    final pole = _attachedPole;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    p.instructions,
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                StatusBadge(label: draftStatusLabel(p.status), color: statusColorFor(draftStatusLabel(p.status))),
              ],
            ),
            const SizedBox(height: 8),
            Text('Answer: ${p.answer} · Difficulty ${p.difficulty}'),
            if (p.region != null) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(Icons.place_outlined,
                      size: 16, color: Theme.of(context).hintColor),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      p.region!.breadcrumb,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
            if (p.latitude != null && p.longitude != null) ...[
              const SizedBox(height: 4),
              Text(
                '${p.latitude!.toStringAsFixed(5)}, ${p.longitude!.toStringAsFixed(5)}'
                '${p.accuracyM != null ? ' · ±${p.accuracyM!.toStringAsFixed(0)} m' : ''}',
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                if (isDraft) ...[
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _quickAssign,
                      icon: const Icon(Icons.assignment_ind),
                      label: const Text('Assign…'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _busy ? null : _openDetail,
                    child: const Text('Open'),
                  ),
                ] else
                  Expanded(
                    child: FilledButton(
                      onPressed: _busy ? null : _openDetail,
                      child: const Text('Open'),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            // Quick supervisor state changes — the same actions the
            // draw-an-area gesture offers, for one item.
            Wrap(
              spacing: 8,
              children: [
                if (p.status != DraftStatus.validated)
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _setStatus('validated', 'Approved'),
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: const Text('Approve'),
                  ),
                if (p.status != DraftStatus.draft)
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _setStatus('draft', 'Sent to draft'),
                    icon: const Icon(Icons.edit_note, size: 18),
                    label: const Text('Draft'),
                  ),
                if (p.status != DraftStatus.retired)
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _setStatus('retired', 'Removed'),
                    icon: const Icon(Icons.block, size: 18),
                    label: const Text('Remove'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
            const Divider(height: 24),
            // Pole attachment — move this puzzlet onto (or off) a pole the
            // same way the author does, usable at any status.
            OutlinedButton.icon(
              onPressed: _busy ? null : _managePole,
              icon: const Icon(Icons.link, size: 18),
              label: Text(pole == null
                  ? 'Attach to a pole'
                  : 'Pole · ${pole.label ?? pole.barcode}'),
            ),
          ],
        ),
      ),
    );
  }
}
