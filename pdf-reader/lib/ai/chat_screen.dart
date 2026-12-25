import 'dart:async';

import 'package:flutter/material.dart';

import '../library/book.dart';
import '../library/library_store.dart';
import 'api_key.dart';
import 'book_chat.dart';
import 'claude_app.dart';
import 'connect_screen.dart';

/// A conversation about one book.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.store,
    required this.book,
    required this.extractPages,
    this.selection,
    this.keys = const ApiKeyStore(),
    this.client,
    this.share = shareWithClaudeApp,
  });

  final LibraryStore store;
  final Book book;
  final Future<List<String>> Function() extractPages;
  final String? selection; // text selected in the reader, to ask about
  final ApiKeyStore keys;
  /// Replaces the real client in tests.
  final AiClient Function(AiProvider provider, String key)? client;
  final Future<bool> Function(String text) share;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  late final BookFiles _files =
      BookFiles(widget.store.root, widget.book.id);
  List<ChatTurn> _turns = [];
  List<String>? _pages;
  String? _key;
  bool _wholeBook = false; // chosen afresh, with a warning, each time
  bool _busy = false;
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
    if (widget.selection != null) {
      _input.text = 'About "${widget.selection}": ';
    }
    _load();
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
      if (mounted) setState(() => _error = 'Could not read this PDF\u2019s text.');
    }
  }

  @override
  void dispose() {
    _stream?.cancel();
    _client?.close();
    _input.dispose();
    super.dispose();
  }

  Iterable<int> get _shared => _wholeBook
      ? Iterable.generate(_pages!.length)
      : {...book.read, book.page};

  ChatRequest _request(List<ChatTurn> history, {bool? whole}) =>
      buildRequest(
        model: widget.store.aiModel,
        pages: _pages!,
        shared: (whole ?? _wholeBook)
            ? Iterable.generate(_pages!.length)
            : _shared,
        history: history,
      );

  Future<void> _connect() async {
    final before = widget.store.aiModel;
    final wasWith = _provider;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ConnectScreen(
          store: widget.store, keys: widget.keys, client: widget.client),
    ));
    final key = await _readKey();
    final turns =
        _provider == wasWith ? _turns : await _files.history(_provider);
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
      tokens = await _newClient()
          .countTokens(_request([ChatTurn(true, 'hi')], whole: true));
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
        content: Text(tooBig
            ? 'This PDF is about $tokens tokens, more than one request can '
                'hold.'
            : 'All ${_pages!.length} pages are about $tokens tokens. $cost '
                'It may also reveal pages you have not read.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          if (!tooBig)
            TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Share whole PDF')),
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
            'The whole PDF may reveal pages you have not read.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, all),
              child: const Text('Send whole PDF')),
          TextButton(
              onPressed: () => Navigator.pop(context, read),
              child: Text('Send pages read (${read.length})')),
        ],
      ),
    );
    if (pages == null || !mounted) return;
    final opened = await widget.share(shareText(
      question: _input.text.trim(),
      pages: _pages!,
      shared: pages,
      current: book.page,
    ));
    if (!opened && mounted) {
      setState(() => _error = 'Could not open the Claude app. Check that it '
          'is installed.');
    }
  }

  void _send() {
    final question = _input.text.trim();
    if (question.isEmpty || _busy || _key == null || _pages == null) return;
    final turn = ChatTurn(true, question,
        sent: '(I am on page ${book.page + 1}.)\n$question');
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
      onError: (Object e) => _fail(
          e is AiException ? e.message : 'Could not reach $_name.'),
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
    return Scaffold(
      appBar: AppBar(
        title: Text('Ask $_name'),
        actions: [
          if (_turns.isNotEmpty && !_busy)
            IconButton(
              tooltip: 'Clear conversation',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () {
                setState(() => _turns = []);
                _files.save(_provider, _turns);
              },
            ),
          IconButton(
            tooltip: 'Connection and model',
            icon: const Icon(Icons.settings_outlined),
            onPressed: _busy ? null : _connect,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          if (pages != null && !noText)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(spacing: 8, children: [
                ChoiceChip(
                  label: Text('Pages I\u2019ve read (${_readCount()})'),
                  selected: !_wholeBook,
                  onSelected: (_) => setState(() => _wholeBook = false),
                ),
                ChoiceChip(
                  label: const Text('Whole PDF'),
                  selected: _wholeBook,
                  onSelected: _key == null || _busy || _wholeBook
                      ? null
                      : (_) => _chooseWholeBook(),
                ),
              ]),
            ),
          if (noText)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text('This PDF has no readable text (it may be a scan), '
                  'so $_name can\u2019t see its pages.'),
            ),
          Expanded(
            child: ListView(
              reverse: true,
              padding: const EdgeInsets.all(12),
              children: [
                if (_busy)
                  _bubble(false, _answer.isEmpty ? 'Thinking\u2026' : _answer),
                for (final t in _turns.reversed) _bubble(t.fromUser, t.text),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (_usage != null)
            Text(_usage!, style: Theme.of(context).textTheme.bodySmall),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  decoration: const InputDecoration(
                      hintText: 'Ask anything', border: OutlineInputBorder()),
                ),
              ),
              IconButton(
                tooltip: _busy ? 'Stop' : 'Send',
                icon: Icon(_busy ? Icons.stop_circle_outlined : Icons.send),
                onPressed: _busy
                    ? (_stream == null
                        ? null
                        : () {
                            _client?.close();
                            _fail('Stopped.');
                          })
                    : (pages == null || _key == null ? null : _send),
              ),
            ]),
          ),
          Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
            if (_key == null)
              FilledButton(onPressed: _connect, child: Text('Connect $_name')),
            TextButton.icon(
              icon: const Icon(Icons.open_in_new),
              label: const Text('Send to Claude app'),
              onPressed: pages == null || _busy ? null : _sendToClaudeApp,
            ),
          ]),
        ]),
      ),
    );
  }

  int _readCount() => {...book.read, book.page}.length;

  Widget _bubble(bool fromUser, String text) {
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(maxWidth: 520),
        decoration: BoxDecoration(
          color: fromUser
              ? colors.primaryContainer
              : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: SelectableText(text),
      ),
    );
  }
}
