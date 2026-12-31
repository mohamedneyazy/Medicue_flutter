import 'package:flutter/foundation.dart';

import '../api/medicue_api.dart';
import '../models/models.dart';

/// One question with its answer, or with what went wrong.
class ChatTurn {
  final String question;
  ChatAnswer? answer;
  Object? error;

  ChatTurn(this.question);

  bool get isWaiting => answer == null && error == null;
}

/// The conversation with the MediCue assistant. It lives in memory only: never
/// saved on the phone, and gone when the person signs out or closes the app.
class ChatConversation extends ChangeNotifier {
  final MediCueApi _api;
  ChatConversation(this._api);

  final List<ChatTurn> turns = [];

  bool get isWaiting => turns.any((t) => t.isWaiting);

  Future<void> ask(String question) async {
    final text = question.trim();
    if (text.isEmpty || isWaiting) return;
    final turn = ChatTurn(text);
    turns.add(turn);
    await _answer(turn);
  }

  /// Asks the question of a failed [turn] again.
  Future<void> retry(ChatTurn turn) async {
    if (turn.error == null || isWaiting || !turns.contains(turn)) return;
    turn.error = null;
    await _answer(turn);
  }

  Future<void> _answer(ChatTurn turn) async {
    notifyListeners();
    try {
      final answer = await _api.askAssistant(turn.question);
      if (!turns.contains(turn)) return; // signed out or cleared while waiting
      turn.answer = answer;
    } catch (e) {
      if (!turns.contains(turn)) return;
      turn.error = e;
    }
    notifyListeners();
  }

  void clear() {
    if (turns.isEmpty) return;
    turns.clear();
    notifyListeners();
  }
}
