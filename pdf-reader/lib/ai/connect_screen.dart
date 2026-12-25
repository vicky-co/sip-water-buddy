import 'package:flutter/material.dart';

import '../library/library_store.dart';
import 'api_key.dart';
import 'claude_client.dart';

/// Connects or disconnects Claude, and picks the model. Pops true once a key
/// is in place.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({
    super.key,
    required this.store,
    this.keys = const ApiKeyStore(),
    this.client = ClaudeClient.new,
  });

  final LibraryStore store;
  final ApiKeyStore keys;
  final ClaudeClient Function(String key) client;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _key = TextEditingController();
  bool _connected = false, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.keys.read().then((k) {
      if (mounted) setState(() => _connected = k != null);
    });
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final key = _key.text.trim();
    if (key.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Counting tokens costs nothing and proves the key works.
      await widget.client(key).countTokens({
        'model': widget.store.aiModel.id,
        'messages': [
          {'role': 'user', 'content': 'hi'}
        ],
      });
      await widget.keys.write(key);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is AiException ? e.message : 'Could not reach Claude.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Connect Claude')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text(
            'Paste a Claude API key from platform.claude.com (API keys). '
            'Usage is billed to that account. A claude.ai Pro or Max '
            'subscription does not include API access.\n\n'
            'When you ask a question, your question and the pages you share '
            'are sent to Anthropic. The key stays in this phone\u2019s '
            'encrypted storage.'),
        const SizedBox(height: 16),
        if (_connected) ...[
          const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.check_circle, color: Colors.green),
              title: Text('Claude is connected')),
          OutlinedButton(
            onPressed: () async {
              await widget.keys.delete();
              if (mounted) setState(() => _connected = false);
            },
            child: const Text('Disconnect and delete the key'),
          ),
        ] else ...[
          TextField(
            controller: _key,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
                labelText: 'API key', errorText: _error, errorMaxLines: 4),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _connect,
            child: Text(_busy ? 'Checking\u2026' : 'Connect'),
          ),
        ],
        const SizedBox(height: 24),
        const Text('Model'),
        ListenableBuilder(
          listenable: widget.store,
          builder: (context, _) => RadioGroup<String>(
            groupValue: widget.store.aiModel.id,
            onChanged: (id) => widget.store.setAiModel(id!),
            child: Column(children: [
              for (final m in aiModels)
                RadioListTile(
                  value: m.id,
                  title: Text(m.name),
                  subtitle: Text(
                      '${m.note} \u00b7 \$${m.inputPrice} per million '
                      'input tokens'),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
