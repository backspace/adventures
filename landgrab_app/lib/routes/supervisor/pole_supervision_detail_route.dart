import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:landgrab/widgets/scroll_insets.dart';
import 'package:landgrab/api/landgrab_api.dart';
import 'package:landgrab/models/draft.dart';
import 'package:landgrab/models/validation.dart';
import 'package:landgrab/routes/author/edit_pole_route.dart';
import 'package:landgrab/routes/supervisor/validator_picker.dart';
import 'package:landgrab/widgets/action_snackbar.dart';
import 'package:landgrab/widgets/confirm_accept_dialog.dart';
import 'package:landgrab/widgets/landgrab_app_bar.dart';
import 'package:landgrab/widgets/location_suggestion_map.dart';
import 'package:landgrab/widgets/mini_location_map.dart';
import 'package:landgrab/widgets/overall_notes_card.dart';
import 'package:landgrab/widgets/status_badge.dart';

class PoleSupervisionDetailRoute extends StatefulWidget {
  final LandgrabApi api;
  final DraftPole pole;

  /// Called after any state-changing action on this pole. The supervisor
  /// list uses this to refresh without waiting for the user to pop back.
  final Future<void> Function()? onChanged;

  const PoleSupervisionDetailRoute({
    super.key,
    required this.api,
    required this.pole,
    this.onChanged,
  });

  @override
  State<PoleSupervisionDetailRoute> createState() =>
      _PoleSupervisionDetailRouteState();
}

