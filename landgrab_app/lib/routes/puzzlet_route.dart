import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:landgrab/widgets/scroll_insets.dart';
import 'package:flutter/services.dart';
import 'package:landgrab/api/landgrab_api.dart';
import 'package:landgrab/l10n/player_strings.dart';
import 'package:landgrab/models/pole.dart';
import 'package:landgrab/routes/barcode_scanner_route.dart';
import 'package:landgrab/routes/nfc_scanner_route.dart';
import 'package:landgrab/widgets/landgrab_app_bar.dart';
import 'package:landgrab/widgets/accent_colors.dart';
import 'package:landgrab/widgets/accessibility_tags_view.dart';
import 'package:landgrab/widgets/region_context_card.dart';
import 'package:landgrab/widgets/team_style.dart';
import 'package:landgrab/widgets/warning_banner.dart';

class PuzzletRoute extends StatefulWidget {
  final LandgrabApi api;
  final Pole pole;
  final Puzzlet puzzlet;

  /// Other teams currently racing this same pole (from the scan
  /// payload). Shown as a heads-up so the solver knows it's contested.
  final int contendingTeams;

  /// The socket's team-puzzlets-changed stream (team ids) and our team id.
  /// When an event for [teamId] arrives and this puzzlet is no longer in the
  /// team's active set, it was resolved out from under us — a supervisor
  /// withdrew it, or a rival captured it — so we return to the map. Null in
  /// contexts without a live socket (e.g. tests).
  final Stream<String>? teamPuzzletsChanged;
  final String? teamId;

  /// When the game ends (the endgame window's close). Once it passes,
  /// relics can be viewed but no longer captured — the screen opens
  /// with the answer entry disabled and the game-over message shown,
  /// rather than waiting for a submit to bounce off the server. Null
  /// when no endgame is configured (the game never ends).
  final DateTime? gameEndsAt;

  const PuzzletRoute({
    super.key,
    required this.api,
    required this.pole,
    required this.puzzlet,
    this.contendingTeams = 0,
    this.teamPuzzletsChanged,
    this.teamId,
    this.gameEndsAt,
  });

  @override
  State<PuzzletRoute> createState() => _PuzzletRouteState();
}

class _PuzzletRouteState extends State<PuzzletRoute> {
  // How long the capture celebration plays before we auto-pop back to
  // the map, where the territory-capture animation takes over.
  static const _celebrationDuration = Duration(milliseconds: 1600);

  final _answerController = TextEditingController();
  bool _celebrating = false;
  // A liberation's celebration: white flood + RETURNED stamp instead of
  // the team colour + CLAIMED (the ground belongs to no one now).
  bool _liberationCelebration = false;
  double _stampAngle = 0;
  // The capturing team's colour index, so the celebration floods in the
  // team's own colour (matching the map's territory). Null falls back to green.
  int? _floodColorIndex;
  bool _busy = false;
  int? _attemptsRemaining;
  AttemptOutcome? _outcome;
  late List<String> _previousWrongAnswers;

