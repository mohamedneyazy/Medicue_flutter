import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show Bidi;

import '../api/api_client.dart';
import '../api/medicue_api.dart';
import '../l10n/tr.dart';
import '../models/models.dart';
import '../services/app_session.dart';
import '../services/chat.dart';
import '../services/open_link.dart';
import '../widgets/animations.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';

/// Questions to start with. They are sent as shown, in the app's language.
const suggestedQuestions = [
  (Icons.schedule_rounded, 'When is my next dose?'),
  (Icons.check_circle_outline_rounded, 'What did I take today?'),
  (Icons.history_rounded, 'Did I miss any dose?'),
  (Icons.inventory_2_outlined, 'How many pills are left?'),
  (Icons.medication_outlined, 'What are my medicines?'),
];

/// The ambulance in Egypt, always one tap away: the assistant can't recognise every
/// emergency. The same number as EMERGENCY_NUMBER on the server.
const emergencyNumber = '123';

/// Why there is no answer, in words for the user.
String chatErrorText(Object error) {
  if (error is ApiException) {
    if (error.statusCode == 429) {
      return tr('You asked many questions in a short time. Wait a minute, then try again.');
    }
    if (error.statusCode == 503) {
      return tr('The assistant isn\'t available right now. Your doses and reminders still work. '
          'Try again later.');
    }
    if (error.code == 'NETWORK_ERROR') {
      return tr('No connection to MediCue. Check your internet, then try again.');
    }
  }
  return errorText(error);
}