class _PoleSupervisionDetailRouteState extends State<PoleSupervisionDetailRoute> {
  late DraftPole _pole;
  List<PoleValidationModel> _validations = const [];
  PoleValidationModel? _activeValidation;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _pole = widget.pole;
    _loadValidations();
  }

  Future<void> _loadValidations() async {
    setState(() => _loading = true);
    try {
      final list = await widget.api.listPoleValidations(_pole.id);
      if (!mounted) return;
      setState(() {
        _validations = list;
        _activeValidation = _pickActive(list);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load validations: $e')),
      );
    }
  }

  PoleValidationModel? _pickActive(List<PoleValidationModel> list) {
    for (final v in list) {
      if (v.status != ValidationStatus.accepted &&
          v.status != ValidationStatus.rejected) {
        return v;
      }
    }
    return null;
  }

  Future<void> _pickAndAssign() async {
    final previous = _activeValidation;
    final picked = await pickValidator(
      context,
      api: widget.api,
      excludeUserId: _pole.creatorId,
      currentValidatorId: previous?.validatorId,
    );
    if (picked == null || !mounted) return;
    if (previous != null && previous.validatorId == picked.id) return;

    setState(() => _busy = true);
    try {
      final validation = previous == null
          ? await widget.api.assignPoleValidation(_pole.id, picked.id)
          : await widget.api.reassignPoleValidation(previous.id, picked.id);
      if (!mounted) return;
      setState(() {
        _activeValidation = validation;
        if (previous == null) {
          _validations = [validation, ..._validations];
        } else {
          _validations = _validations
              .map((v) => v.id == validation.id ? validation : v)
              .toList();
        }
        _busy = false;
      });
      await widget.onChanged?.call();
      _showAssignSnackBar(picked, previous, validation);
    } on DioException catch (e) {
      _showError(e);
    }
  }

  void _showAssignSnackBar(
    ValidatorUser picked,
    PoleValidationModel? previous,
    PoleValidationModel current,
  ) {
    final message = previous == null
        ? 'Assigned to ${picked.name ?? picked.email}.'
        : 'Reassigned to ${picked.name ?? picked.email}.';

    showActionSnackBar(ScaffoldMessenger.of(context), SnackBar(
      content: Text(message),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => _undoAssign(previous, current),
      ),
    ));
  }

  Future<void> _unassign() async {
    final v = _activeValidation;
    if (v == null) return;
    setState(() => _busy = true);
    try {
      await widget.api.unassignPoleValidation(v.id);
      if (!mounted) return;
      setState(() {
        _activeValidation = null;
        _validations = _validations.where((vv) => vv.id != v.id).toList();
        _busy = false;
      });
      final messenger = ScaffoldMessenger.of(context);
      await widget.onChanged?.call();
      messenger.showSnackBar(
        const SnackBar(content: Text('Validator unassigned.')),
      );
    } on DioException catch (e) {
      _showError(e);
    }
  }

  Future<void> _undoAssign(
    PoleValidationModel? previous,
    PoleValidationModel current,
  ) async {
    setState(() => _busy = true);
    try {
      if (previous == null) {
        await widget.api.unassignPoleValidation(current.id);
        if (!mounted) return;
        setState(() {
          _activeValidation = null;
          _validations =
              _validations.where((v) => v.id != current.id).toList();
          _busy = false;
        });
      } else {
        final reverted = await widget.api
            .reassignPoleValidation(current.id, previous.validatorId);
        if (!mounted) return;
        setState(() {
          _activeValidation = reverted;
          _validations = _validations
              .map((v) => v.id == reverted.id ? reverted : v)
              .toList();
          _busy = false;
        });
      }
      await widget.onChanged?.call();
    } on DioException catch (e) {
      _showError(e);
    }
  }

  Future<void> _decide(String status) async {
    final v = _activeValidation;
    if (v == null) return;

    // Accepting a validation applies only the comments already decided; any
    // still-pending suggestion is dropped. Warn before waving one through with
    // undecided comments so corrections aren't silently lost.
    if (status == 'accepted') {
      final pending =
          v.comments.where((c) => c.status == CommentStatus.pending).length;
      if (pending > 0 &&
          !await confirmAcceptWithPendingComments(context, pending)) {
        return;
      }
    }

    setState(() => _busy = true);
    try {
      final updated =
          await widget.api.supervisorTransitionPoleValidation(v.id, status);
      if (!mounted) return;
      setState(() {
        _activeValidation = updated;
        _busy = false;
      });
      Navigator.of(context).pop(true);
    } on DioException catch (e) {
      _showError(e);
    }
  }

  Future<void> _decideComment(String commentId, String status) async {
    setState(() => _busy = true);
    try {
      final updated = await widget.api.decidePoleComment(commentId, status);
      if (!mounted) return;
      final v = _activeValidation;
      if (v != null) {
        final replaced = v.comments.map((c) => c.id == updated.id ? updated : c).toList();
        setState(() {
          _activeValidation = PoleValidationModel(
            id: v.id,
            status: v.status,
            overallNotes: v.overallNotes,
            poleId: v.poleId,
            validatorId: v.validatorId,
            validator: v.validator,
            assignedById: v.assignedById,
            pole: v.pole,
            comments: replaced,
          );
        });
      }
      setState(() => _busy = false);
    } on DioException catch (e) {
      _showError(e);
    }
  }

  Future<void> _editFields() async {
    final updated = await Navigator.of(context).push<DraftPole>(
      MaterialPageRoute(
        builder: (_) =>
            EditPoleRoute(api: widget.api, pole: _pole, asSupervisor: true),
      ),
    );
    if (updated != null && mounted) {
      setState(() => _pole = updated);
    }
  }

  void _showError(DioException e) {
    if (!mounted) return;
    final detail = e.response?.data?['error']?['detail'] ??
        e.response?.data?['errors']?.toString() ??
        e.message;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Action failed: $detail')));
  }

  @override
  Widget build(BuildContext context) {
    final v = _activeValidation;
    final canAssign = v == null && _pole.status == DraftStatus.draft;
    // Any non-terminal validation can be handed to a validator — including a
    // submitted one, which reopens it as fresh work (the supervisor's fix for
    // a mismarked validation, short of rejecting it back to draft).
    final canReassign = v != null &&
        v.status != ValidationStatus.accepted &&
        v.status != ValidationStatus.rejected;
    final canUnassign = v != null &&
        v.status == ValidationStatus.assigned &&
        v.comments.isEmpty;
    final canDecide = v?.status == ValidationStatus.submitted;

    final pastValidations = _validations
        .where((vv) => vv.id != _activeValidation?.id)
        .toList();

    return Scaffold(
      appBar: LandgrabAppBar(
        title: _pole.label ?? _pole.barcode,
        actions: [
          IconButton(
            tooltip: 'Edit fields',
            onPressed: _busy ? null : _editFields,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(onPressed: _loading ? null : _loadValidations, icon: const Icon(Icons.refresh)),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: StatusBadge(
                label: draftStatusLabel(_pole.status),
                color: statusColorFor(draftStatusLabel(_pole.status)),
              ),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
        padding: scrollInsets(context),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Barcode: ${_pole.barcode}'),
                  if (_pole.label != null) Text('Label: ${_pole.label}'),
                  Text(
                    '${_pole.latitude.toStringAsFixed(5)}, ${_pole.longitude.toStringAsFixed(5)}'
                    '${_pole.positionMeta}',
                  ),
                  if (_pole.notes != null) ...[
                    const SizedBox(height: 8),
                    Text('Notes: ${_pole.notes}'),
                  ],
                  const SizedBox(height: 12),
                  MiniLocationMap.pole(
                    latitude: _pole.latitude,
                    longitude: _pole.longitude,
                    label: _pole.label ?? _pole.barcode,
                    color: statusColorFor(draftStatusLabel(_pole.status)),
                    accuracyM: _pole.accuracyM,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (canAssign)
            FilledButton.icon(
              onPressed: _busy ? null : _pickAndAssign,
              icon: const Icon(Icons.assignment_ind),
              label: const Text('Assign to validator'),
            ),
          if (canReassign)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _pickAndAssign,
                      icon: const Icon(Icons.swap_horiz),
                      label: Text(v.validator != null
                          ? 'Change validator (${v.validator!.name ?? v.validator!.email})'
                          : 'Change validator'),
                    ),
                  ),
                  if (canUnassign) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _unassign,
                      icon: const Icon(Icons.person_remove_outlined),
                      label: const Text('Unassign'),
                    ),
                  ],
                ],
              ),
            ),
          if (v != null) ...[
            Text('Active validation', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                title: Text(validationStatusLabel(v.status)),
                subtitle: Text(
                  [
                    if (v.validator != null)
                      'Assigned to ${v.validator!.name ?? v.validator!.email}',
                    '${v.comments.length} comment${v.comments.length == 1 ? '' : 's'}',
                  ].join(' · '),
                ),
              ),
            ),
            OverallNotesCard(v.overallNotes),
            for (final c in v.comments)
              Card(
                child: ListTile(
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.field,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      StatusBadge(
                        label: c.status.name,
                        color: statusColorFor(c.status.name),
                      ),
                    ],
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (c.suggestedValue != null) Text('Suggest: ${c.suggestedValue}'),
                      LocationSuggestionMap(comment: c),
                      if (c.comment != null) Text(c.comment!),
                      if (c.status == CommentStatus.pending && canDecide)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Row(
                            children: [
                              OutlinedButton(
                                onPressed: _busy ? null : () => _decideComment(c.id, 'rejected'),
                                child: const Text('Reject'),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: _busy ? null : () => _decideComment(c.id, 'accepted'),
                                child: const Text('Apply'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),
            if (canDecide)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : () => _decide('rejected'),
                      icon: const Icon(Icons.close),
                      label: const Text('Reject'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : () => _decide('accepted'),
                      icon: const Icon(Icons.check),
                      label: const Text('Accept'),
                    ),
                  ),
                ],
              ),
          ],
          if (pastValidations.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('History', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final past in pastValidations)
              Card(
                child: ExpansionTile(
                  title: Row(
                    children: [
                      Expanded(child: Text(validationStatusLabel(past.status))),
                      StatusBadge(
                        label: past.status.name,
                        color: statusColorFor(past.status.name),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    '${past.comments.length} comment${past.comments.length == 1 ? '' : 's'}',
                  ),
                  children: [
                    OverallNotesCard(past.overallNotes),
                    ...past.comments
                      .map((c) => ListTile(
                            title: Text(c.field,
                                style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (c.suggestedValue != null)
                                  Text('Suggest: ${c.suggestedValue}'),
                                LocationSuggestionMap(comment: c),
                                if (c.comment != null) Text(c.comment!),
                              ],
                            ),
                            trailing: StatusBadge(
                              label: c.status.name,
                              color: statusColorFor(c.status.name),
                            ),
                          )),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
