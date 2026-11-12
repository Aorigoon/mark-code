/// Engine state machine — kaam hamesha is tartib me hota hai:
///
/// idle -> plan -> execute -> verify -> done
///                    ^          |
///                    |____ fix _|  (verify fail ho to wapas execute)
///
/// Koi bhi phase skip nahi hota: bina plan ke execute nahi, bina verify
/// ke done nahi. Yehi "strict engine" ka ek hissa hai — tartib code me
/// likhi hai, model ki marzi par nahi.
library;

import 'dart:async';

enum EnginePhase { idle, plan, execute, verify, done, blocked, error }

class PhaseController {
  EnginePhase _phase = EnginePhase.idle;
  final List<EnginePhase> _history = [];
  final _events = StreamController<EnginePhase>.broadcast();

  EnginePhase get phase => _phase;
  List<EnginePhase> get history => List.unmodifiable(_history);
  Stream<EnginePhase> get onPhase => _events.stream;

  static const _allowed = <EnginePhase, Set<EnginePhase>>{
    EnginePhase.idle: {EnginePhase.plan},
    EnginePhase.plan: {
      EnginePhase.execute,
      EnginePhase.blocked,
      EnginePhase.error,
    },
    EnginePhase.execute: {
      EnginePhase.verify,
      EnginePhase.blocked,
      EnginePhase.error,
    },
    EnginePhase.verify: {
      EnginePhase.execute, // fix karke dobara
      EnginePhase.done,
      EnginePhase.error,
    },
    EnginePhase.blocked: {
      EnginePhase.plan,
      EnginePhase.execute,
      EnginePhase.idle,
    },
    EnginePhase.error: {EnginePhase.idle, EnginePhase.plan},
    EnginePhase.done: {EnginePhase.idle, EnginePhase.plan},
  };

  bool canTransitionTo(EnginePhase next) =>
      _allowed[_phase]?.contains(next) ?? false;

  /// Ghalat transition par throw karta hai — chup-chaap skip nahi karta.
  void transitionTo(EnginePhase next, {String? reason}) {
    if (!canTransitionTo(next)) {
      throw StateError(
        'Phase $_phase se $next nahi ja sakta'
        '${reason != null ? ' ($reason)' : ''}. '
        'Allowed: ${_allowed[_phase]?.join(', ')}',
      );
    }
    _history.add(_phase);
    _phase = next;
    _events.add(next);
  }

  void reset() {
    _history.clear();
    _phase = EnginePhase.idle;
    _events.add(_phase);
  }

  void dispose() => _events.close();
}