/// "Ask MediCue": a patient asks the assistant about their doses and medicines.
/// The conversation is in [AppSession.chat]: in memory only.
class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final ChatConversation chat = session.chat;
  final TextEditingController input = TextEditingController();
  final GlobalKey lastTurn = GlobalKey();

  /// Characters as the server counts them.
  int get length => input.text.trim().runes.length;
  bool get tooLong => length > MediCueApi.maxQuestionLength;

  @override
  void initState() {
    super.initState();
    chat.addListener(_changed);
    input.addListener(_typed);
    if (chat.turns.isNotEmpty) _showLastTurn();
  }

  @override
  void dispose() {
    chat.removeListener(_changed);
    input.dispose();
    super.dispose();
  }

  void _typed() => setState(() {});

  void _changed() {
    setState(() {});
    _showLastTurn();
  }

  /// Puts the newest question at the top, so a long answer is read from its start.
  void _showLastTurn() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final turn = lastTurn.currentContext;
        if (turn == null || !turn.mounted) return;
        Scrollable.ensureVisible(turn, duration: const Duration(milliseconds: 300));
      });

  void send(String question) {
    if (question.trim().isEmpty || chat.isWaiting) return;
    FocusScope.of(context).unfocus();
    chat.ask(question);
  }

  void sendTyped() {
    if (length == 0 || tooLong || chat.isWaiting) return;
    final question = input.text;
    input.clear();
    send(question);
  }

  /// Opens the dialler with the number in it. The user presses call, not the app.
  Future<void> openDialler(String number) async {
    if (await openOutside(Uri(scheme: 'tel', path: number)) || !mounted) return;
    showError(
      context,
      ApiException(0, 'NO_DIALLER', tr('Couldn\'t open the phone app. Call {number} yourself.', {'number': number})),
    );
  }

  Future<void> openSource(Uri link) async {
    if (await openOutside(link) || !mounted) return;
    showError(context, ApiException(0, 'NO_BROWSER', tr('Couldn\'t open this page.')));
  }

  // -------------------------------------------------------------- building

  Widget _buildNotice() => Container(
        width: double.infinity,
        color: AppColors.lightBlue,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.info_outline_rounded, size: 20, color: AppColors.dark),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr('This is not a doctor. Ask your doctor or pharmacist before you change '
                    'anything in your treatment.'),
                style: const TextStyle(fontSize: 13, height: 1.35, color: AppColors.dark),
              ),
            ),
          ],
        ),
      );

  Widget _buildStart() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('What would you like to know?'),
            style:
                const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.dark),
          ),
          const SizedBox(height: 6),
          Text(
            tr('Ask about your doses or a medicine, or tap a question.'),
            style: const TextStyle(color: AppColors.textGrey, height: 1.35),
          ),
          const SizedBox(height: 16),
          for (final (icon, question) in suggestedQuestions)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Pressable(
                onTap: () => send(tr(question)),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 54),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Icon(icon, color: AppColors.primary, size: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          tr(question),
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.dark),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );

  Widget _buildTurn(ChatTurn turn, {Key? key}) {
    final Widget reply;
    if (turn.isWaiting) {
      reply = _ReplyCard(
        child: Row(
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tr('Looking for the answer… This can take a few seconds.'),
                style: const TextStyle(color: AppColors.dark, height: 1.35),
              ),
            ),
          ],
        ),
      );
    } else if (turn.error != null) {
      reply = _buildError(turn);
    } else {
      reply = _buildAnswer(turn.answer!);
    }
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Container(
            margin: const EdgeInsetsDirectional.only(start: 40, top: 4, bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: const BoxDecoration(
              color: AppColors.dark,
              borderRadius: BorderRadiusDirectional.only(
                topStart: Radius.circular(18),
                topEnd: Radius.circular(18),
                bottomStart: Radius.circular(18),
                bottomEnd: Radius.circular(4),
              ),
            ),
            child: _Words(turn.question, color: Colors.white),
          ),
        ),
        Semantics(liveRegion: true, container: true, child: reply),
        const SizedBox(height: 14),
      ],
    );
  }

  Widget _buildError(ChatTurn turn) => _ReplyCard(
        colors: CameraColors.warning,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.cloud_off_outlined, size: 22, color: CameraColors.warning.$2),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    chatErrorText(turn.error!),
                    style: const TextStyle(color: AppColors.dark, height: 1.4),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: chat.isWaiting ? null : () => chat.retry(turn),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
                backgroundColor: Colors.white,
              ),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(tr('Try again')),
            ),
          ],
        ),
      );

  Widget _buildAnswer(ChatAnswer answer) {
    final emergency = answer.kind == ChatKind.emergency;
    final refusal = answer.kind == ChatKind.refusal;
    final number = answer.emergencyNumber;
    return _ReplyCard(
      key: Key('chat-answer-${answer.kind}'),
      colors: emergency
          ? CameraColors.danger
          : refusal
              ? (AppColors.lightBlue, AppColors.primary)
              : null,
      strong: emergency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (emergency)
            _heading(Icons.emergency_outlined, tr('This may be an emergency'),
                CameraColors.danger.$2),
          if (refusal)
            _heading(Icons.medical_services_outlined, tr('Ask your doctor or pharmacist'),
                AppColors.dark),
          _Words(
            answer.text,
            color: AppColors.dark,
            size: emergency ? 16 : 15,
            language: answer.language,
          ),
          if (emergency && number != null) ...[
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => openDialler(number),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                minimumSize: const Size.fromHeight(58),
                textStyle: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              icon: const Icon(Icons.call_rounded, size: 24),
              label: Text(tr('Call {number}', {'number': number})),
            ),
            const SizedBox(height: 6),
            Text(
              tr('Opens the phone app with the number. Then press call.'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: AppColors.dark),
            ),
          ],
          if (answer.sources.isNotEmpty) ...[
            const Divider(height: 24),
            Text(
              tr('Where this comes from'),
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textGrey),
            ),
            for (final source in answer.sources) _buildSource(source),
          ],
        ],
      ),
    );
  }

  Widget _heading(IconData icon, String text, Color color) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
            ),
          ],
        ),
      );

  Widget _buildSource(ChatSource source) {
    final link = source.link;
    final row = Row(
      children: [
        Icon(link == null ? Icons.menu_book_outlined : Icons.open_in_new_rounded,
            size: 18, color: link == null ? AppColors.textGrey : const Color(0xFF007A8A)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            source.title,
            textDirection:
                Bidi.detectRtlDirectionality(source.title) ? TextDirection.rtl : TextDirection.ltr,
            textAlign: Directionality.of(context) == TextDirection.rtl
                ? TextAlign.right
                : TextAlign.left,
            style: TextStyle(
              fontSize: 14,
              color: link == null ? AppColors.dark : const Color(0xFF007A8A),
              decoration: link == null ? null : TextDecoration.underline,
            ),
          ),
        ),
      ],
    );
    if (link == null) return Padding(padding: const EdgeInsets.only(top: 8), child: row);
    return Semantics(
      link: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => openSource(link),
        child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: row),
      ),
    );
  }

  /// Always in view and calm, so the red card of an emergency answer still stands out.
  Widget _buildEmergencyLine() => OutlinedButton.icon(
        onPressed: () => openDialler(emergencyNumber),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        ),
        icon: const Icon(Icons.phone_outlined, size: 20, color: AppColors.primary),
        // One line, also with large text: it takes room from the conversation.
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            tr('In an emergency call {number}', {'number': emergencyNumber}),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      );

  /// The message field with the emergency line above it, or beside it when [wide].
  /// [low]: hardly any height, so one line of text and only a short counter.
  Widget _buildInput({required bool low, required bool wide}) {
    const max = MediCueApi.maxQuestionLength;
    final canSend = length > 0 && !tooLong && !chat.isWaiting;
    final counter = tooLong
        ? tr('{n} of {max} characters. Please make your question shorter.',
            {'n': length, 'max': max})
        : tr('{n} of {max} characters', {'n': length, 'max': max});
    final counterColor = tooLong ? CameraColors.danger.$2 : AppColors.textGrey;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!wide) ...[
            SizedBox(width: double.infinity, child: _buildEmergencyLine()),
            const SizedBox(height: 8),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (wide) ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 250),
                  child: _buildEmergencyLine(),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: TextField(
                  controller: input,
                  minLines: 1,
                  maxLines: low ? 1 : 3,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.send,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (_) => sendTyped(),
                  decoration: InputDecoration(
                    hintText: tr('Write your question'),
                    fillColor: AppColors.background,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (low && length > max - 100)
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  child: FittedBox(
                    child: Text(
                      '$length/$max',
                      textDirection: TextDirection.ltr,
                      semanticsLabel: counter,
                      style: TextStyle(fontSize: 13, color: counterColor),
                    ),
                  ),
                ),
              IconButton.filled(
                tooltip: tr('Send'),
                onPressed: canSend ? sendTyped : null,
                style: IconButton.styleFrom(
                  minimumSize: const Size(52, 52),
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.send_rounded, size: 24),
              ),
            ],
          ),
          // Only near the limit. The text is never cut without telling the user.
          if (!low && length > max - 100)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(counter, style: TextStyle(fontSize: 12.5, color: counterColor)),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final turns = chat.turns;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(tr('Ask MediCue')),
        actions: [
          if (turns.isNotEmpty)
            IconButton(
              tooltip: tr('Clear the conversation'),
              onPressed: chat.clear,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Hardly any room, as with the keyboard open on a phone held sideways:
            // the notice scrolls with the conversation, so the input still fits.
            final low =
                constraints.maxHeight < MediaQuery.textScalerOf(context).scale(1) * 270 + 56;
            return Column(
              children: [
                if (!low) _buildNotice(),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        if (low) _buildNotice(),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: turns.isEmpty
                              ? _buildStart()
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    for (final turn in turns)
                                      _buildTurn(turn, key: turn == turns.last ? lastTurn : null),
                                  ],
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                _buildInput(low: low, wide: constraints.maxWidth >= 520),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Text in the direction of its own language: an Arabic question in an English
/// app still reads from the right. Without a [language] it is guessed from the
/// words, which fails for an Arabic list of medicines with Latin names.
class _Words extends StatelessWidget {
  final String text;
  final Color color;
  final double size;
  final String? language;
  const _Words(this.text, {required this.color, this.size = 15, this.language});

  @override
  Widget build(BuildContext context) {
    final direction = switch (language) {
      'ar' => TextDirection.rtl,
      'en' => TextDirection.ltr,
      _ => Bidi.detectRtlDirectionality(text) ? TextDirection.rtl : TextDirection.ltr,
    };
    final style = TextStyle(color: color, fontSize: size, height: 1.45);
    // Each line of an answer is one dose or one medicine: keep them apart when they wrap.
    final lines = text.split('\n');
    return SelectionArea(
      child: Directionality(
        textDirection: direction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, line) in lines.indexed)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
                child: line.startsWith('• ')
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('• ', style: style),
                          Expanded(child: Text(_inOrder(line.substring(2), direction), style: style)),
                        ],
                      )
                    : Text(line, style: style),
              ),
          ],
        ),
      ),
    );
  }

  /// In English, an Arabic medicine name would also turn round the times after it: "20:00 ,08:00".
  static String _inOrder(String item, TextDirection direction) => direction == TextDirection.rtl
      ? item
      : item.replaceAllMapped(RegExp('([\u0600-\u06FF]): '), (m) => '${m[1]}:\u200E ');
}

/// The white (or coloured) card of an answer.
class _ReplyCard extends StatelessWidget {
  final Widget child;
  final (Color, Color)? colors;

  /// A thick border, for an emergency.
  final bool strong;
  const _ReplyCard({super.key, required this.child, this.colors, this.strong = false});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors?.$1 ?? Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: colors == null
                ? AppColors.border
                : strong
                    ? colors!.$2
                    : colors!.$2.withValues(alpha: 0.35),
            width: strong ? 2 : 1,
          ),
        ),
        child: Material(type: MaterialType.transparency, child: child),
      );
}
