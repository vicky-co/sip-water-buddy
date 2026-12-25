import 'package:flutter/material.dart';

import '../library/library_store.dart';
import 'api_key.dart';
import 'ai_client.dart';

/// Picks the assistant and model, and connects or disconnects its key. Pops
/// true once a key is in place.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({
    super.key,
    required this.store,
    this.keys = const ApiKeyStore(),
    this.client,
  });

  final LibraryStore store;
  final ApiKeyStore keys;

  /// Replaces the real client in tests.
  final AiClient Function(AiProvider provider, String key)? client;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _key = TextEditingController();
  bool _connected = false, _busy = false;
  String? _error;

  AiProvider get _provider => widget.store.aiProvider;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final provider = _provider;
    String? key;
    try {
      key = await widget.keys.read(provider);
    } catch (_) {}
    if (mounted && provider == _provider) {
      setState(() => _connected = key != null);
    }
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _choose(AiProvider provider) async {
    _key.clear();
    final saved = widget.store.setAiProvider(provider);
    setState(() {
      _connected = false;
      _error = null;
    });
    await _check();
    await saved;
  }

  Future<void> _connect() async {
    final key = _key.text.trim();
    if (key.isEmpty) return;
    final provider = _provider;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Counting tokens generates no answer, and still proves the key works.
      final client = widget.client?.call(provider, key) ?? provider.client(key);
      await client.countTokens(
        ChatRequest(
          model: widget.store.aiModel,
          system: const ['Reading assistant.'],
          turns: [ChatTurn(true, 'hi')],
        ),
      );
      await widget.keys.write(provider, key);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is AiException
            ? e.message
            : 'Could not reach ${provider.label}.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    return Scaffold(
      appBar: AppBar(title: const Text('Connect an assistant')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<AiProvider>(
            segments: [
              for (final p in AiProvider.values)
                ButtonSegment(value: p, label: Text(p.label)),
            ],
            selected: {provider},
            onSelectionChanged: _busy ? null : (s) => _choose(s.first),
          ),
          const SizedBox(height: 16),
          Text(
            'Paste ${provider.keyHelp} Usage is billed to that account.\n\n'
            'When you ask a question, only your question, this assistant\u2019s '
            'conversation, the text of the pages you share and your page '
            'number are sent, and only to ${provider.company}. The key stays '
            'in this phone\u2019s encrypted storage.',
          ),
          const SizedBox(height: 16),
          if (_connected) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.check_circle, color: Colors.green),
              title: Text('${provider.label} is connected'),
            ),
            OutlinedButton(
              onPressed: () async {
                await widget.keys.delete(provider);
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
                labelText: 'API key',
                errorText: _error,
                errorMaxLines: 4,
              ),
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
              child: Column(
                children: [
                  for (final m in widget.store.aiProvider.models)
                    RadioListTile(
                      value: m.id,
                      title: Text(m.name),
                      subtitle: Text(
                        m.inputPrice == null
                            ? m.note
                            : '${m.note} \u00b7 \$${m.inputPrice} per million '
                                  'input tokens',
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
