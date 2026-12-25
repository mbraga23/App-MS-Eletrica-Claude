import 'package:flutter/material.dart';
import '../data/models.dart';
import '../ui/tech.dart';
import 'api.dart';
import 'sync.dart';

String cloudStatusText(CloudSync c) => switch (c.status) {
  CloudStatus.signedOut =>
    c.message ?? 'Salvo só neste aparelho. Entre na conta em Ajustes.',
  CloudStatus.waiting => 'Salvo aqui. Vou sincronizar em instantes.',
  CloudStatus.syncing => 'Sincronizando...',
  CloudStatus.synced => 'Tudo salvo aqui e na nuvem.',
  CloudStatus.offline =>
    'Sem conexão com a nuvem. Está salvo aqui e vai quando ela voltar.',
  CloudStatus.failed =>
    'Salvo aqui, mas a nuvem falhou: ${c.message ?? 'erro desconhecido.'}',
};

/// Entrar na conta e acompanhar a sincronização, na tela Ajustes.
class CloudPanel extends StatefulWidget {
  const CloudPanel({super.key, required this.cloud});
  final CloudSync cloud;
  @override
  State<CloudPanel> createState() => _CloudPanelState();
}

class _CloudPanelState extends State<CloudPanel> {
  CloudSync get cloud => widget.cloud;
  late final _email = TextEditingController(text: cloud.email);
  final _password = TextEditingController();
  bool _busy = false, _hidden = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Preencha o e-mail e a senha.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await cloud.signIn(_email.text, _password.text);
      _password.clear();
    } on CloudOffline {
      error = 'Sem conexão com a nuvem. Confira a internet.';
    } on CloudFailure catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Não consegui entrar. Tente de novo.';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Future<void> _signOut() async {
    final ok = await confirm(
      context,
      title: 'Sair da conta?',
      message:
          'Os dados continuam neste aparelho, mas param de sincronizar até você entrar de novo.',
      action: 'Sair',
      destructive: false,
    );
    if (ok) await cloud.signOut();
  }

  List<Widget> _form() => [
    const Text(
      'Entre para ver os mesmos clientes, orçamentos e conferências no celular e no PC. Sem internet, o app continua funcionando.',
      style: TextStyle(color: muted, height: 1.4),
    ),
    const SizedBox(height: 12),
    if (cloud.message != null) Notice(cloud.message!),
    AutofillGroup(
      child: FieldGrid(
        children: [
          TextField(
            key: const ValueKey('cloud-email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username],
            autocorrect: false,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'E-mail'),
          ),
          TextField(
            key: const ValueKey('cloud-password'),
            controller: _password,
            obscureText: _hidden,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => _busy ? null : _signIn(),
            decoration: InputDecoration(
              labelText: 'Senha',
              suffixIcon: IconButton(
                tooltip: _hidden ? 'Mostrar senha' : 'Esconder senha',
                onPressed: () => setState(() => _hidden = !_hidden),
                icon: Icon(
                  _hidden
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    if (_error != null) ...[
      const SizedBox(height: 8),
      Notice(_error!, color: danger),
    ],
    const SizedBox(height: 12),
    FilledButton.icon(
      key: const ValueKey('cloud-sign-in'),
      onPressed: _busy ? null : _signIn,
      icon: const Icon(Icons.login),
      label: Text(_busy ? 'Entrando...' : 'Entrar'),
    ),
  ];

  List<Widget> _account() {
    final last = cloud.lastSync;
    final repeated = cloud.data.repeatedNumbers;
    String two(int n) => '$n'.padLeft(2, '0');
    return [
      ValueRow('Conta', cloud.email),
      ValueRow(
        'Última sincronização',
        last == null
            ? 'Ainda não'
            : '${datePt(last)}, ${two(last.hour)}:${two(last.minute)}',
      ),
      const SizedBox(height: 6),
      Text(
        cloudStatusText(cloud),
        key: const ValueKey('cloud-status'),
        style: const TextStyle(color: muted, height: 1.4),
      ),
      for (final n in cloud.notices) Notice(n),
      if (cloud.notices.isNotEmpty)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: cloud.clearNotices,
            child: const Text('Já conferi'),
          ),
        ),
      if (repeated.isNotEmpty)
        Notice(
          'Número usado em mais de um orçamento: ${repeated.join(', ')}. Acontece quando os dois aparelhos criam orçamentos sem internet.',
        ),
      const SizedBox(height: 12),
      FieldGrid(
        children: [
          FilledButton.icon(
            key: const ValueKey('cloud-sync'),
            onPressed: cloud.status == CloudStatus.syncing
                ? null
                : () => cloud.sync(force: true),
            icon: const Icon(Icons.sync),
            label: const Text('Sincronizar agora'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('cloud-sign-out'),
            onPressed: _signOut,
            icon: const Icon(Icons.logout),
            label: const Text('Sair da conta'),
          ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: cloud,
    builder: (context, _) => TechPanel(
      title: 'Nuvem',
      icon: Icons.cloud_outlined,
      children: cloud.signedIn ? _account() : _form(),
    ),
  );
}
