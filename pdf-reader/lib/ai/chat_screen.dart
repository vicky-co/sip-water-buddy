import 'dart:async';

import 'package:flutter/material.dart';

import '../library/book.dart';
import '../library/library_store.dart';
import 'api_key.dart';
import 'book_chat.dart';
import 'claude_app.dart';
import 'connect_screen.dart';
import 'floating_window.dart';
import 'voice.dart';

/// A conversation about one book, filling whatever it is put in.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.store,
    required this.book,
    required this.extractPages,
    this.selection,
    this.titleBar,
    this.keys = const ApiKeyStore(),
    this.client,
    this.share = shareWithClaudeApp,
    this.voice = const VoiceInput(),
  });

  final LibraryStore store;
  final Book book;
  final Future<List<String>> Function() extractPages;
  final String? selection; // text selected in the reader, to ask about
  final TitleBar? titleBar; // set when in a floating window
  final ApiKeyStore keys;

  /// Replaces the real client in tests.
  final AiClient Function(AiProvider provider, String key)? client;
  final Future<bool> Function(String text) share;
  final VoiceInput voice;

  @override
  State<ChatScreen> createState() => ChatScreenState();
}

class ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  late final BookFiles _files = BookFiles(widget.store.root, widget.book.id);
  List<ChatTurn> _turns = [];
  List<String>? _pages;
  String? _key;
  bool _wholeBook = false; // chosen afresh, with a warning, each time
  bool _busy = false;
  bool _listening = false;
  String _answer = '';
  String? _error, _usage;
  AiClient? _client;
  StreamSubscription<AiEvent>? _stream;

  Book get book => widget.book;
  AiProvider get _provider => widget.store.aiProvider;
  String get _name => _provider.label;

  AiClient _newClient() =>
      widget.client?.call(_provider, _key!) ?? _provider.client(_key!);

  Future<String?> _readKey() async {
    try {
      return await widget.keys.read(_provider);
    } catch (_) {
      return null; // unreadable storage counts as not connected
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.selection != null) quote(widget.selection!);
    _load();
  }

  /// Starts a question about text selected on the page.
  void quote(String selection) => _input.text = 'About "$selection": ';

  /// Speaks a question into the box, to be checked before sending.
  Future<void> _speak() async {
    if (_listening) return widget.voice.stop();
    final typed = _input.text.trim();
    void show(String heard) {
      if (!mounted) return;
      _input.text = [typed, heard].where((s) => s.isNotEmpty).join(' ');
    }

    setState(() {
      _listening = true;
      _error = null;
    });
    try {
      show(await widget.voice.listen(show));
    } on VoiceException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _listening = false);
  }

  /// A one-tap question: sent at once if connected, else put in the box.
  void _suggest(String question) {
    _input.text = question;
    _send();
  }

  Future<void> _load() async {
    final turns = await _files.history(_provider);
    final key = await _readKey();
    if (!mounted) return;
    setState(() {
      _turns = turns;
      _key = key;
    });
    try {
      final pages = await _files.pages(widget.extractPages);
      if (mounted) setState(() => _pages = pages);
    } catch (_) {
      if (mounted)
        setState(() => _error = 'Could not read this PDF\u2019s text.');
    }
  }

  @override
  void dispose() {
    if (_listening) widget.voice.cancel();
    _stream?.cancel();
    _client?.close();
    _input.dispose();
    super.dispose();
  }

  Iterable<int> get _shared => _wholeBook
      ? Iterable.generate(_pages!.length)
      : {...book.read, book.page};

  ChatRequest _request(List<ChatTurn> history, {bool? whole}) => buildRequest(
    model: widget.store.aiModel,
    pages: _pages!,
    shared: (whole ?? _wholeBook) ? Iterable.generate(_pages!.length) : _shared,
    history: history,
  );

  Future<void> _connect() async {
    final before = widget.store.aiModel;
    final wasWith = _provider;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ConnectScreen(
          store: widget.store,
          keys: widget.keys,
          client: widget.client,
        ),
      ),
    );
    final key = await _readKey();
    final turns = _provider == wasWith
        ? _turns
        : await _files.history(_provider);
    if (!mounted) return;
    setState(() {
      _turns = turns;
      _key = key;
      _error = _usage = null;
      // Another assistant or model means asking again before sharing it all.
      if (widget.store.aiModel != before) _wholeBook = false;
    });
  }

  /// Sharing the whole book costs more, so it is measured and confirmed.
  Future<void> _chooseWholeBook() async {
    final model = widget.store.aiModel;
    int tokens;
    setState(() => _busy = true);
    try {
      tokens = await _newClient().countTokens(
        _request([ChatTurn(true, 'hi')], whole: true),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is AiException ? e.message : 'Could not reach $_name.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final price = model.inputPrice;
    // Only Claude's limit and price are known here. It charges a quarter
    // more than plain input to write its cache.
    final claude = _provider == AiProvider.claude;
    final tooBig = claude && tokens > 900000;
    final dollars = price == null ? null : tokens / 1e6 * price * 1.25;
    final cost = dollars == null
        ? 'Check ${_provider.company}\u2019s pricing for ${model.name}; '
              'long documents can cost more.'
        : 'With ${model.name} the first question costs about '
              '\$${dollars.toStringAsFixed(dollars < 0.1 ? 3 : 2)}, plus the '
              'answer. Follow-ups within 5 minutes reuse the cache and cost '
              'much less.';
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Share the whole PDF?'),
        content: Text(
          tooBig
              ? 'This PDF is about $tokens tokens, more than one request can '
                    'hold.'
              : 'All ${_pages!.length} pages are about $tokens tokens. $cost '
                    'It may also reveal pages you have not read.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          if (!tooBig)
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Share whole PDF'),
            ),
        ],
      ),
    );
    if (sure == true && mounted) setState(() => _wholeBook = true);
  }

  /// Hands the question and pages to the Claude app, after asking what to send.
  Future<void> _sendToClaudeApp() async {
    final all = Iterable<int>.generate(_pages!.length);
    final read = {...book.read, book.page};
    final pages = await showDialog<Iterable<int>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Send to Claude app?'),
        content: const Text(
          'What you typed, your page number and the text of the pages open '
          'in the Claude app, on your own plan, and are kept in its chat '
          'history. Very long text is cut, keeping the pages nearest yours. '
          'The whole PDF may reveal pages you have not read.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, all),
            child: const Text('Send whole PDF'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, read),
            child: Text('Send pages read (${read.length})'),
          ),
        ],
      ),
    );
    if (pages == null || !mounted) return;
    final opened = await widget.share(
      shareText(
        question: _input.text.trim(),
        pages: _pages!,
        shared: pages,
        current: book.page,
      ),
    );
    if (!opened && mounted) {
      setState(
        () => _error =
            'Could not open the Claude app. Check that it '
            'is installed.',
      );
    }
  }

  void _send() {
    final question = _input.text.trim();
    if (question.isEmpty || _busy || _key == null || _pages == null) return;
    final turn = ChatTurn(
      true,
      question,
      sent: '(I am on page ${book.page + 1}.)\n$question',
    );
    final history = [..._turns, turn];
    setState(() {
      _turns = history;
      _busy = true;
      _answer = '';
      _error = _usage = null;
    });
    _input.clear();
    final client = _client = _newClient();
    _stream = client.stream(_request(history)).listen(
      (event) {
        setState(() => _answer += event.text);
        if (event.stopReason != null) _finish(event);
      },
      onError: (Object e) =>
          _fail(e is AiException ? e.message : 'Could not reach $_name.'),
    );
  }

  void _finish(AiEvent last) {
    if (last.stopReason == 'refusal') {
      return _fail('$_name declined to answer that.');
    }
    var text = _answer;
    if (last.stopReason == 'max_tokens') text += '\n\n(cut off: too long)';
    if (text.isEmpty) return _fail('$_name sent no answer. Try again.');
    final u = last.usage!;
    setState(() {
      _turns = [..._turns, ChatTurn(false, text)];
      _answer = '';
      _busy = false;
      _usage = '${u.fresh} new tokens, ${u.cached} from cache';
    });
    _files.save(_provider, _turns);
  }

  /// Puts the unanswered question back in the box.
  void _fail(String message) {
    _stream?.cancel();
    setState(() {
      _input.text = _turns.last.text;
      _turns = _turns.sublist(0, _turns.length - 1);
      _answer = '';
      _busy = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = _pages;
    final noText = pages != null && pages.every((p) => p.trim().isEmpty);
    return Material(
      child: LayoutBuilder(
        builder: (context, box) {
          // With the keyboard up there is only room for the conversation.
          final roomy = box.maxHeight >= 340;
          return Column(
            children: [
              (widget.titleBar ?? _plainBar)(
                Text(
                  _name,
                  style: Theme.of(context).textTheme.labelLarge!
                      .copyWith(color: _muted),
                ),
                [
                  PopupMenuButton<VoidCallback>(
                    tooltip: 'More',
                    icon: const Icon(Icons.more_horiz, size: 16, color: _muted),
                    enabled: !_busy,
                    onSelected: (action) => action(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: _connect,
                        child: const Text('Assistant and key'),
                      ),
                      if (pages != null && _key != null)
                        PopupMenuItem(
                          value: _sendToClaudeApp,
                          child: const Text('Send to Claude app'),
                        ),
                      if (_turns.isNotEmpty)
                        PopupMenuItem(
                          value: _clear,
                          child: const Text('Clear conversation'),
                        ),
                    ],
                  ),
                ],
              ),
              if (noText)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'This PDF has no readable text (it may be a scan), '
                    'so $_name can\u2019t see its pages.',
                  ),
                ),
              Expanded(
                child: ListView(
                  reverse: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  children: [
                    if (_busy)
                      _message(false, _answer.isEmpty ? '\u2026' : _answer),
                    for (final t in _turns.reversed)
                      _message(t.fromUser, t.text),
                    // Openers, only while there is nothing else to read.
                    if (_turns.isEmpty && !_busy && roomy)
                      for (final (label, question) in const [
                        (
                          'Quiz me',
                          'Ask me one question at a time to check I '
                              'understood what I have read.',
                        ),
                        ('Summarise', 'Summarise what I have read so far.'),
                        ('Explain this page', 'Explain the page I am on.'),
                      ])
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            style: _quiet(context).copyWith(
                              padding: const WidgetStatePropertyAll(
                                EdgeInsets.zero,
                              ),
                              minimumSize: const WidgetStatePropertyAll(
                                Size(0, 32),
                              ),
                            ),
                            onPressed: pages == null
                                ? null
                                : () => _suggest(question),
                            child: Text(label),
                          ),
                        ),
                  ],
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: roomy ? 4 : 2,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) {
                    if (!_listening) _send();
                  },
                  style: Theme.of(context).textTheme.bodyMedium,
                  decoration: InputDecoration(
                    hintText: _listening ? 'Listening\u2026' : 'Ask anything',
                    filled: true,
                    fillColor: const Color(0x08000000),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    isDense: true,
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _barButton(
                          _listening ? 'Stop listening' : 'Speak',
                          _listening ? Icons.stop : Icons.mic_none_outlined,
                          _busy ? null : _speak,
                        ),
                        _barButton(
                          _busy ? 'Stop' : 'Send',
                          _busy
                              ? Icons.stop_circle_outlined
                              : Icons.arrow_upward,
                          _busy
                              ? (_stream == null
                                    ? null
                                    : () {
                                        _client?.close();
                                        _fail('Stopped.');
                                      })
                              : (pages == null || _key == null || _listening
                                    ? null
                                    : _send),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_key == null) ...[
                      TextButton(
                        style: _quiet(context),
                        onPressed: _connect,
                        child: Text('Connect $_name'),
                      ),
                      TextButton(
                        style: _quiet(context),
                        onPressed: pages == null ? null : _sendToClaudeApp,
                        child: const Text('Send to Claude app'),
                      ),
                    ] else if (pages != null && !noText)
                      _scope(context),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  static const _muted = Color(0x8A000000);

  ButtonStyle _quiet(BuildContext context) => TextButton.styleFrom(
    foregroundColor: _muted,
    textStyle: Theme.of(context).textTheme.bodySmall,
    visualDensity: VisualDensity.compact,
  );

  void _clear() {
    setState(() {
      _turns = [];
      _usage = null;
    });
    _files.save(_provider, _turns);
  }

  /// What is shared, as one line that opens the choice.
  Widget _scope(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall!
        .copyWith(color: _muted);
    return PopupMenuButton<bool>(
      tooltip: _usage ?? 'What is shared',
      enabled: !_busy,
      onSelected: (whole) {
        if (!whole) {
          setState(() => _wholeBook = false);
        } else if (!_wholeBook) {
          _chooseWholeBook();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: false,
          child: Text('Pages I\u2019ve read (${_readCount()})'),
        ),
        const PopupMenuItem(value: true, child: Text('Whole PDF')),
      ],
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Text(
          '${_wholeBook ? 'Sharing the whole PDF' : 'Sharing pages read (${_readCount()})'} \u25be',
          style: style,
        ),
      ),
    );
  }

  Widget _plainBar(Widget title, List<Widget> actions) => Padding(
    padding: const EdgeInsets.only(left: 16),
    child: Row(
      children: [
        Expanded(child: title),
        ...actions,
      ],
    ),
  );

  Widget _barButton(String tooltip, IconData icon, VoidCallback? onPressed) =>
      IconButton(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        iconSize: 18,
        icon: Icon(icon),
        onPressed: onPressed,
      );

  int _readCount() => {...book.read, book.page}.length;

  /// Questions sit in a faint bubble; answers are plain text.
  Widget _message(bool fromUser, String text) {
    final body = SelectableText(
      text,
      style: Theme.of(context).textTheme.bodyMedium!.copyWith(height: 1.45),
    );
    return Align(
      alignment: fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: fromUser
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
            : EdgeInsets.zero,
        constraints: const BoxConstraints(maxWidth: 520),
        decoration: fromUser
            ? BoxDecoration(
                color: const Color(0x0A000000),
                borderRadius: BorderRadius.circular(16),
              )
            : null,
        child: body,
      ),
    );
  }
}
