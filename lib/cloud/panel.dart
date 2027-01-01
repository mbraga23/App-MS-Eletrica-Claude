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
    // No site o navegador é limpo: tenta mandar antes o que falta.
    if (cloud.site) await cloud.sync(force: true);
    final lose = cloud.site && cloud.pending;
    if (!mounted) return;
    final ok = await confirm(
      context,
      title: 'Sair da conta?',
      message: lose
          ? 'Ainda há mudanças que não chegaram à nuvem. Se sair agora, elas se perdem. Confira a internet e sincronize antes.'
          : cloud.site
          ? 'Este navegador fica limpo. Clientes, itens, orçamentos e conferências continuam na nuvem. O dimensionamento e o quadro abertos não vão para lá: gere o PDF antes, se precisar deles.'
          : 'Os dados continuam neste aparelho, mas param de sincronizar até você entrar de novo.',
      action: lose ? 'Sair e perder as mudanças' : 'Sair',
      destructive: lose,
    );
    if (ok) await cloud.signOut();
  }

  List<Widget> _form() => [
    Text(
      cloud.site
          ? 'Entre com a mesma conta do celular. Em computador que não é seu, saia da conta ao terminar.'
          : 'Entre para ver os mesmos clientes, orçamentos e conferências no celular e no PC. Sem internet, o app continua funcionando.',
      style: const TextStyle(color: muted, height: 1.4),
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
      title: cloud.site && !cloud.signedIn ? 'Entrar' : 'Nuvem',
      icon: Icons.cloud_outlined,
      children: cloud.signedIn ? _account() : _form(),
    ),
  );
}

/// Porta do site: só a entrada, sem nenhum dado, até a conta abrir.
class SiteGate extends StatefulWidget {
  const SiteGate({super.key, required this.cloud});
  final CloudSync cloud;
  @override
  State<SiteGate> createState() => _SiteGateState();
}

class _SiteGateState extends State<SiteGate> {
  CloudSync get cloud => widget.cloud;

  @override
  void initState() {
    super.initState();
    // Já tinha entrado, mas os dados ainda não chegaram a este navegador.
    if (cloud.signedIn) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => cloud.sync(force: true),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: navy,
    body: CustomPaint(
      painter: const CircuitPainter(opacity: .38),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Image.asset(
                    'assets/ms-logo.webp',
                    height: 190,
                    semanticLabel: 'MS Elétrica & Tech',
                  ),
                  ListenableBuilder(
                    listenable: cloud,
                    builder: (context, _) =>
                        cloud.signedIn ? _loading() : CloudPanel(cloud: cloud),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _loading() {
    final busy = {
      CloudStatus.waiting,
      CloudStatus.syncing,
    }.contains(cloud.status);
    return TechPanel(
      title: busy ? 'Trazendo seus dados' : 'Não consegui trazer seus dados',
      icon: Icons.cloud_download_outlined,
      children: [
        if (busy)
          const LinearProgressIndicator()
        else ...[
          Text(
            cloud.status == CloudStatus.offline
                ? 'Sem conexão com a nuvem. Confira a internet.'
                : cloud.message ?? 'Tente de novo.',
            style: const TextStyle(color: muted, height: 1.4),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('gate-retry'),
            onPressed: () => cloud.sync(force: true),
            icon: const Icon(Icons.refresh),
            label: const Text('Tentar de novo'),
          ),
          TextButton(
            onPressed: cloud.signOut,
            child: const Text('Sair da conta'),
          ),
        ],
      ],
    );
  }
}