  StreamSubscription<String>? _resolutionSub;
  // Set once we've committed to leaving (our own capture, or a resolution
  // pop) so the two paths never fire twice.
  bool _leaving = false;
  // Set when OUR OWN submit ended this puzzlet for us (a lockout after the
  // last wrong guess). That frees the slot server-side, which broadcasts
  // team_puzzlets_changed — and without this the broadcast handler would
  // misread our lockout as the puzzlet being pulled out from under us and
  // flash "no longer available" over the real "out of guesses" message.
  bool _selfResolved = false;
  // True from the moment we fire a submit until its response is handled. The
  // server broadcasts team_puzzlets_changed *during* the attempt (before our
  // HTTP response returns), so this must be set BEFORE the network call —
  // otherwise that broadcast beats _selfResolved and flashes "no longer
  // available". While submitting, the submit response owns the messaging.
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _attemptsRemaining = widget.puzzlet.attemptsRemaining;
    _previousWrongAnswers = List.of(widget.puzzlet.previousWrongAnswers);
    _resolutionSub = widget.teamPuzzletsChanged?.listen(_onTeamPuzzletsChanged);
    // If the game is already over, open in the terminal game-over state
    // (answer entry disabled, message shown) instead of letting a doomed
    // submit reach the server first.
    final endsAt = widget.gameEndsAt;
    if (endsAt != null && !DateTime.now().isBefore(endsAt)) {
      _outcome = const AttemptGameOver();
    }
  }

  /// Live reaction to the team's active puzzlets changing on the server. If
  /// this puzzlet is no longer ours to work, it was pulled out from under us
  /// (supervisor withdrawal or a rival capture) — tell them and go back to
  /// the map, where they can pick up the next one.
  Future<void> _onTeamPuzzletsChanged(String teamId) async {
    // Skip when the change is ours: while a submit is in flight (_submitting)
    // or after it locked us out (_selfResolved). Our own lockout frees the
    // slot and fires this same broadcast — that's not the puzzlet being pulled
    // out from under us, and the submit response owns the messaging.
    if (_leaving || _submitting || _selfResolved || teamId != widget.teamId) {
      return;
    }
    final List<ScanResult> active;
    try {
      active = await widget.api.listActivePuzzlets();
    } catch (_) {
      return; // transient — leave the screen up
    }
    if (!mounted || _leaving) return;
    final stillMine =
        active.any((s) => s.activePuzzlet?.id == widget.puzzlet.id);
    if (stillMine) return;

    _leaving = true;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(PuzzletStrings.noLongerAvailable)),
    );
    // Return to the map even if the player pushed the barcode / NFC answer
    // scanner on top of us. A single pop would only dismiss that scanner and
    // strand them on this now-defunct puzzlet (the multi-device case: a
    // teammate resolved it while this device was mid-scan). Pop anything above
    // this route first, then pop the puzzlet itself.
    final navigator = Navigator.of(context);
    final myRoute = ModalRoute.of(context);
    if (myRoute != null && myRoute.isCurrent == false) {
      navigator.popUntil((route) => route == myRoute);
    }
    navigator.maybePop(false);
  }

  /// Correct answer: no text — celebrate with the team-colour flood +
  /// CLAIMED stamp, then pop back (with `true` so the scanner can
  /// tell the map which pole to animate). maybePop rather than pop so
  /// a bare test harness with a single route doesn't underflow the
  /// navigator. A liberation celebrates the same way but with no team
  /// colour (the ground belongs to no one now) and its own stamp.
  void _celebrateAndPop(int? colorIndex, {bool liberated = false}) {
    _leaving = true;
    final random = math.Random();
    setState(() {
      _liberationCelebration = liberated;
      _floodColorIndex = colorIndex;
      // A varying tilt so each capture's stamp lands a little
      // differently — always at least slightly askew, like a real
      // hand-stamp. ±(5°–13°).
      _stampAngle = (random.nextBool() ? 1 : -1) *
          (5 + random.nextDouble() * 8) *
          math.pi /
          180;
      _celebrating = true;
    });
    Future.delayed(_celebrationDuration, () {
      if (mounted) Navigator.of(context).maybePop(true);
    });
  }

  Future<void> _submit({String? override}) async {
    final raw = override ?? _answerController.text;
    final isStrict = widget.puzzlet.answerType == 'strict_text' ||
        widget.puzzlet.answerType == 'barcode' ||
        widget.puzzlet.answerType == 'nfc';
    final answer = isStrict ? raw : raw.trim();
    if (answer.isEmpty) return;

    // _submitting set BEFORE the await: the server's team_puzzlets_changed
    // broadcast can arrive before this call's response, and while a submit is
    // in flight its own response — not the broadcast — decides what to show.
    setState(() {
      _busy = true;
      _submitting = true;
    });

    // submitAnswer maps every failure it understands (and, as of the
    // AttemptFailed catch-all, every one it doesn't) to an outcome
    // rather than throwing — but guard with try/finally anyway so no
    // future exception can strand the screen with _busy stuck true.
    try {
      final outcome = await widget.api.submitAnswer(widget.puzzlet.id, answer);

      if (!mounted) return;
      setState(() {
        _outcome = outcome;
        if (outcome is AttemptIncorrect) {
          _attemptsRemaining = outcome.attemptsRemaining;
          _previousWrongAnswers = List.of(outcome.previousWrongAnswers);
          _answerController.clear();
          // The last wrong guess locks us out and frees our slot server-side.
          if (outcome.attemptsRemaining <= 0) _selfResolved = true;
        } else if (outcome is AttemptLockedOut) {
          _attemptsRemaining = 0;
          _selfResolved = true;
        }
      });
      if (outcome is AttemptCorrect) _celebrateAndPop(outcome.captureColorIndex);
      if (outcome is AttemptLiberated) _celebrateAndPop(null, liberated: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _outcome = AttemptFailed(e.toString()));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _submitting = false;
        });
      }
    }
  }

  String? _outcomeText() {
    final o = _outcome;
    return switch (o) {
      // AttemptCorrect/AttemptLiberated deliberately render no text —
      // the stamp plus the return-to-map territory animation carry the
      // success feedback.
      AttemptCorrect() => null,
      AttemptLiberated() => null,
      // A wrong guess with no attempts left IS the lockout — say so, rather
      // than the weaker "Incorrect. 0 attempt(s) left."
      AttemptIncorrect() when o.attemptsRemaining <= 0 => PuzzletStrings.lockedOut,
      AttemptIncorrect() => PuzzletStrings.incorrect(o.attemptsRemaining),
      AttemptLockedOut() => PuzzletStrings.lockedOut,
      AttemptAlreadyCaptured() => PuzzletStrings.alreadyCapturedByOther,
      AttemptAlreadyLiberated() => PuzzletStrings.alreadyLiberated,
      AttemptWithdrawn() => PuzzletStrings.withdrawn,
      AttemptAlreadyOwner() => PuzzletStrings.alreadyOwner,
      AttemptGameOver() => PuzzletStrings.gameOver,
      AttemptFailed() => o.message,
      _ => null,
    };
  }

  Color? _outcomeColor() => switch (_outcome) {
        // Exhausted attempts reads as a terminal (red) state, like a lockout.
        AttemptIncorrect(:final attemptsRemaining) when attemptsRemaining <= 0 =>
          Colors.red.shade700,
        AttemptIncorrect() => Colors.orange.shade700,
        AttemptLockedOut() ||
        AttemptAlreadyCaptured() ||
        AttemptAlreadyLiberated() ||
        AttemptWithdrawn() ||
        AttemptAlreadyOwner() ||
        AttemptGameOver() ||
        AttemptFailed() =>
          Colors.red.shade700,
        _ => null,
      };

  Future<void> _scanForBarcodeAnswer() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const BarcodeScannerRoute(
            title: PuzzletStrings.scanBarcodeAnswerTitle),
      ),
    );
    if (scanned == null || scanned.isEmpty || !mounted) return;
    _answerController.text = scanned;
    await _submit(override: scanned);
  }

  Future<void> _scanForNfcAnswer() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) =>
            const NfcScannerRoute(title: PuzzletStrings.scanNfcAnswerTitle),
      ),
    );
    if (scanned == null || scanned.isEmpty || !mounted) return;
    _answerController.text = scanned;
    await _submit(override: scanned);
  }

  @override
  void dispose() {
    _resolutionSub?.cancel();
    _answerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disabled = _outcome is AttemptCorrect ||
        _outcome is AttemptLiberated ||
        _outcome is AttemptLockedOut ||
        _outcome is AttemptAlreadyCaptured ||
        _outcome is AttemptAlreadyLiberated ||
        _outcome is AttemptAlreadyOwner ||
        _outcome is AttemptGameOver ||
        (_attemptsRemaining ?? 0) <= 0;

    final outcomeText = _outcomeText();

    // The celebration overlay sits ABOVE the Scaffold (not in its
    // body) so the flood truly covers the whole screen, app bar
    // included — inside the body it could only ever reach the body's
    // bounds, which also tracked the scroll content's height.
    return Stack(children: [
      Scaffold(
        appBar: LandgrabAppBar(
          title:
              '${PuzzletStrings.titlePrefix}  ${widget.pole.name}',
        ),
        body: SingleChildScrollView(
          padding: scrollInsets(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.puzzlet.warning != null &&
                  widget.puzzlet.warning!.trim().isNotEmpty) ...[
                WarningBanner(text: widget.puzzlet.warning!),
                const SizedBox(height: 16),
              ],
              if (widget.contendingTeams > 0) ...[
                _ContendedBanner(count: widget.contendingTeams),
                const SizedBox(height: 16),
              ],
              if (widget.puzzlet.region != null) ...[
                RegionContextCard(
                  breadcrumb: widget.puzzlet.region!.breadcrumb,
                  stanzas: widget.puzzlet.region!.stanzas,
                  tags: widget.puzzlet.region!.tags,
                ),
                const SizedBox(height: 16),
              ],
              // This relic's own accessibility tags/notes (distinct from its
              // region's). Plain chips — no author-facing (i) explanation.
              if (widget.puzzlet.hasAccessibilityInfo) ...[
                AccessibilityTagsView(
                  tags: widget.puzzlet.accessibilityTags,
                  notes: widget.puzzlet.accessibilityNotes,
                  title: PuzzletStrings.accessibilityTitle,
                  explainable: false,
                ),
                const SizedBox(height: 16),
              ],
              Text(
                PuzzletStrings.findRelicHeader,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.puzzlet.instructions,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Text(PuzzletStrings.attemptsRemaining(_attemptsRemaining ?? 0)),
              if (_previousWrongAnswers.isNotEmpty) ...[
                const SizedBox(height: 16),
                _PreviousWrongAnswers(answers: _previousWrongAnswers),
              ],
              const SizedBox(height: 24),
              if (widget.puzzlet.answerType == 'barcode') ...[
                FilledButton.icon(
                  onPressed: (_busy || disabled) ? null : _scanForBarcodeAnswer,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text(PuzzletStrings.scanBarcodeAnswerButton),
                ),
                const SizedBox(height: 12),
                Text(
                  PuzzletStrings.scanBarcodeAnswerHelp,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
              ] else if (widget.puzzlet.answerType == 'nfc') ...[
                FilledButton.icon(
                  onPressed: (_busy || disabled) ? null : _scanForNfcAnswer,
                  icon: const Icon(Icons.contactless),
                  label: const Text(PuzzletStrings.scanNfcAnswerButton),
                ),
                const SizedBox(height: 12),
                Text(
                  PuzzletStrings.scanNfcAnswerHelp,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
              ],
              TextField(
                controller: _answerController,
                enabled: !disabled,
                // Puzzlet answers are often oddly-spelled clues, codes,
                // or single words — OS autocorrect / suggestions /
                // autofill would fight the player and can silently
                // mangle a correct answer. Turn them all off.
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [],
                decoration: InputDecoration(
                  labelText: widget.puzzlet.answerType == 'strict_text'
                      ? PuzzletStrings.answerLabelExact
                      : PuzzletStrings.answerLabel,
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => disabled ? null : _submit(),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: (_busy || disabled) ? null : _submit,
                child: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text(PuzzletStrings.submitButton),
              ),
              if (outcomeText != null) ...[
                const SizedBox(height: 24),
                Text(outcomeText,
                    style: TextStyle(color: _outcomeColor(), fontSize: 16)),
              ],
            ],
          ),
        ),
      ),
      // Capture celebration: a team-colour flood sweeps out from
      // the centre (previewing the territory animation the map is
      // about to replay) and a CLAIMED stamp slams down at a
      // per-capture angle. Later in the Stack, so painted above the
      // entire Scaffold.
      if (_celebrating)
        Positioned.fill(
          child: _CaptureCelebration(
            // The capturing team's own colour — the same colour the map
            // floods their territory with. Green only as a fallback when the
            // server didn't supply an index (older build). A liberation
            // floods white: no team colour, the ground belongs to no one.
            floodColor: _liberationCelebration
                ? Colors.white
                : _floodColorIndex != null
                    ? TeamStyle.forIndex(_floodColorIndex!).color
                    : Colors.green,
            stampText: _liberationCelebration
                ? PuzzletStrings.liberatedStamp
                : PuzzletStrings.capturedStamp,
            stampAngle: _stampAngle,
          ),
        ),
    ]);
  }
}

/// Flood + stamp + haptic, timed within the puzzlet route's
/// celebration window: flood grows over the first ~450 ms, the stamp
/// slams in just behind it with a heavy haptic as it lands.
class _CaptureCelebration extends StatefulWidget {
  final Color floodColor;
  final String stampText;
  final double stampAngle;

  const _CaptureCelebration({
    required this.floodColor,
    required this.stampText,
    required this.stampAngle,
  });

  @override
  State<_CaptureCelebration> createState() => _CaptureCelebrationState();
}

class _CaptureCelebrationState extends State<_CaptureCelebration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  late final Animation<double> _flood = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.0, 0.65, curve: Curves.easeOutCubic),
  );

  // easeOutBack overshoots slightly — the stamp lands with a thud
  // rather than settling gently.
  late final Animation<double> _stamp = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.35, 0.8, curve: Curves.easeOutBack),
  );

  bool _thudded = false;

  @override
  void initState() {
    super.initState();
    _controller.forward();
    _controller.addListener(() {
      // One heavy haptic at the moment the stamp visually lands.
      if (!_thudded && _controller.value >= 0.7) {
        _thudded = true;
        HapticFeedback.heavyImpact();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // Stamp ink flips to stay legible on any team colour: white on darker
  // floods, near-black on the lighter ones (e.g. sand/yellow).
  Color get _stampInk =>
      ThemeData.estimateBrightnessForColor(widget.floodColor) == Brightness.dark
          ? Colors.white
          : Colors.black87;

  @override
  Widget build(BuildContext context) {
    // The overlay sits outside the Scaffold, so nothing above it
    // provides a Material — without this, the stamp text gets
    // Flutter's Material-less fallback style (yellow underline).
    return Material(
      type: MaterialType.transparency,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Stack(
              fit: StackFit.expand,
              children: [
                // Radial flood from the centre — diagonal half-extent
                // guarantees full coverage at progress 1.
                CustomPaint(
                  painter: _FloodPainter(
                    color: widget.floodColor.withValues(alpha: 0.92),
                    progress: _flood.value,
                  ),
                ),
                Center(
                  child: Transform.rotate(
                    angle: widget.stampAngle,
                    child: Transform.scale(
                      // Slams from oversized down onto the page.
                      scale: 2.4 - 1.4 * _stamp.value,
                      child: Opacity(
                        opacity: _stamp.value.clamp(0.0, 1.0),
                        child: Container(
                          // Tight, even margin so the border reads like an
                          // inked stamp hugging the word (tuned on-device).
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            border: Border.all(color: _stampInk, width: 5),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            widget.stampText,
                            // Anton, matching the site wordmark — it's
                            // single-weight, so no fontWeight needed.
                            style: const TextStyle(
                              fontFamily: 'Anton',
                              fontSize: 44,
                              letterSpacing: 1,
                              // Pull the line box below the font's natural
                              // leading and centre it, so the border sits snug
                              // against the caps top and bottom rather than
                              // floating. (Anton is all-caps here, no
                              // descenders, so a sub-1.0 height won't clip.)
                              height: 0.92,
                              leadingDistribution: TextLeadingDistribution.even,
                            ).copyWith(color: _stampInk),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _FloodPainter extends CustomPainter {
  final Color color;
  final double progress;

  _FloodPainter({required this.color, required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    // The disc's full radius overshoots the screen (it's the
    // diagonal half-extent), so clip to our own bounds — otherwise
    // the overdraw beyond the edges becomes visible the moment the
    // pop transition moves the page.
    canvas.clipRect(Offset.zero & size);
    final centre = Offset(size.width / 2, size.height / 2);
    final maxRadius =
        math.sqrt(size.width * size.width + size.height * size.height) / 2;
    canvas.drawCircle(centre, maxRadius * progress, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_FloodPainter old) =>
      old.progress != progress || old.color != color;
}

class _PreviousWrongAnswers extends StatelessWidget {
  final List<String> answers;
  const _PreviousWrongAnswers({required this.answers});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.5),
        border:
            Border.all(color: theme.colorScheme.error.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            PuzzletStrings.previouslyTried,
            style: theme.textTheme.labelLarge
                ?.copyWith(color: theme.colorScheme.onErrorContainer),
          ),
          const SizedBox(height: 6),
          ...answers.map(
            (a) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  const Icon(Icons.close, size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      a,
                      style: const TextStyle(
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}


/// Heads-up that other teams are racing this pole. Neutral (not
/// alarm) styling — it's information, not a warning.
class _ContendedBanner extends StatelessWidget {
  final int count;
  const _ContendedBanner({required this.count});

  @override
  Widget build(BuildContext context) {
    // Brightness-aware blue, so it reads on both light and dark chrome.
    final c = AccentColors.of(context, Colors.blue);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.fill,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.groups_outlined, color: c.ink, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              PuzzletStrings.contendingTeams(count),
              style: TextStyle(color: c.ink),
            ),
          ),
        ],
      ),
    );
  }
}
