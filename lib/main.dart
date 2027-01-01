import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'qdc/models.dart';
import 'qdc/editor.dart';
import 'catalog.dart' show qdcCatalog, cablePart, catalogPart;
export 'catalog.dart' show qdcCatalog;
import 'budget/models.dart';
import 'budget/items_page.dart';
import 'budget/page.dart';
import 'client/page.dart';
import 'cloud/api.dart';
import 'cloud/panel.dart';
import 'cloud/sync.dart';
import 'data/app_data.dart';
import 'data/store.dart';
import 'guide/page.dart';
import 'norm/tables.dart';
import 'settings/page.dart';
import 'ui/tech.dart';
import 'wallbox/page.dart';

enum LoadType { lighting, outlet, specific, tue, equipment }

String loadTypeLabel(LoadType type) {
  switch (type) {
    case LoadType.lighting:
      return 'Iluminação';
    case LoadType.outlet:
      return 'Tomadas (TUG)';
    case LoadType.specific:
      return 'Carga específica';
    case LoadType.tue:
      return 'TUE (carga específica)';
    case LoadType.equipment:
      return 'Equipamento';
  }
}

class LoadItem {
  const LoadItem({
    required this.type,
    required this.name,
    required this.quantity,
    required this.power,
    required this.voltage,
    required this.length,
    required this.powerFactor,
    this.groupingCircuits = 1,
    this.applyGrouping = true,
  });
  final LoadType type;
  final String name;
  final int quantity;
  final double power;
  final int voltage;
  final double length;

  /// Power factor entered as a decimal (0.95 = 95%).
  final double powerFactor;

  /// Number of circuits sharing the relevant conduit/section.
  final int groupingCircuits;

  /// False means the user identified this section as an exclusive conduit.
  final bool applyGrouping;

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'name': name,
    'quantity': quantity,
    'power': power,
    'voltage': voltage,
    'length': length,
    'powerFactor': powerFactor,
    'grouping': groupingCircuits,
    'applyGrouping': applyGrouping,
  };

  /// Devolve null se o registro salvo não puder ser usado com segurança.
  static LoadItem? fromJson(Map<String, dynamic> m) {
    double n(String k) => m[k] is num ? (m[k] as num).toDouble() : -1;
    final type = LoadType.values.asNameMap()[m['type']];
    final grouping = n('grouping').round();
    if (type == null ||
        n('quantity') < 1 ||
        n('power') <= 0 ||
        n('voltage') <= 0 ||
        n('length') < 0 ||
        n('powerFactor') <= 0 ||
        n('powerFactor') > 1) {
      return null;
    }
    return LoadItem(
      type: type,
      name: '${m['name']}',
      quantity: n('quantity').round(),
      power: n('power'),
      voltage: n('voltage').round(),
      length: n('length'),
      powerFactor: n('powerFactor'),
      groupingCircuits: groupingOptions.contains(grouping) ? grouping : 1,
      applyGrouping: m['applyGrouping'] != false,
    );
  }
}

class ConductorChoice {
  const ConductorChoice(this.section, this.capacity);
  final double section;

  /// Iz in amperes for the selected reference method and conductor count.
  final double capacity;
}

class ProtectionChoice {
  const ProtectionChoice({
    required this.conductor,
    required this.breaker,
    required this.valid,
  });
  final ConductorChoice conductor;
  final int breaker;
  final bool valid;
}

class CircuitResult {
  const CircuitResult({
    required this.load,
    required this.index,
    required this.totalPower,
    required this.current,
    required this.designCurrent,
    required this.conductor,
    required this.breaker,
    required this.poles,
    required this.phase,
    required this.needsDr,
    required this.breakerCurve,
    required this.groupingFactor,
    required this.temperatureFactor,
    required this.fictitiousCurrent,
    required this.voltageDropPercent,
    required this.voltageDropVolts,
    required this.conductorAdequate,
    required this.voltageDropAdequate,
    required this.highVoltageRecommendation,
    required this.kitchenServiceWarning,
    required this.protectionValid,
    required this.tugSplitRecommendation,
    this.raisedByVoltageDrop = false,
  });

  /// A seção subiu por causa da queda de tensão, e não da corrente.
  final bool raisedByVoltageDrop;
  final LoadItem load;
  final int index;
  final double totalPower;
  final double current;
  final double designCurrent;
  final ConductorChoice conductor;
  final int breaker;
  final int poles;
  final String phase;
  final bool needsDr;
  final String breakerCurve;
  final double groupingFactor, temperatureFactor, fictitiousCurrent;
  final double? voltageDropPercent, voltageDropVolts;
  final bool conductorAdequate, voltageDropAdequate;
  final bool highVoltageRecommendation, kitchenServiceWarning;
  final bool protectionValid, tugSplitRecommendation;
}

class Calculation {
  const Calculation(
    this.circuits,
    this.phaseLoads, {
    required this.demandFactor,
    required this.feederCurrent,
    required this.feederConductor,
    required this.feederBreaker,
    required this.feederVoltageDropPercent,
    required this.feederVoltageDropVolts,
  });
  final List<CircuitResult> circuits;
  final Map<int, double> phaseLoads;
  final double demandFactor, feederCurrent;

  /// Null quando nenhum cabo e disjuntor da lista atendem.
  final ConductorChoice? feederConductor;
  final int? feederBreaker;
  final double? feederVoltageDropPercent, feederVoltageDropVolts;
}

String normalizeElectricalName(String value) => value
    .toLowerCase()
    .replaceAll('á', 'a')
    .replaceAll('à', 'a')
    .replaceAll('ã', 'a')
    .replaceAll('â', 'a')
    .replaceAll('é', 'e')
    .replaceAll('ê', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ô', 'o')
    .replaceAll('õ', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ç', 'c');

/// "5.500" é 5500 W: ponto seguido de três dígitos separa milhar.
double? parseFiniteElectricalNumber(String value) => parsePt(value);

/// All percentage fields in the UI use 1 = 1%, 95 = 95%, 100 = 100%.
double? parseElectricalPercentage(String value) {
  final number = parseFiniteElectricalNumber(value);
  return number != null && number >= 1 && number <= 100 ? number / 100 : null;
}

bool isInductiveElectricalLoad(String name) {
  final normalized = normalizeElectricalName(name);
  return normalized.contains('motor') ||
      normalized.contains('bomba') ||
      normalized.contains('compressor') ||
      normalized.contains('ar-condicionado') ||
      normalized.contains('geladeira') ||
      normalized.contains('freezer') ||
      normalized.contains('maquina') ||
      normalized.contains('micro-ondas') ||
      normalized.contains('microondas') ||
      normalized.contains('transformador') ||
      normalized.contains('driver') ||
      normalized.contains('fonte');
}

/// NBR 5410 table 36, reference method B1, copper/PVC 70 °C, two loaded
/// conductors. The values are Iz before applying Fg and Ft.
const nbr5410B1PvcTwoLoaded = <ConductorChoice>[
  ConductorChoice(1.5, 17.5),
  ConductorChoice(2.5, 24),
  ConductorChoice(4, 32),
  ConductorChoice(6, 41),
  ConductorChoice(10, 57),
  ConductorChoice(16, 76),
  ConductorChoice(25, 101),
  ConductorChoice(35, 125),
  ConductorChoice(50, 151),
  ConductorChoice(70, 192),
  ConductorChoice(95, 232),
];

/// Alimentador geral, com eletroduto próprio (Fg = 1). Duas fases com neutro e
/// trifásico contam três condutores carregados (NBR 5410, tabela 46).
(ConductorChoice, int)? selectFeeder(
  double current, {
  required int phases,
  double temperatureFactor = 1,
}) {
  if (!current.isFinite || current <= 0) return null;
  for (final section in cableSections.where((s) => s >= 2.5)) {
    final capacity = cableCapacity(
      section: section,
      insulation: Insulation.pvc,
      method: InstallMethod.b1,
      threeLoaded: phases > 1,
    )!;
    final breaker = pickCommercialElectricalBreaker(
      current,
      capacity * temperatureFactor,
      minimum: 16,
    );
    if (breaker != null) return (ConductorChoice(section, capacity), breaker);
  }
  return null;
}

List<ConductorChoice> electricalConductorChoices(LoadType type) =>
    type == LoadType.lighting
    ? nbr5410B1PvcTwoLoaded
    : nbr5410B1PvcTwoLoaded.skip(1).toList();

double minimumElectricalSection(LoadType type) =>
    type == LoadType.lighting ? 1.5 : 2.5;

int minimumElectricalBreaker(LoadType type) => switch (type) {
  LoadType.lighting => 10,
  LoadType.outlet => 16,
  _ => 6,
};

const commercialElectricalBreakers = [
  6,
  10,
  16,
  20,
  25,
  32,
  40,
  50,
  63,
  80,
  100,
  125,
  160,
  200,
  250,
];

int nextCommercialElectricalBreakerAbove(double current) =>
    commercialElectricalBreakers.firstWhere(
      (value) => value > current + .001,
      orElse: () => commercialElectricalBreakers.last,
    );

int? pickCommercialElectricalBreaker(
  double current,
  double correctedCapacity, {
  required int minimum,
  bool nextAboveCurrent = false,
}) {
  if (!current.isFinite ||
      current < 0 ||
      !correctedCapacity.isFinite ||
      correctedCapacity <= 0) {
    return null;
  }
  final lowerBound = nextAboveCurrent
      ? math.max(minimum, nextCommercialElectricalBreakerAbove(current))
      : math.max(minimum, current);
  for (final breaker in commercialElectricalBreakers) {
    if (breaker >= lowerBound &&
        breaker >= current &&
        breaker <= correctedCapacity) {
      return breaker;
    }
  }
  return null;
}

ProtectionChoice selectProtectionFor(
  LoadItem load,
  double designCurrent,
  double groupingFactor, {
  double temperatureFactor = 1.0,
}) {
  if (!designCurrent.isFinite ||
      designCurrent < 0 ||
      !groupingFactor.isFinite ||
      groupingFactor <= 0 ||
      groupingFactor > 1 ||
      !temperatureFactor.isFinite ||
      temperatureFactor <= 0 ||
      !(groupingFactor * temperatureFactor).isFinite) {
    return ProtectionChoice(
      conductor: electricalConductorChoices(load.type).first,
      breaker: 0,
      valid: false,
    );
  }
  final minimumSection = minimumElectricalSection(load.type);
  final minimumBreaker = minimumElectricalBreaker(load.type);
  final dedicatedResistive =
      (load.type == LoadType.specific || load.type == LoadType.tue) &&
      !isInductiveElectricalLoad(load.name);
  final fictitiousCurrent =
      designCurrent / (groupingFactor * temperatureFactor);
  for (final conductor in electricalConductorChoices(load.type)) {
    if (conductor.section < minimumSection) continue;
    final correctedCapacity =
        conductor.capacity * groupingFactor * temperatureFactor;
    final breaker = pickCommercialElectricalBreaker(
      designCurrent,
      correctedCapacity,
      minimum: minimumBreaker,
      nextAboveCurrent: dedicatedResistive,
    );
    if (breaker != null &&
        designCurrent <= breaker &&
        breaker <= correctedCapacity &&
        fictitiousCurrent <= conductor.capacity) {
      return ProtectionChoice(
        conductor: conductor,
        breaker: breaker,
        valid: true,
      );
    }
  }
  final fallback = electricalConductorChoices(load.type).last;
  return ProtectionChoice(conductor: fallback, breaker: 0, valid: false);
}

class SymptomGuide {
  const SymptomGuide({
    required this.icon,
    required this.title,
    required this.hint,
    required this.description,
    required this.causes,
    required this.checks,
    required this.nextStep,
  });
  final IconData icon;
  final String title;
  final String hint;
  final String description;
  final List<String> causes;
  final List<String> checks;
  final String nextStep;
}

const symptomGuides = <SymptomGuide>[
  SymptomGuide(
    icon: Icons.power_off_rounded,
    title: 'Sem energia',
    hint: 'A instalação inteira está desligada.',
    description:
        'Comece pela origem: fornecimento, medição e disjuntor geral. Só avance para o quadro interno depois de confirmar que há tensão na entrada.',
    causes: [
      'Falta de fornecimento',
      'Disjuntor geral desligado',
      'Conexão solta ou aquecida',
    ],
    checks: [
      'Verifique se os vizinhos também estão sem energia.',
      'Observe o disjuntor geral sem tocar em partes expostas.',
      'Confirme a tensão apenas com instrumento adequado.',
    ],
    nextStep:
        'Se houver cheiro de queimado, aquecimento ou ruído, desligue a alimentação e chame um profissional.',
  ),
  SymptomGuide(
    icon: Icons.cable_rounded,
    title: 'Tomada sem tensão',
    hint: 'Uma tomada ou um cômodo não funciona.',
    description:
        'Isole o circuito afetado e compare com outras tomadas. O defeito pode estar no disjuntor, em uma conexão de passagem ou no próprio ponto.',
    causes: [
      'Disjuntor do circuito desligado',
      'Emenda ou borne frouxo',
      'Tomada danificada',
    ],
    checks: [
      'Teste outro equipamento conhecido como bom.',
      'Confira se o DR desarmou.',
      'Não abra tomadas energizadas.',
    ],
    nextStep:
        'Persistindo o defeito, identifique o circuito no quadro e faça a inspeção com a instalação desenergizada.',
  ),
  SymptomGuide(
    icon: Icons.flash_on_rounded,
    title: 'Disjuntor desarma',
    hint: 'O circuito cai ao ligar uma carga.',
    description:
        'O desarme pode ser proteção normal contra sobrecarga ou curto-circuito. Não aumente o disjuntor sem verificar o cabo e a causa.',
    causes: [
      'Sobrecarga',
      'Curto-circuito',
      'Disjuntor com defeito',
      'Cabo subdimensionado',
    ],
    checks: [
      'Desligue as cargas e religue uma por vez.',
      'Observe se o desarme é imediato ou após aquecimento.',
      'Procure sinais de tomada ou plugue aquecido.',
    ],
    nextStep:
        'Se desarmar mesmo sem carga, mantenha desligado e solicite diagnóstico profissional.',
  ),
  SymptomGuide(
    icon: Icons.warning_amber_rounded,
    title: 'Choque ou fuga',
    hint: 'Há choque, fuga ou DR desarmando.',
    description:
        'Choque elétrico não é comportamento normal. O circuito pode estar sem aterramento, com isolamento comprometido ou com ligação incorreta.',
    causes: [
      'Aterramento ausente',
      'Isolação danificada',
      'Umidade',
      'Neutro e proteção misturados',
    ],
    checks: [
      'Não continue usando o equipamento que causa o choque.',
      'Desligue o circuito se for seguro fazê-lo.',
      'Verifique se o DR está instalado e testado.',
    ],
    nextStep: 'Solicite avaliação imediata de um eletricista habilitado.',
  ),
  SymptomGuide(
    icon: Icons.trending_down_rounded,
    title: 'Oscilação ou queda',
    hint: 'Luzes variam ou equipamentos reiniciam.',
    description:
        'Oscilações podem vir de queda de tensão no circuito, mau contato, desequilíbrio de fases ou problema no fornecimento.',
    causes: [
      'Condutor longo ou fino',
      'Mau contato',
      'Carga de partida elevada',
      'Problema da concessionária',
    ],
    checks: [
      'Observe se ocorre ao ligar chuveiro, motor ou ar-condicionado.',
      'Identifique se afeta toda a casa ou só um circuito.',
      'Registre horário e condição do sintoma.',
    ],
    nextStep:
        'Meça tensão sob carga e compare com os limites do projeto; não faça pontes improvisadas.',
  ),
  SymptomGuide(
    icon: Icons.whatshot_rounded,
    title: 'Sobrecarga',
    hint: 'Cabo, tomada ou quadro aquecendo.',
    description:
        'Aquecimento indica que a corrente, a conexão ou a proteção precisa ser investigada. O disjuntor deve proteger o condutor.',
    causes: [
      'Muitas cargas no mesmo circuito',
      'Borne frouxo',
      'Seção inadequada',
      'Ventilação ruim no quadro',
    ],
    checks: [
      'Desligue cargas de alta potência.',
      'Não use adaptadores ou benjamins aquecidos.',
      'Observe o ponto mais quente sem encostar.',
    ],
    nextStep:
        'Interrompa o uso se houver derretimento, fumaça ou cheiro forte e procure atendimento técnico.',
  ),
  SymptomGuide(
    icon: Icons.dashboard_customize_rounded,
    title: 'Problema no quadro',
    hint: 'Ruído, cheiro, aquecimento ou identificação confusa.',
    description:
        'O quadro precisa manter separação, aperto, identificação e proteção compatíveis com o projeto. Intervenções no quadro exigem qualificação.',
    causes: [
      'Barramento mal organizado',
      'Aperto inadequado',
      'Disjuntor incompatível',
      'Falta de identificação',
    ],
    checks: [
      'Mantenha a tampa fechada.',
      'Fotografe a identificação sem desmontar.',
      'Observe se há sinais visíveis de aquecimento.',
    ],
    nextStep:
        'Desenergize somente se isso puder ser feito com segurança e encaminhe o quadro para revisão.',
  ),
];

class PracticalCase {
  const PracticalCase({
    required this.icon,
    required this.title,
    required this.scene,
    required this.cause,
    required this.solution,
    required this.warning,
  });
  final IconData icon;
  final String title;
  final String scene;
  final String cause;
  final String solution;
  final String warning;
}

const practicalCases = <PracticalCase>[
  PracticalCase(
    icon: Icons.flash_on_rounded,
    title: 'Chuveiro desarma depois de alguns minutos',
    scene:
        'O disjuntor não cai na hora, mas desarma durante o banho ou quando a temperatura está alta.',
    cause:
        'Pode haver sobrecarga, conexão aquecendo, seção inadequada ou disjuntor incompatível com o condutor.',
    solution:
        'Desligue o circuito, registre potência e tensão do chuveiro e faça a conferência de cabo, disjuntor, aperto e queda de tensão. A solução correta pode ser refazer o circuito dedicado, e não simplesmente aumentar o disjuntor.',
    warning:
        'Nunca substitua o disjuntor por outro maior sem verificar a capacidade do cabo.',
  ),
  PracticalCase(
    icon: Icons.whatshot_rounded,
    title: 'Tomada escurecida e plugue quente',
    scene:
        'A tomada funciona, mas a face está escura, frouxa ou quente ao usar forno, air fryer ou extensão.',
    cause:
        'Contato ruim, tomada de baixa qualidade, adaptador sobrecarregado ou corrente acima do previsto para o ponto.',
    solution:
        'Interrompa o uso, desligue o circuito e substitua o conjunto danificado. Para cargas elevadas, dimensione ponto e circuito próprios, com conexão firme e componente compatível.',
    warning:
        'Derretimento, fumaça ou cheiro forte indicam risco de incêndio: mantenha o circuito desligado.',
  ),
  PracticalCase(
    icon: Icons.health_and_safety_rounded,
    title: 'IDR/DR desarma quando chove',
    scene: 'O DR cai em dias úmidos ou depois de lavar uma área externa.',
    cause:
        'Umidade em caixa, luminária, tomada ou equipamento; também pode existir isolamento degradado ou fuga acumulada.',
    solution:
        'Isole os circuitos e equipamentos por etapas, mantendo o DR como proteção. A localização da fuga deve ser confirmada com teste de isolamento e inspeção de caixas, eletrodutos e pontos externos.',
    warning:
        'Não faça ponte no DR e não mantenha o dispositivo travado para evitar o desarme.',
  ),
  PracticalCase(
    icon: Icons.lightbulb_outline_rounded,
    title: 'Luzes piscam quando uma carga liga',
    scene:
        'A iluminação cai ou pisca quando motor, bomba, compressor ou ar-condicionado entra em funcionamento.',
    cause:
        'Queda de tensão, circuito compartilhado indevidamente, conexão frouxa ou corrente de partida elevada.',
    solution:
        'Meça a tensão sem carga e sob carga, revise conexões e avalie circuito separado, seção, comprimento e partida do equipamento.',
    warning:
        'Se o sintoma ocorrer em toda a instalação, inclua a entrada, o neutro e o fornecimento na investigação.',
  ),
  PracticalCase(
    icon: Icons.cable_rounded,
    title: 'Cabo aquecendo dentro do quadro',
    scene:
        'O isolamento amolece, há mudança de cor no borne ou o quadro apresenta cheiro de plástico quente.',
    cause:
        'Aperto inadequado, terminal mal prensado, agrupamento excessivo, condutor subdimensionado ou disjuntor que não protege o cabo.',
    solution:
        'Desenergize com segurança, substitua partes danificadas e refaça a análise da conexão e da capacidade de condução. Use terminal adequado ao condutor flexível.',
    warning:
        'Não cubra a região com fita para esconder aquecimento; a causa precisa ser eliminada.',
  ),
  PracticalCase(
    icon: Icons.flash_on_rounded,
    title: 'DPS instalado, mas proteção não atua',
    scene:
        'Existe DPS no quadro, porém não há condutor de proteção bem conectado ou a indicação do dispositivo está comprometida.',
    cause:
        'DPS depende de ligação correta, caminho curto e coordenação com o sistema de aterramento e proteção.',
    solution:
        'Confira esquema, comprimento dos condutores, proteção de retaguarda, estado do indicador e continuidade do PE. A especificação deve considerar a rede real.',
    warning:
        'DPS não substitui aterramento, DR ou disjuntor. Cada dispositivo tem uma função diferente.',
  ),
  PracticalCase(
    icon: Icons.link_rounded,
    title: 'Conector de emenda derreteu',
    scene:
        'Uma emenda com conector ou borne apresentou escurecimento, deformação ou soltura.',
    cause:
        'Conector incompatível com seção, corrente ou tipo de cabo; condutor mal inserido; mistura de materiais ou vibração.',
    solution:
        'Substitua o componente por modelo certificado e compatível, refaça o comprimento desencapado e confirme o aperto conforme fabricante.',
    warning:
        'Não reutilize conector que sofreu aquecimento e não esconda emenda fora de caixa acessível.',
  ),
  PracticalCase(
    icon: Icons.dashboard_customize_rounded,
    title: 'QDC sem identificação',
    scene: 'Ninguém sabe qual disjuntor desliga cada cômodo ou equipamento.',
    cause:
        'Quadro alterado sem atualização do diagrama e circuitos sem etiquetas permanentes.',
    solution:
        'Com a instalação segura, identifique cada saída, atualize o esquema, marque cabos com anilhas e deixe reserva documentada para futuras alterações.',
    warning:
        'Identificação não é decoração: reduz erro em manutenção e evita desligamento do circuito errado.',
  ),
];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _Loader());
}

/// Abre os dados salvos antes de mostrar as telas. Se o armazenamento falhar,
/// avisa em vez de começar vazio e correr o risco de gravar por cima.
class _Loader extends StatefulWidget {
  const _Loader();
  @override
  State<_Loader> createState() => _LoaderState();
}

class _LoaderState extends State<_Loader> {
  AppData? _data;
  CloudSync? _cloud;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    setState(() => _failed = false);
    try {
      final data = await AppData.open(await openDeviceStore());
      final api = CloudApi.fromEnvironment();
      final cloud = api == null
          ? null
          : CloudSync(data, api, site: const bool.fromEnvironment('MS_SITE'));
      await cloud?.open();
      if (!mounted) return;
      setState(() {
        _cloud = cloud;
        _data = data;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) => _data != null
      ? MsEletricaApp(data: _data, cloud: _cloud)
      : MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: techTheme(),
          home: Scaffold(
            body: Center(
              child: !_failed
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'Não consegui abrir os dados salvos neste aparelho. Nada foi apagado.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: _open,
                            child: const Text('Tentar de novo'),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        );
}

class MsEletricaApp extends StatefulWidget {
  const MsEletricaApp({
    super.key,
    this.splashDuration = const Duration(milliseconds: 1800),
    this.data,
    this.cloud,
  });

  /// Sem dados informados, o app funciona só em memória (testes).
  final AppData? data;

  /// Nulo quando o app foi compilado sem o endereço da nuvem.
  final CloudSync? cloud;

  final Duration splashDuration;

  @override
  State<MsEletricaApp> createState() => _MsEletricaAppState();
}

class _MsEletricaAppState extends State<MsEletricaApp> {
  bool _showStartup = true;
  late final AppData _data = widget.data ?? AppData.memory();
  final _navigator = GlobalKey<NavigatorState>();
  bool _unlocked = true;

  /// No site, sair da conta fecha tudo o que estiver aberto por cima.
  void _checkLock() {
    final now = widget.cloud!.unlocked;
    if (now == _unlocked || !mounted) return;
    if (!now) _navigator.currentState?.popUntil((r) => r.isFirst);
    setState(() => _unlocked = now);
  }

  @override
  void dispose() {
    widget.cloud?.removeListener(_checkLock);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _unlocked = widget.cloud?.unlocked ?? true;
    widget.cloud?.addListener(_checkLock);
    if (widget.splashDuration == Duration.zero) {
      _showStartup = false;
      return;
    }
    Future<void>.delayed(widget.splashDuration, () {
      if (mounted) setState(() => _showStartup = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'MS Elétrica',
      navigatorKey: _navigator,
      theme: techTheme(),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        child: _showStartup
            ? const StartupSplash(key: ValueKey('startup-splash'))
            : !_unlocked
            ? SiteGate(key: const ValueKey('site-gate'), cloud: widget.cloud!)
            : HomePage(
                key: const ValueKey('app-home'),
                data: _data,
                cloud: widget.cloud,
              ),
      ),
    );
  }
}

class StartupSplash extends StatelessWidget {
  const StartupSplash({super.key});

  @override
  Widget build(BuildContext context) {
    final width = math.min(MediaQuery.sizeOf(context).width, 460.0);
    return Scaffold(
      backgroundColor: navy,
      body: Stack(
        children: [
          const Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: CircuitPainter(opacity: .38)),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 26),
              child: Column(
                children: [
                  const Spacer(flex: 3),
                  TweenAnimationBuilder<double>(
                    duration: const Duration(milliseconds: 760),
                    curve: Curves.easeOutBack,
                    tween: Tween(begin: .76, end: 1),
                    builder: (context, value, child) => Transform.scale(
                      scale: value,
                      child: Opacity(opacity: value.clamp(.0, 1), child: child),
                    ),
                    child: Image.asset(
                      'assets/ms-logo.webp',
                      key: const ValueKey('startup-logo'),
                      width: width,
                      semanticLabel: 'MS Elétrica & Tech',
                    ),
                  ),
                  const Text(
                    'Projeto elétrico na palma da mão',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontFamily: displayFont,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(flex: 4),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 28),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: panel.withValues(alpha: .92),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: line),
                    ),
                    child: const Column(
                      children: [
                        Text(
                          'App desenvolvido por Marcelo Veras',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 7),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.camera_alt_outlined,
                              color: yellow,
                              size: 17,
                            ),
                            SizedBox(width: 7),
                            Text(
                              '@marceloseletrica',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ],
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

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.data, this.cloud});
  final AppData data;
  final CloudSync? cloud;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  static const _budgetTab = 4, _wallboxTab = 5;
  late final TabController _tabController;
  AppData get _data => widget.data;
  final _qdcDesign = QdcDesign();
  late final AppLifecycleListener _lifecycle;

  final _projectController = TextEditingController();
  final _loadNameController = TextEditingController();
  final _quantityController = TextEditingController(text: '1');
  final _powerController = TextEditingController(text: '100');
  final _lengthController = TextEditingController();
  final _powerFactorController = TextEditingController(text: '95');
  final _demandFactorController = TextEditingController(text: '100');
  final _feederLengthController = TextEditingController();

  String _network = '127/220 V';
  String _place = 'Residencial';
  String _qdcSize = '12 módulos';
  int _phases = 2;
  int _voltage = 127;
  int _groupingCircuits = 1;
  bool _applyGrouping = true;
  int _ambient = 30;
  int _conductorsPerRun = 3;
  LoadType _loadType = LoadType.lighting;
  List<LoadItem> _loads = [];

  Calculation? _calculation;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 7, vsync: this);
    _restore();
    _qdcDesign.addListener(_qdcChanged);
    for (final c in [
      _projectController,
      _demandFactorController,
      _feederLengthController,
    ]) {
      c.addListener(_remember);
    }
    // Sair do app não pode perder o que acabou de ser digitado.
    _lifecycle = AppLifecycleListener(
      onHide: _leave,
      onPause: _data.flush,
      onShow: widget.cloud?.resume,
    );
    widget.cloud?.guards.add(_onTop);
    widget.cloud?.resume();
    if (_data.loadWarning != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Confira seus dados'),
            content: Text(_data.loadWarning!),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Entendi'),
              ),
            ],
          ),
        );
      });
    }
  }

  /// Com outra tela aberta por cima, ela pode estar mexendo num registro: a
  /// nuvem espera para não trocar os dados no meio.
  bool _onTop() => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  Future<void> _leave() async {
    await _data.flush();
    await widget.cloud?.sync();
    // Enquanto sincronizava, a pessoa pode ter voltado.
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      widget.cloud?.pause();
    }
  }

  bool _restoring = false;

  /// Lê do arquivo o último dimensionamento e o último quadro.
  void _restore() {
    _restoring = true;
    final m = _data.dimensioner;
    T pick<T>(String key, List<T> options, T fallback) =>
        options.contains(m[key]) ? m[key] as T : fallback;
    String text(String key, String fallback) =>
        m[key] is String ? m[key] as String : fallback;
    _projectController.text = text('project', '');
    _demandFactorController.text = text('demand', '100');
    _feederLengthController.text = text('feederLength', '');
    _network = pick('network', ['127/220 V', '220/380 V'], '127/220 V');
    _place = pick('place', ['Residencial', 'Comercial', 'Oficina'], _place);
    _phases = pick('phases', [1, 2, 3], 2);
    _ambient = pick('ambient', ambientTemperatures, 30);
    _conductorsPerRun = pick('conductors', [1, 2, 3, 4, 5], 3);
    _qdcSize = pick('qdcSize', ['12 módulos', '24 módulos'], '12 módulos');
    _loads = [
      for (final l in m['loads'] is List ? m['loads'] as List : const [])
        if (l is Map) ?LoadItem.fromJson(Map<String, dynamic>.from(l)),
    ];
    if (!_availableVoltages.contains(_voltage)) {
      _voltage = _availableVoltages.first;
    }
    _calculation = null;
    _qdcDesign.restore(_data.panel);
    if (_loads.isNotEmpty && _voltageProblem() == null) {
      _calculate(silent: true);
    }
    _restoring = false;
  }

  void _remember() {
    if (_restoring) return;
    _data
      ..dimensioner = {
        'project': _projectController.text,
        'demand': _demandFactorController.text,
        'feederLength': _feederLengthController.text,
        'network': _network,
        'place': _place,
        'phases': _phases,
        'ambient': _ambient,
        'conductors': _conductorsPerRun,
        'qdcSize': _qdcSize,
        'loads': [for (final l in _loads) l.toJson()],
      }
      ..panel = _qdcDesign.toJson()
      ..save();
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _remember();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.cloud?.guards.remove(_onTop);
    widget.cloud?.pause();
    _data.flush();
    _qdcDesign.removeListener(_qdcChanged);
    _qdcDesign.dispose();
    _tabController.dispose();
    _projectController.dispose();
    _loadNameController.dispose();
    _quantityController.dispose();
    _powerController.dispose();
    _lengthController.dispose();
    _powerFactorController.dispose();
    _demandFactorController.dispose();
    _feederLengthController.dispose();

    super.dispose();
  }

  List<int> get _availableVoltages => _voltagesFor(_network, _phases);

  /// Com uma fase só existe a tensão entre fase e neutro.
  static List<int> _voltagesFor(String network, int phases) {
    final all = network == '127/220 V' ? [127, 220] : [220, 380];
    return phases == 1 ? [all.first] : all;
  }

  /// Circuitos lançados com uma tensão que a rede escolhida não tem.
  String? _voltageProblem() {
    final wrong = [
      for (var i = 0; i < _loads.length; i++)
        if (!_availableVoltages.contains(_loads[i].voltage))
          'Q${i + 1} (${_loads[i].voltage} V)',
    ];
    return wrong.isEmpty
        ? null
        : 'A rede ${_phases == 1 ? 'monofásica ' : ''}$_network só oferece ${_availableVoltages.join(' ou ')} V. Edite a tensão de ${wrong.join(', ')}.';
  }

  double _number(String value, [double fallback = 0]) =>
      parseFiniteElectricalNumber(value) ?? fallback;
  int _integer(String value, [int fallback = 1]) =>
      int.tryParse(value.trim()) ?? fallback;

  String _normalized(String value) => normalizeElectricalName(value);

  double _suggestedPowerFactor(LoadType type) => switch (type) {
    LoadType.specific || LoadType.tue => 1.0,
    LoadType.equipment => .85,
    LoadType.lighting || LoadType.outlet => .95,
  };

  double _groupingFactor(LoadItem load) =>
      load.applyGrouping ? groupingFactorFor(load.groupingCircuits) : 1;

  String _groupingDescription(LoadItem load) => !load.applyGrouping
      ? 'Conduíte exclusivo neste trecho (Fg = 1,00)'
      : '${groupingLabel(load.groupingCircuits)} no mesmo eletroduto (Fg = ${numberPt(_groupingFactor(load))})';

  bool _isInductiveLike(String name) => isInductiveElectricalLoad(name);

  String _curveFor(LoadItem load) {
    final name = _normalized(load.name);
    return (load.type == LoadType.lighting ||
                load.type == LoadType.specific ||
                load.type == LoadType.tue) &&
            !_isInductiveLike(name)
        ? 'B'
        : 'C';
  }

  double get _temperatureFactor => temperatureFactor(_ambient, Insulation.pvc);
  String _sectionLabel(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1).replaceAll('.', ',');

  void _changeNetwork(String? value) {
    if (value == null) return;
    setState(() {
      _network = value;
      _calculation = null;
      if (!_availableVoltages.contains(_voltage)) {
        _voltage = _availableVoltages.first;
      }
    });
  }

  void _changeLoadType(LoadType? value) {
    if (value == null) return;
    setState(() {
      _loadType = value;
      _powerFactorController.text = (_suggestedPowerFactor(value) * 100)
          .toStringAsFixed(0);
    });
  }

  void _addLoad() {
    final name = _loadNameController.text.trim();
    final quantity = _integer(_quantityController.text, 0);
    final power = _number(_powerController.text);
    final length = _lengthController.text.trim().isEmpty
        ? 0.0
        : _number(_lengthController.text, -1);
    final powerFactor = parseElectricalPercentage(_powerFactorController.text);
    if (name.isEmpty ||
        quantity < 1 ||
        power <= 0 ||
        length < 0 ||
        powerFactor == null ||
        !(power * quantity).isFinite) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Informe nome, quantidade e potência válidos e FP entre 1% e 100%. O comprimento é opcional e não pode ser negativo.',
          ),
        ),
      );
      return;
    }
    setState(() {
      _loads = [
        ..._loads,
        LoadItem(
          type: _loadType,
          name: name,
          quantity: quantity,
          power: power,
          voltage: _voltage,
          length: length,
          powerFactor: powerFactor,
          groupingCircuits: _groupingCircuits,
          applyGrouping: _applyGrouping,
        ),
      ];
      _loadNameController.clear();
      _quantityController.text = '1';
      _powerController.text = '100';
      _lengthController.clear();
      _calculation = null;
    });
  }

  void _removeLoad(int index) {
    setState(() {
      _loads = [..._loads]..removeAt(index);
      _calculation = null;
    });
  }

  Future<void> _editLoad(int index) async {
    if (index < 0 || index >= _loads.length) return;
    final original = _loads[index];
    final nameController = TextEditingController(text: original.name);
    final quantityController = TextEditingController(
      text: original.quantity.toString(),
    );
    final powerController = TextEditingController(
      text: quantityPt(original.power),
    );
    final lengthController = TextEditingController(
      text: original.length > 0 ? quantityPt(original.length) : '',
    );
    final powerFactorController = TextEditingController(
      text: quantityPt(original.powerFactor * 100),
    );
    var type = original.type;
    var voltage = original.voltage;
    final voltageOptions = _availableVoltages;
    if (!voltageOptions.contains(voltage)) voltage = voltageOptions.first;
    var groupingCircuits = original.groupingCircuits;
    var applyGrouping = original.applyGrouping;
    String? error;

    final route = DialogRoute<LoadItem>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, dialogSetState) => AlertDialog(
          title: Text('Editar circuito Q${index + 1}'),
          content: SizedBox(
            width: math.min(560, MediaQuery.of(context).size.width * .9),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _field(
                    nameController,
                    'Nome do circuito',
                    Icons.label_outline_rounded,
                  ),
                  const SizedBox(height: 10),
                  _dropdown<LoadType>(
                    'Tipo de carga',
                    type,
                    LoadType.values,
                    (value) => dialogSetState(() => type = value ?? type),
                    loadTypeLabel,
                  ),
                  const SizedBox(height: 10),
                  _field(
                    quantityController,
                    'Quantidade',
                    Icons.format_list_numbered_rounded,
                    keyboard: TextInputType.number,
                  ),
                  const SizedBox(height: 10),
                  _field(
                    powerController,
                    'Potência por unidade (W)',
                    Icons.bolt_rounded,
                    keyboard: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _dropdown<int>(
                    'Tensão',
                    voltage,
                    voltageOptions,
                    (value) => dialogSetState(() => voltage = value ?? voltage),
                    (value) => '$value V',
                  ),
                  const SizedBox(height: 10),
                  _field(
                    lengthController,
                    'Comprimento (m), se souber',
                    Icons.straighten_rounded,
                    keyboard: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _field(
                    powerFactorController,
                    'Fator de potência (%)',
                    Icons.speed_rounded,
                    keyboard: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _dropdown<int>(
                    'Circuitos no mesmo eletroduto',
                    groupingCircuits,
                    groupingOptions,
                    (value) => dialogSetState(
                      () => groupingCircuits = value ?? groupingCircuits,
                    ),
                    groupingLabel,
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: applyGrouping,
                    onChanged: (value) =>
                        dialogSetState(() => applyGrouping = value),
                    title: const Text('Aplicar fator Fg neste trecho'),
                    subtitle: Text(
                      applyGrouping
                          ? 'Fg = ${numberPt(groupingFactorFor(groupingCircuits))}'
                          : 'Conduíte exclusivo: Fg = 1,00',
                    ),
                  ),
                  if (error != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        error!,
                        style: const TextStyle(color: danger, fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                final name = nameController.text.trim();
                final quantity = _integer(quantityController.text, 0);
                final power = _number(powerController.text);
                final length = lengthController.text.trim().isEmpty
                    ? 0.0
                    : _number(lengthController.text, -1);
                final powerFactor = parseElectricalPercentage(
                  powerFactorController.text,
                );
                if (name.isEmpty ||
                    quantity < 1 ||
                    power <= 0 ||
                    !(power * quantity).isFinite) {
                  dialogSetState(
                    () => error = 'Preencha nome, quantidade e potência.',
                  );
                  return;
                }
                if (length < 0 || powerFactor == null) {
                  dialogSetState(
                    () => error =
                        'Comprimento deve ser positivo e FP deve ficar entre 1% e 100%.',
                  );
                  return;
                }
                Navigator.pop(
                  dialogContext,
                  LoadItem(
                    type: type,
                    name: name,
                    quantity: quantity,
                    power: power,
                    voltage: voltage,
                    length: length,
                    powerFactor: powerFactor,
                    groupingCircuits: groupingCircuits,
                    applyGrouping: applyGrouping,
                  ),
                );
              },
              child: const Text('Salvar alterações'),
            ),
          ],
        ),
      ),
    );
    final edited = await Navigator.of(context).push(route);
    // The popped future resolves before the closing animation removes fields.
    await route.completed;
    nameController.dispose();
    quantityController.dispose();
    powerController.dispose();
    lengthController.dispose();
    powerFactorController.dispose();
    if (!mounted || edited == null) return;
    setState(() {
      _loads = [..._loads]..[index] = edited;
      _calculation = null;
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Circuito atualizado.')));
  }

  List<LoadItem> _presetLoads(String preset) {
    switch (preset) {
      case 'Suíte':
        return [
          const LoadItem(
            type: LoadType.lighting,
            name: 'Iluminação',
            quantity: 1,
            power: 160,
            voltage: 127,
            length: 12,
            powerFactor: .95,
          ),
          const LoadItem(
            type: LoadType.outlet,
            name: 'Tomadas do quarto',
            quantity: 4,
            power: 100,
            voltage: 127,
            length: 14,
            powerFactor: .95,
          ),
          const LoadItem(
            type: LoadType.equipment,
            name: 'Ar-condicionado',
            quantity: 1,
            power: 1200,
            voltage: 220,
            length: 18,
            powerFactor: .85,
          ),
        ];
      case 'Comércio':
        return [
          const LoadItem(
            type: LoadType.lighting,
            name: 'Iluminação LED',
            quantity: 1,
            power: 600,
            voltage: 127,
            length: 22,
            powerFactor: .95,
          ),
          const LoadItem(
            type: LoadType.outlet,
            name: 'Tomadas de balcão',
            quantity: 8,
            power: 150,
            voltage: 127,
            length: 20,
            powerFactor: .95,
          ),
          const LoadItem(
            type: LoadType.equipment,
            name: 'Expositor refrigerado',
            quantity: 1,
            power: 1800,
            voltage: 220,
            length: 24,
            powerFactor: .85,
          ),
        ];
      case 'Escritório':
        return [
          const LoadItem(
            type: LoadType.lighting,
            name: 'Iluminação',
            quantity: 1,
            power: 400,
            voltage: 127,
            length: 18,
            powerFactor: .95,
          ),
          const LoadItem(
            type: LoadType.outlet,
            name: 'Tomadas de trabalho',
            quantity: 8,
            power: 180,
            voltage: 127,
            length: 16,
            powerFactor: .95,
          ),
          const LoadItem(
            type: LoadType.equipment,
            name: 'Ar-condicionado',
            quantity: 1,
            power: 1500,
            voltage: 220,
            length: 25,
            powerFactor: .85,
          ),
        ];
      case 'Casa':
      default:
        return [
          const LoadItem(
            type: LoadType.lighting,
            name: 'Iluminação',
            quantity: 1,
            power: 500,
            voltage: 127,
            length: 18,
            powerFactor: .95,
          ),
          const LoadItem(
            type: LoadType.outlet,
            name: 'Tomadas gerais',
            quantity: 8,
            power: 100,
            voltage: 127,
            length: 16,
            powerFactor: .95,
          ),
          const LoadItem(
            type: LoadType.specific,
            name: 'Chuveiro elétrico',
            quantity: 1,
            power: 5500,
            voltage: 220,
            length: 22,
            powerFactor: 1.00,
          ),
          const LoadItem(
            type: LoadType.equipment,
            name: 'Ar-condicionado',
            quantity: 1,
            power: 1200,
            voltage: 220,
            length: 20,
            powerFactor: .85,
          ),
        ];
    }
  }

  Future<void> _applyPreset(String preset) async {
    if (_loads.isNotEmpty &&
        !await confirm(
          context,
          title: 'Trocar os circuitos?',
          message:
              'O modelo “$preset” substitui os ${_loads.length} circuitos que já estão lançados.',
          action: 'Usar o modelo',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      // Em rede 220/380 V, as cargas do modelo ficam entre fase e neutro.
      _loads = [
        for (final l in _presetLoads(preset))
          _network == '127/220 V'
              ? l
              : LoadItem(
                  type: l.type,
                  name: l.name,
                  quantity: l.quantity,
                  power: l.power,
                  voltage: 220,
                  length: l.length,
                  powerFactor: l.powerFactor,
                ),
      ];
      _calculation = null;
    });
  }

  ProtectionChoice _selectProtection(
    LoadItem load,
    double designCurrent,
    double groupingFactor,
  ) => selectProtectionFor(
    load,
    designCurrent,
    groupingFactor,
    temperatureFactor: _temperatureFactor,
  );

  bool _isLineToLine(int voltage) =>
      (_network == '127/220 V' && voltage == 220) ||
      (_network == '220/380 V' && voltage == 380);

  List<int> _bestPhasePair(Map<int, double> phaseLoads) {
    final phases = phaseLoads.keys.toList();
    if (phases.length < 2) return phases.take(1).toList();
    var best = <int>[phases[0], phases[1]];
    var bestLoad = double.infinity;
    for (var i = 0; i < phases.length; i++) {
      for (var j = i + 1; j < phases.length; j++) {
        final load = phaseLoads[phases[i]]! + phaseLoads[phases[j]]!;
        if (load < bestLoad) {
          bestLoad = load;
          best = [phases[i], phases[j]];
        }
      }
    }
    return best;
  }

  void _calculate({bool silent = false}) {
    final problem = _voltageProblem();
    if (problem != null) {
      setState(() => _calculation = null);
      notify(context, problem);
      return;
    }
    if (_loads.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Adicione ao menos um circuito para dimensionar.'),
        ),
      );
      return;
    }
    final demandFactor = parseElectricalPercentage(
      _demandFactorController.text,
    );
    final feederLength = _feederLengthController.text.trim().isEmpty
        ? 0.0
        : _number(_feederLengthController.text, -1);
    if (demandFactor == null || feederLength < 0) {
      _calculation = null;
      if (silent) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Informe demanda entre 1% e 100% e comprimento válido para o alimentador.',
          ),
        ),
      );
      return;
    }
    final rawPhaseLoads = <int, double>{
      for (var i = 1; i <= _phases; i++) i: 0,
    };
    final results = <CircuitResult>[];
    for (var index = 0; index < _loads.length; index++) {
      final load = _loads[index];
      final totalPower = load.power * load.quantity;
      final powerFactor = load.powerFactor.clamp(.01, 1.0).toDouble();
      final current = totalPower / (load.voltage * powerFactor);
      final designCurrent = current;
      final groupingFactor = _groupingFactor(load);
      final fictitiousCurrent =
          designCurrent / (groupingFactor * _temperatureFactor);
      final protection = _selectProtection(load, designCurrent, groupingFactor);
      const maxDrop = 4.0;
      double drop(ConductorChoice c) => voltageDropVolts(
        current: designCurrent,
        length: load.length,
        section: c.section,
      );
      // Primeiro a corrente; depois a seção sobe até a queda caber em 4%.
      var conductor = protection.conductor;
      if (protection.valid) {
        for (final c in electricalConductorChoices(load.type)) {
          if (c.section < protection.conductor.section) continue;
          conductor = c;
          if (drop(c) / load.voltage * 100 <= maxDrop) break;
        }
      }
      final correctedCapacity =
          conductor.capacity * groupingFactor * _temperatureFactor;
      final lineToLine = _isLineToLine(load.voltage) && _phases > 1;
      final phaseNumbers = lineToLine
          ? _bestPhasePair(rawPhaseLoads)
          : [
              rawPhaseLoads.entries
                  .reduce((a, b) => a.value <= b.value ? a : b)
                  .key,
            ];
      for (final phaseNumber in phaseNumbers) {
        rawPhaseLoads[phaseNumber] = rawPhaseLoads[phaseNumber]! + current;
      }
      final phase = phaseNumbers.length == 2
          ? 'F${phaseNumbers[0]}-F${phaseNumbers[1]}'
          : 'F${phaseNumbers.single}';
      final dropVolts = load.length > 0 ? drop(conductor) : null;
      final voltageDropPercent = dropVolts == null
          ? null
          : dropVolts / load.voltage * 100;
      final curve = _curveFor(load);
      final kitchenService =
          load.type == LoadType.outlet &&
          _normalized(load.name).contains('cozinha') &&
          (_normalized(load.name).contains('servico') ||
              _normalized(load.name).contains('lavanderia'));
      final exclusiveProtection =
          load.type == LoadType.outlet &&
              load.applyGrouping &&
              groupingFactor <= .70
          ? selectProtectionFor(
              load,
              designCurrent,
              1,
              temperatureFactor: _temperatureFactor,
            )
          : null;
      final tugSplitByGrouping =
          exclusiveProtection != null &&
          exclusiveProtection.valid &&
          exclusiveProtection.conductor.section <= 2.5 &&
          protection.conductor.section > 2.5;
      results.add(
        CircuitResult(
          load: load,
          index: index + 1,
          totalPower: totalPower,
          current: current,
          designCurrent: designCurrent,
          conductor: conductor,
          breaker: protection.breaker,
          poles: lineToLine ? 2 : 1,
          phase: phase,
          needsDr: load.type != LoadType.lighting || totalPower >= 1000,
          breakerCurve: curve,
          groupingFactor: groupingFactor,
          temperatureFactor: _temperatureFactor,
          fictitiousCurrent: fictitiousCurrent,
          voltageDropPercent: voltageDropPercent,
          voltageDropVolts: dropVolts,
          raisedByVoltageDrop: conductor.section > protection.conductor.section,
          conductorAdequate:
              protection.valid && designCurrent <= correctedCapacity,
          voltageDropAdequate:
              voltageDropPercent == null || voltageDropPercent <= maxDrop,
          highVoltageRecommendation:
              _network == '127/220 V' &&
              load.voltage == 127 &&
              totalPower >= 3000 &&
              (load.type == LoadType.specific || load.type == LoadType.tue) &&
              !_isInductiveLike(load.name) &&
              _availableVoltages.contains(220),
          kitchenServiceWarning: kitchenService,
          protectionValid: protection.valid,
          tugSplitRecommendation: tugSplitByGrouping,
        ),
      );
    }

    final phaseLoads = rawPhaseLoads.map(
      (phase, current) => MapEntry(phase, current * demandFactor),
    );
    final feederCurrent = phaseLoads.values.fold<double>(
      0,
      (max, value) => math.max(max, value).toDouble(),
    );
    final feeder = selectFeeder(
      feederCurrent,
      phases: _phases,
      temperatureFactor: _temperatureFactor,
    );
    final feederVoltage = _network == '127/220 V' ? 127 : 220;
    // Ida e volta pela fase mais carregada: hipótese conservadora.
    final feederVoltageDropVolts = feederLength > 0 && feeder != null
        ? voltageDropVolts(
            current: feederCurrent,
            length: feederLength,
            section: feeder.$1.section,
          )
        : null;
    final feederVoltageDropPercent = feederVoltageDropVolts == null
        ? null
        : feederVoltageDropVolts / feederVoltage * 100;
    _calculation = Calculation(
      results,
      phaseLoads,
      demandFactor: demandFactor,
      feederCurrent: feederCurrent,
      feederConductor: feeder?.$1,
      feederBreaker: feeder?.$2,
      feederVoltageDropPercent: feederVoltageDropPercent,
      feederVoltageDropVolts: feederVoltageDropVolts,
    );
    if (silent) return;
    setState(() {});
  }

  /// Desenha o quadro a partir dos circuitos calculados.
  Future<void> _buildPanel() async {
    final calculation = _calculation;
    if (calculation == null) {
      notify(
        context,
        'Lance e calcule os circuitos no Dimensionador primeiro.',
      );
      return;
    }
    if (_qdcDesign.devices.isNotEmpty &&
        !await confirm(
          context,
          title: 'Refazer o quadro?',
          message:
              'O desenho atual será trocado pelos circuitos calculados. Desfazer traz o desenho anterior de volta.',
          action: 'Refazer o quadro',
        )) {
      return;
    }
    if (!mounted) return;
    _qdcDesign.rebuild([for (final c in calculation.circuits) c.load.name]);
    final poles = _phases;
    final general = calculation.feederBreaker;
    if (general != null) {
      _qdcDesign.setPart('main', catalogPart('dj-${poles}p-$general-c'));
    }
    var module = 0;
    var row = 0;
    for (final result in calculation.circuits) {
      if (module + result.poles > railModules) {
        module = 0;
        row++;
      }
      final id = 'circuit-${result.index - 1}';
      if (result.breaker > 0) {
        _qdcDesign.setPart(
          id,
          catalogPart(
            'dj-${result.poles}p-${result.breaker}-${result.breakerCurve.toLowerCase()}',
          ),
        );
      }
      _qdcDesign.move(
        id,
        Offset(railStart + module * moduleWidth, 492 + row * 260.0),
      );
      module += result.poles;
    }
    if (_qdcModules > 12) setState(() => _qdcSize = '24 módulos');
    if (mounted) notify(context, 'Quadro montado com os circuitos calculados.');
  }

  List<MaterialInput> _dimensionerMaterials() {
    final result = <MaterialInput>[];
    for (final circuit in _calculation?.circuits ?? <CircuitResult>[]) {
      final cable = cablePart(circuit.conductor.section);
      result.add(
        MaterialInput(
          id: cable.id,
          name: cable.name,
          unit: 'm',
          quantity: circuit.load.length * _conductorsPerRun,
          additive: true,
          pending: circuit.load.length <= 0,
          note: circuit.load.length <= 0
              ? 'Comprimento não informado.'
              : 'Percurso × $_conductorsPerRun condutores; revisar PE, retornos e perdas.',
        ),
      );
      if (circuit.breaker > 0) {
        final breaker = catalogPart(
          'dj-${circuit.poles}p-${circuit.breaker}-${circuit.breakerCurve.toLowerCase()}',
        );
        result.add(
          MaterialInput(
            id: breaker.id,
            name: breaker.name,
            unit: breaker.unit,
            quantity: 1,
            note: 'Circuito calculado; conferir especificação e coordenação.',
          ),
        );
      } else {
        result.add(
          MaterialInput(
            id: 'dj-indisponivel-q${circuit.index}',
            name: 'Disjuntor comercial não atende Q${circuit.index}',
            unit: 'un.',
            quantity: 1,
            pending: true,
            note:
                'Nenhum In comercial coube em Ib ≤ In ≤ Iz·Fg·Ft; revisar método, agrupamento e seção do alimentador.',
          ),
        );
      }
    }
    if (_calculation != null) {
      final drPart = catalogPart(_phases >= 3 ? 'idr-4p' : 'idr-2p');
      result.add(
        MaterialInput(
          id: 'dimensioner-${drPart.id}',
          name: '${drPart.name} (sugestão para circuitos com DR)',
          unit: drPart.unit,
          quantity: _calculation!.circuits.any((c) => c.needsDr) ? 1 : 0,
          pending: !_calculation!.circuits.any((c) => c.needsDr),
          note:
              'Avaliar IDR geral ou por grupo; confirmar esquema, polos, corrente e coordenação com o projeto.',
        ),
      );
      final dps = catalogPart('dps-275');
      result.add(
        MaterialInput(
          id: 'dimensioner-${dps.id}',
          name: '${dps.name} (sugestão)',
          unit: dps.unit,
          quantity: _phases == 1 ? 1 : _phases.toDouble(),
          note:
              'Confirmar classe, Uc, quantidade de polos e esquema de aterramento conforme tensão e concessionária.',
        ),
      );
      result.add(
        MaterialInput(
          id: 'acessorios-circuitos',
          name: 'Terminais e identificação dos circuitos (kit a detalhar)',
          unit: 'kit',
          quantity: _calculation!.circuits.length.toDouble(),
          note:
              'Detalhar composição e preço; não duplicar barras e acessórios já discriminados no QDC.',
        ),
      );
    }
    return result;
  }

  List<MaterialInput> _qdcMaterials() {
    final result = <MaterialInput>[];
    void addPart(
      QdcPart part,
      double quantity, {
      String? id,
      String? name,
      String note = '',
    }) {
      result.add(
        MaterialInput(
          id: id ?? part.id,
          name: name ?? part.name,
          unit: part.unit,
          quantity: quantity,
          note: note,
        ),
      );
    }

    if (_qdcDesign.devices.isEmpty) return result;
    addPart(catalogPart(_qdcSize == '24 módulos' ? 'qdc-24' : 'qdc-12'), 1);
    // Fixed backing rails are drawn by the painter; additional rails are real devices.
    final fixedRails = _qdcDesign.backingRailRows.length;
    addPart(
      catalogPart('trilho-din'),
      fixedRails.toDouble(),
      note: 'Inclui os trilhos fixos ilustrados; ajustar cortes.',
    );
    for (final device in _qdcDesign.devices) {
      final matches = qdcCatalog.where((p) => p.id == device.partId);
      if (matches.isNotEmpty) {
        final part = matches.first;
        addPart(
          part,
          1,
          id: device.id == 'main' ? 'geral-${part.id}' : part.id,
          name: device.id == 'main' ? 'Geral: ${part.name}' : part.name,
        );
      } else {
        result.add(
          MaterialInput(
            id: 'qdc-${device.kind.name}-nao-especificado',
            name: device.kind == DeviceKind.terminal
                ? 'Bloco de bornes isolados (3 posições)'
                : '${device.label} - especificar modelo',
            unit: 'un.',
            quantity: 1,
            note: 'Confirmar modelo, função e preço da peça desenhada.',
          ),
        );
      }
    }
    for (final wire in _qdcDesign.wires) {
      final part = cablePart(wire.section);
      result.add(
        MaterialInput(
          id: part.id,
          name: part.name,
          unit: 'm',
          quantity: wire.lengthMeters,
          additive: true,
          pending: wire.lengthMeters == 0,
          note: wire.lengthMeters == 0
              ? 'QDC: há fios sem metragem real; informar em Traçado > Seção / metragem.'
              : 'Cabo interno do QDC: metragem informada, adicional aos circuitos.',
        ),
      );
    }
    return result;
  }

  int get _qdcModules => _qdcDesign.devices
      .where((d) => d.modular)
      .fold<int>(0, (n, d) => n + d.poles);

  Map<String, List<MaterialInput>> _materialSources() => {
    'Do dimensionamento': mergeMaterials(
      _dimensionerMaterials()
          .where((m) => m.quantity > 0 || m.pending)
          .toList(),
    ),
    'Do quadro desenhado': mergeMaterials(_qdcMaterials()),
  };

  void _qdcChanged() {
    if (mounted) setState(() {});
  }

  Future<bool> _confirmClear({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: danger,
              foregroundColor: navy,
            ),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _clearDimensioner() async {
    if (_loads.isEmpty && _calculation == null) return;
    final confirmed = await _confirmClear(
      title: 'Apagar dimensionamento?',
      message:
          'Todos os circuitos e resultados desta aba serão removidos. O QDC e os dados do cliente permanecem intactos.',
      confirmLabel: 'Apagar circuitos',
    );
    if (!mounted || !confirmed) return;
    setState(() {
      _loads = [];
      _calculation = null;
      _loadNameController.clear();
      _quantityController.text = '1';
      _powerController.text = '100';
      _lengthController.clear();
      _powerFactorController.text = '95';
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Dimensionamento apagado.')));
  }

  Future<void> _clearQdc() async {
    if (_qdcDesign.devices.isEmpty && _qdcDesign.wires.isEmpty) return;
    final confirmed = await _confirmClear(
      title: 'Apagar montagem do QDC?',
      message:
          'Todas as peças, fios e posições do desenho serão removidos. O Desfazer do QDC poderá recuperar a montagem anterior.',
      confirmLabel: 'Apagar QDC',
    );
    if (!mounted || !confirmed) return;
    _qdcDesign.clearAll();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Montagem do QDC apagada.')));
  }

  void _openBudget([QdcPart? part]) => _tabController.animateTo(_budgetTab);

  void _openSettings() => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => SettingsPage(
        data: _data,
        cloud: widget.cloud,
        onRestored: () => setState(_restore),
      ),
    ),
  );

  void _openReference(bool guide) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(guide ? 'Apostila' : 'Verificações')),
          body: guide ? _guideView() : _diagnosticView(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 620;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: const Row(
          children: [
            Image(image: AssetImage('assets/ms-icon.png'), width: 36),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(fit: BoxFit.scaleDown, child: Text('MS Elétrica')),
                  Text(
                    'Instalações e soluções elétricas',
                    style: TextStyle(
                      fontFamily: 'Roboto',
                      fontWeight: FontWeight.w400,
                      fontSize: 12,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          _SaveBadge(
            data: _data,
            cloud: widget.cloud,
            onSettings: _openSettings,
          ),
          IconButton(
            key: const ValueKey('settings'),
            tooltip: 'Ajustes e backup',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
          PopupMenuButton<String>(
            tooltip: 'Apostila e verificações',
            onSelected: (v) => _openReference(v == 'guide'),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'guide', child: Text('Apostila')),
              PopupMenuItem(value: 'checks', child: Text('Verificações')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: narrow,
          tabAlignment: narrow ? TabAlignment.start : TabAlignment.fill,
          labelPadding: EdgeInsets.symmetric(horizontal: narrow ? 12 : 2),
          labelStyle: const TextStyle(
            fontFamily: displayFont,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
          unselectedLabelStyle: const TextStyle(
            fontFamily: displayFont,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
          indicatorColor: blue,
          indicatorWeight: 3,
          indicatorSize: TabBarIndicatorSize.tab,
          dividerColor: line,
          labelColor: blue,
          unselectedLabelColor: muted,
          tabs: const [
            Tab(icon: Icon(Icons.tune_rounded), text: 'Dimensionador'),
            Tab(icon: Icon(Icons.dashboard_customize_rounded), text: 'QDC'),
            Tab(icon: Icon(Icons.people_alt_outlined), text: 'Clientes'),
            Tab(icon: Icon(Icons.inventory_2_outlined), text: 'Itens'),
            Tab(icon: Icon(Icons.receipt_long_rounded), text: 'Orçamento'),
            Tab(icon: Icon(Icons.ev_station_outlined), text: 'Wallbox'),
            Tab(icon: Icon(Icons.menu_book_rounded), text: 'Guia 25'),
          ],
        ),
      ),
      body: Stack(
        children: [
          const Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: CircuitPainter(opacity: .13, seed: 19),
                ),
              ),
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: TabBarView(
                controller: _tabController,
                children: [
                  _dimensionerView(),
                  _qdcView(),
                  ClientsPage(
                    data: _data,
                    onQuote: _openBudget,
                    onWallbox: () => _tabController.animateTo(_wallboxTab),
                  ),
                  ItemsPage(data: _data),
                  BudgetPage(
                    data: _data,
                    onSettings: _openSettings,
                    materialSources: _materialSources,
                  ),
                  WallboxPage(data: _data, onQuote: _openBudget),
                  const ResidentialGuidePage(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dimensionerView() {
    return ListView(
      key: const PageStorageKey('dimensioner-scroll'),
      padding: const EdgeInsets.all(16),
      children: [
        _heroCard(),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const ValueKey('clear-dimensioner'),
            onPressed: _loads.isEmpty && _calculation == null
                ? null
                : _clearDimensioner,
            icon: const Icon(Icons.delete_sweep_outlined),
            label: const Text('Apagar dimensionamento'),
          ),
        ),
        const SizedBox(height: 14),
        _projectCard(),
        const SizedBox(height: 14),
        _presetCard(),
        const SizedBox(height: 14),
        _builderCard(),
        const SizedBox(height: 14),
        _loadsCard(),
        if (_calculation != null) ...[
          _resultsCard(),
          const SizedBox(height: 14),
          _materialsCard(),
          const SizedBox(height: 14),
          _diagramCard(),
        ],
        const SizedBox(height: 24),
        const Text(
          'Pré-dimensionamento educacional. A execução e a conferência final devem ser feitas por profissional habilitado, conforme o projeto e as normas aplicáveis.',
          style: TextStyle(fontSize: 12, color: muted, height: 1.4),
        ),
      ],
    );
  }

  Widget _heroCard() => const TechHeader(
    icon: Icons.tune_rounded,
    label: 'Dimensionador',
    title: 'Dos aparelhos ao cabo e disjuntor',
    subtitle:
        'Lance as cargas, calcule e confira. A conta considera fator de potência, agrupamento, temperatura e queda de tensão com o cabo quente.',
  );

  Widget _projectCard() {
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(
            '1. Configuração do projeto',
            'Defina o cenário antes de lançar as cargas.',
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _projectController,
            maxLength: 180,
            decoration: const InputDecoration(labelText: 'Nome do projeto'),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth > 620;
              final width = wide
                  ? (constraints.maxWidth - 24) / 3
                  : constraints.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: width,
                    child: _dropdown<String>(
                      'Rede',
                      _network,
                      ['127/220 V', '220/380 V'],
                      _changeNetwork,
                      (v) => v,
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _dropdown<int>(
                      'Fases disponíveis',
                      _phases,
                      [1, 2, 3],
                      (v) => setState(() {
                        _phases = v ?? 2;
                        if (!_availableVoltages.contains(_voltage)) {
                          _voltage = _availableVoltages.first;
                        }
                        _calculation = null;
                      }),
                      (v) => switch (v) {
                        1 => 'Monofásico',
                        2 => 'Bifásico',
                        _ => 'Trifásico',
                      },
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _dropdown<int>(
                      'Temperatura ambiente',
                      _ambient,
                      ambientTemperatures,
                      (v) => setState(() {
                        _ambient = v ?? 30;
                        _calculation = null;
                      }),
                      (v) => '$v °C',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _dropdown<int>(
                      'Condutores por circuito',
                      _conductorsPerRun,
                      [1, 2, 3, 4, 5],
                      (v) => setState(() => _conductorsPerRun = v ?? 3),
                      (v) => v == 1 ? '1 condutor' : '$v condutores',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _dropdown<String>(
                      'Uso',
                      _place,
                      ['Residencial', 'Comercial', 'Oficina'],
                      (v) => setState(() => _place = v ?? _place),
                      (v) => v,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          _field(
            _demandFactorController,
            'Fator de demanda do alimentador (%)',
            Icons.assessment_outlined,
            onChanged: (_) => setState(() => _calculation = null),
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            hint: '100 = sem redução; confirme com a norma/concessionária',
          ),
          const SizedBox(height: 12),
          _field(
            _feederLengthController,
            'Alimentador geral (m), se souber',
            Icons.swap_vert_rounded,
            onChanged: (_) => setState(() => _calculation = null),
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            hint: 'Usado para verificar o limite orientativo de 2%',
          ),
          const SizedBox(height: 8),
          const Text(
            'O alimentador será estimado pela fase mais carregada após este fator. A demanda não substitui o critério da concessionária.',
            style: TextStyle(fontSize: 12, color: muted, height: 1.35),
          ),
          const SizedBox(height: 6),
          const Text(
            'Base: cabo de cobre com isolação de PVC em eletroduto (método B1), pelas tabelas 36, 40 e 42 da NBR 5410. Para outro cabo ou outra forma de instalar, revise com a tabela correspondente.',
            style: TextStyle(fontSize: 12, color: muted, height: 1.35),
          ),
        ],
      ),
    );
  }

  Widget _presetCard() {
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(
            'Modelos rápidos',
            'Carregue uma base e personalize os circuitos.',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: ['Casa', 'Suíte', 'Comércio', 'Escritório']
                .map(
                  (preset) => OutlinedButton.icon(
                    onPressed: () => _applyPreset(preset),
                    icon: Icon(
                      preset == 'Casa'
                          ? Icons.home_rounded
                          : Icons.business_rounded,
                      size: 17,
                    ),
                    label: Text(preset),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _builderCard() {
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(
            '2. Adicionar circuito',
            'Informe o fator de potência e o comprimento apenas quando souber o percurso.',
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth > 620;
              final width = wide
                  ? (constraints.maxWidth - 12) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: width,
                    child: _field(
                      _loadNameController,
                      'Nome do circuito',
                      Icons.label_outline_rounded,
                      hint: 'Ex.: Máquina de lavar',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _dropdown<LoadType>(
                      'Tipo de carga',
                      _loadType,
                      LoadType.values,
                      _changeLoadType,
                      loadTypeLabel,
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _field(
                      _quantityController,
                      'Quantidade',
                      Icons.format_list_numbered_rounded,
                      keyboard: TextInputType.number,
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _field(
                      _powerController,
                      'Potência por unidade (W)',
                      Icons.bolt_rounded,
                      keyboard: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _dropdown<int>(
                      'Tensão',
                      _voltage,
                      _availableVoltages,
                      (v) => setState(() => _voltage = v ?? _voltage),
                      (v) => '$v V',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _field(
                      _lengthController,
                      'Comprimento (m), se souber',
                      Icons.straighten_rounded,
                      keyboard: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      hint: 'Ex.: 18 (vazio = pendente)',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _field(
                      _powerFactorController,
                      'Fator de potência (%)',
                      Icons.speed_rounded,
                      keyboard: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      hint: 'Ex.: 95 ou 0,95',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _dropdown<int>(
                      'Circuitos no mesmo eletroduto',
                      _groupingCircuits,
                      groupingOptions,
                      (value) => setState(
                        () => _groupingCircuits = value ?? _groupingCircuits,
                      ),
                      groupingLabel,
                    ),
                  ),
                ],
              );
            },
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _applyGrouping,
            onChanged: (value) => setState(() => _applyGrouping = value),
            title: const Text(
              'Aplicar fator Fg neste trecho',
              style: TextStyle(fontWeight: FontWeight.w700, color: ink),
            ),
            subtitle: Text(
              _applyGrouping
                  ? 'Tabela 42: ${groupingLabel(_groupingCircuits)} > Fg ${numberPt(groupingFactorFor(_groupingCircuits))}.'
                  : 'Conduíte exclusivo: Fg = 1,00. Use somente se todo o trecho for exclusivo.',
              style: const TextStyle(fontSize: 12, color: muted),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _loadType == LoadType.specific || _loadType == LoadType.tue
                  ? yellowTint
                  : greenTint,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  _loadType == LoadType.specific || _loadType == LoadType.tue
                      ? Icons.info_outline_rounded
                      : Icons.check_circle_outline_rounded,
                  color:
                      _loadType == LoadType.specific ||
                          _loadType == LoadType.tue
                      ? yellow
                      : green,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _loadType == LoadType.specific || _loadType == LoadType.tue
                        ? 'TUE permite registrar cargas dedicadas, como chuveiro, forno ou torneira. Para carga puramente resistiva, o FP usual é 100%; motores exigem avaliação própria.'
                        : 'A corrente usa potência, tensão e fator de potência deste circuito. Comprimento vazio deixa a queda de tensão como pendência.',
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _addLoad,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Adicionar circuito'),
              style: FilledButton.styleFrom(
                backgroundColor: green,
                foregroundColor: navy,
                padding: const EdgeInsets.symmetric(vertical: 15),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _loadsCard() {
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(
            '3. Circuitos lançados',
            '${_loads.length} circuito(s) no projeto',
          ),
          const SizedBox(height: 12),
          if (_loads.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Text(
                  'Nenhum circuito lançado ainda.',
                  style: TextStyle(color: muted),
                ),
              ),
            )
          else
            ..._loads.asMap().entries.map(
              (entry) => _loadTile(entry.key, entry.value),
            ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _calculate,
              icon: const Icon(Icons.calculate_rounded),
              label: const Text('Dimensionar projeto'),
              style: FilledButton.styleFrom(
                backgroundColor: blue,
                foregroundColor: navy,
                padding: const EdgeInsets.symmetric(vertical: 15),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _loadTile(int index, LoadItem load) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pale,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: line),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: navy,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: Text(
                'Q${index + 1}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  load.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                Text(
                  '${loadTypeLabel(load.type)}  •  ${load.quantity} x ${numberPt(load.power, 0)} W  •  ${load.voltage} V',
                  style: const TextStyle(fontSize: 12, color: muted),
                ),
                Text(
                  _groupingDescription(load),
                  style: const TextStyle(fontSize: 11, color: muted),
                ),
              ],
            ),
          ),
          _powerFactorTag(load.powerFactor),
          IconButton(
            key: ValueKey('edit-load-$index'),
            tooltip: 'Editar circuito',
            onPressed: () => _editLoad(index),
            icon: const Icon(Icons.edit_outlined, color: blue),
          ),
          IconButton(
            onPressed: () => _removeLoad(index),
            icon: const Icon(Icons.delete_outline_rounded, color: danger),
          ),
        ],
      ),
    );
  }

  Widget _resultsCard() {
    final calculation = _calculation!;
    final totalPower = calculation.circuits.fold<double>(
      0,
      (sum, item) => sum + item.totalPower,
    );
    final maxPhase = calculation.phaseLoads.values.fold<double>(
      0,
      (sum, item) => sum > item ? sum : item,
    );
    final minPhase = calculation.phaseLoads.values.fold<double>(
      double.infinity,
      (min, item) => min < item ? min : item,
    );
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(
            'Resultado do dimensionamento',
            'Revise os critérios antes de executar.',
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _metric(
                'Potência instalada',
                '${numberPt(totalPower, 0)} W',
                Icons.bolt_rounded,
              ),
              _metric(
                'Alimentador (demanda)',
                '${numberPt(calculation.feederCurrent, 1)} A',
                Icons.speed_rounded,
              ),
              _metric(
                'Maior fase',
                '${numberPt(maxPhase, 1)} A',
                Icons.balance_rounded,
              ),
              if (calculation.phaseLoads.length > 1)
                _metric(
                  'Desbalanceamento',
                  '${numberPt(maxPhase - minPhase, 1)} A',
                  Icons.compare_arrows_rounded,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Distribuição: ${calculation.phaseLoads.entries.map((e) => 'F${e.key} ${numberPt(e.value, 1)} A').join('  •  ')}  •  demanda ${numberPt(calculation.demandFactor * 100, 0)}%',
            style: const TextStyle(fontSize: 12, color: muted),
          ),
          const SizedBox(height: 8),
          if (calculation.feederConductor == null)
            const Notice(
              'Nenhum cabo e disjuntor da lista atendem ao alimentador. É caso de projeto: não use este resultado.',
              color: danger,
            )
          else ...[
            Text(
              'Alimentador em eletroduto próprio: cabo de ${_sectionLabel(calculation.feederConductor!.section)} mm² e geral de ${calculation.feederBreaker} A. O padrão de entrada segue a tabela da Cemig.',
              style: const TextStyle(fontSize: 13, color: ink, height: 1.35),
            ),
            if (calculation.feederVoltageDropPercent != null)
              Text(
                'Queda no alimentador: ${numberPt(calculation.feederVoltageDropPercent!, 1)}% (${numberPt(calculation.feederVoltageDropVolts!, 1)} V). Limite orientativo de 2%.',
                style: TextStyle(
                  fontSize: 13,
                  color: calculation.feederVoltageDropPercent! <= 2
                      ? green
                      : danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                _tabController.animateTo(1);
                _buildPanel();
              },
              icon: const Icon(Icons.dashboard_customize_rounded),
              label: const Text('Montar o quadro com estes circuitos'),
            ),
          ),
          const SizedBox(height: 14),
          ...calculation.circuits.map(_resultTile),
        ],
      ),
    );
  }

  Widget _resultTile(CircuitResult result) {
    final adequate =
        result.conductorAdequate &&
        result.voltageDropAdequate &&
        result.designCurrent <= result.breaker;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: adequate ? greenTint : redTint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: adequate ? green : danger),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Q${result.index}  ${result.load.name}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ),
              _powerFactorTag(result.load.powerFactor),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _resultPill(
                'Cabo',
                '${_sectionLabel(result.conductor.section)} mm²',
              ),
              _resultPill(
                'DJ',
                result.breaker > 0
                    ? '${result.breaker} A curva ${result.breakerCurve}'
                    : 'Nenhum atende',
              ),
              _resultPill('Polos', '${result.poles}P'),
              _resultPill('Fase', result.phase),
              _resultPill('Projeto', '${numberPt(result.designCurrent, 1)} A'),
              _resultPill(
                "I' / Iz",
                "${numberPt(result.fictitiousCurrent, 1)} / ${numberPt(result.conductor.capacity, 1)} A",
              ),
              _resultPill(
                'Fg × Ft',
                '${numberPt(result.groupingFactor, 2)} × ${numberPt(result.temperatureFactor, 2)}',
              ),
              _resultPill(
                'Agrupamento',
                result.load.applyGrouping
                    ? groupingLabel(result.load.groupingCircuits)
                    : 'Exclusivo',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${numberPt(result.totalPower, 0)} W em ${result.load.voltage} V  •  ${numberPt(result.current, 1)} A com FP ${numberPt(result.load.powerFactor * 100, 0)}%  •  ${result.load.length > 0 ? '${numberPt(result.load.length, 0)} m' : 'comprimento pendente'}',
            style: const TextStyle(fontSize: 12, color: muted),
          ),
          if (result.raisedByVoltageDrop)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text(
                'O cabo subiu para ${_sectionLabel(result.conductor.section)} mm² por causa da queda de tensão nos ${numberPt(result.load.length, 0)} m.',
                style: const TextStyle(fontSize: 13, color: blue),
              ),
            ),
          if (!result.conductorAdequate)
            const Padding(
              padding: EdgeInsets.only(top: 7),
              child: Text(
                "Atenção: Ib/(Fg × Ft) supera Iz ou a capacidade corrigida do cabo. Revise agrupamento, método e seção.",
                style: TextStyle(
                  fontSize: 12,
                  color: danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (result.voltageDropPercent != null && !result.voltageDropAdequate)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text(
                'Queda de tensão ${numberPt(result.voltageDropPercent!, 1)}% (${numberPt(result.voltageDropVolts!, 1)} V): acima do limite de 4% do circuito.',
                style: const TextStyle(
                  fontSize: 12,
                  color: danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (result.highVoltageRecommendation)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text(
                'Recomendação: cargas térmicas elevadas em 127 V exigem cabos de grande bitola e sobrecarregam uma única fase. Sugere-se a ligação em 220 V (Fase-Fase) para reduzir a corrente nominal e equilibrar o quadro. Para ${numberPt(result.totalPower, 0)} W, são aproximadamente ${numberPt(result.totalPower / 127, 1)} A em 127 V contra ${numberPt(result.totalPower / 220, 1)} A em 220 V.',
                style: const TextStyle(
                  fontSize: 12,
                  color: yellow,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (result.kitchenServiceWarning)
            const Padding(
              padding: EdgeInsets.only(top: 7),
              child: Text(
                'Atenção: a NBR 5410 recomenda circuitos terminais independentes para cozinha/copa e área de serviço/lavanderia; evite agrupá-los em um único circuito de TUG.',
                style: TextStyle(
                  fontSize: 12,
                  color: yellow,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (result.tugSplitRecommendation)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text(
                'Aviso: Este circuito requer condutor de ${_sectionLabel(result.conductor.section)} mm² devido ao agrupamento no eletroduto. Avalie desmembrar a carga e revisar o agrupamento de cada trecho; recalcule os novos circuitos antes de adotar 2,5 mm².',
                style: const TextStyle(
                  fontSize: 12,
                  color: yellow,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (result.needsDr)
            const Padding(
              padding: EdgeInsets.only(top: 7),
              child: Text(
                'Prever avaliação de DR conforme o ambiente, circuito e projeto.',
                style: TextStyle(
                  fontSize: 12,
                  color: ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _materialsCard() {
    final materials = _dimensionerMaterials();
    final totals = <String, double>{};
    for (final m in materials) {
      totals.update(m.name, (n) => n + m.quantity, ifAbsent: () => m.quantity);
    }
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(
            'Lista preliminar de materiais',
            'Só entra no orçamento se você mandar. Cabos: percurso × $_conductorsPerRun condutores.',
          ),
          const SizedBox(height: 10),
          for (final entry in totals.entries)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.check_circle_outline_rounded,
                color: green,
                size: 20,
              ),
              title: Text(entry.key, style: const TextStyle(fontSize: 13)),
              trailing: Text(
                '${quantityPt(entry.value)} ${materials.firstWhere((m) => m.name == entry.key).unit}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
        ],
      ),
    );
  }

  Widget _diagramCard() {
    final calculation = _calculation!;
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(
            'Diagrama funcional',
            'Resumo visual para conferência do quadro.',
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: navy,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'REDE ${_network.toUpperCase()}  >  DISJUNTOR GERAL  >  BARRAMENTO',
                  style: const TextStyle(
                    color: yellow,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Divider(color: Colors.white24, height: 22),
                ...calculation.circuits.map(
                  (result) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '${result.phase}  -- Q${result.index} ${result.breaker} A/${result.poles}P -- ${result.load.name}  [${_sectionLabel(result.conductor.section)} mm²]',
                      style: const TextStyle(
                        color: Colors.white,
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _qdcView() {
    return ListView(
      key: const PageStorageKey('qdc-scroll'),
      padding: const EdgeInsets.all(16),
      children: [
        _introBanner(
          Icons.dashboard_customize_rounded,
          'Montador de QDC',
          'Desenhe o quadro',
          'Monte peça por peça ou parta dos circuitos calculados. O desenho fica salvo.',
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const ValueKey('clear-qdc'),
            onPressed: _qdcDesign.devices.isEmpty && _qdcDesign.wires.isEmpty
                ? null
                : _clearQdc,
            icon: const Icon(Icons.delete_sweep_outlined),
            label: const Text('Apagar QDC'),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          key: const ValueKey('build-panel'),
          onPressed: _buildPanel,
          icon: const Icon(Icons.auto_fix_high),
          label: const Text('Montar com os circuitos calculados'),
        ),
        const SizedBox(height: 12),
        _card(
          _dropdown<String>(
            'Tamanho do QDC',
            _qdcSize,
            ['12 módulos', '24 módulos'],
            (value) => setState(() => _qdcSize = value ?? _qdcSize),
            (value) => value,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            '$_qdcModules módulos de proteção desenhados. '
            '${_qdcModules > (_qdcSize == '12 módulos' ? 12 : 24) ? 'Atenção: o quadro selecionado é menor que a montagem; ajuste o quadro e o orçamento.' : 'Conferir reserva e dimensões reais do fabricante.'}',
            style: TextStyle(
              fontSize: 12,
              color: _qdcModules > (_qdcSize == '12 módulos' ? 12 : 24)
                  ? yellow
                  : muted,
            ),
          ),
        ),
        const SizedBox(height: 14),
        _card(
          QdcEditor(
            design: _qdcDesign,
            catalog: qdcCatalog,
            onAddBudget: _openBudget,
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _openBudget,
          icon: const Icon(Icons.receipt_long),
          label: const Text('Ir para o orçamento'),
        ),
      ],
    );
  }

  Widget _diagnosticView() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _introBanner(
          Icons.health_and_safety_rounded,
          'Verificações e diagnóstico',
          'Investigue pelo sintoma',
          'Use os sintomas para organizar a investigação. Segurança vem antes de qualquer medição.',
        ),
        const SizedBox(height: 14),
        ...symptomGuides.map(
          (guide) => Card(
            margin: const EdgeInsets.only(bottom: 10),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
              side: const BorderSide(color: line),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 6,
              ),
              leading: CircleAvatar(
                backgroundColor: panelHigh,
                foregroundColor: blue,
                child: Icon(guide.icon),
              ),
              title: Text(
                guide.title,
                style: const TextStyle(fontWeight: FontWeight.w800, color: ink),
              ),
              subtitle: Text(guide.hint, style: const TextStyle(color: muted)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: Text(guide.title)),
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: _diagnosticDetail(guide),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _diagnosticDetail(SymptomGuide guide) {
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(guide.icon, color: blue),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  guide.title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            guide.description,
            style: const TextStyle(color: muted, height: 1.45),
          ),
          const SizedBox(height: 14),
          _miniHeading('Possíveis causas'),
          ...guide.causes.map(
            (item) => _checkLine(item, Icons.help_outline_rounded),
          ),
          const SizedBox(height: 8),
          _miniHeading('O que observar'),
          ...guide.checks.map(
            (item) => _checkLine(item, Icons.check_circle_outline_rounded),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: yellowTint,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              guide.nextStep,
              style: const TextStyle(
                color: ink,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _guideView() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _introBanner(
          Icons.menu_book_rounded,
          'Apostila rápida',
          'Conceitos sem enrolação',
          'Um resumo para acompanhar o dimensionamento e conversar com o profissional responsável.',
        ),
        const SizedBox(height: 14),
        _guideCard(
          '1. Comece pelas cargas',
          'Liste iluminação, tomadas, chuveiro, motores, ar-condicionado e demais equipamentos. Registre potência, tensão, quantidade e comprimento do circuito.',
        ),
        _guideCard(
          '2. Fator de potência por circuito',
          'Informe o FP da carga: 100% é uma referência para carga puramente resistiva, como chuveiro; motores e equipamentos podem exigir outro valor. O campo não é uma margem genérica.',
        ),
        _guideCard(
          '3. Cabo e disjuntor',
          'A corrente de projeto considera potência, tensão, quantidade e fator de potência. O app calcula I\' = Ib/(Fg × Ft), compara com Iz orientativo e também verifica queda de tensão quando o comprimento é informado.',
        ),
        _guideCard(
          '4. Fases, curva e proteção',
          'Cargas 127 V são distribuídas entre as fases para reduzir o desequilíbrio; cargas fase-fase usam disjuntor bipolar. Curva B fica reservada às cargas resistivas; curva C é usada para motores, eletrodomésticos e TUGs.',
        ),
        _guideCard(
          '5. Proteções e quadro',
          'A lista sugere IDR 30 mA para avaliação dos circuitos aplicáveis e DPS Classe II. Confira aterramento, separação de neutro e proteção, identificação e compatibilidade com o esquema da instalação.',
        ),
        _guideCard(
          '6. Checklist antes de executar',
          'Confira tensão disponível, seção dos cabos, aperto dos bornes, continuidade do condutor de proteção, isolação, identificação dos circuitos e funcionamento dos dispositivos de proteção.',
        ),
        const SizedBox(height: 8),
        const Text(
          'Problemas reais e soluções',
          style: TextStyle(
            fontSize: 20,
            color: ink,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Abra cada caso para entender o sintoma, a causa mais comum e a correção adequada.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 10),
        ...practicalCases.map(_caseCard),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: navy,
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Text(
            'A instalação elétrica deve ser projetada, executada e verificada por pessoa qualificada, seguindo a documentação do projeto e as normas aplicáveis. Em caso de dúvida, não improvise.',
            style: TextStyle(
              color: Colors.white,
              height: 1.45,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _guideCard(String title, String body) {
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: ink,
            ),
          ),
          const SizedBox(height: 7),
          Text(body, style: const TextStyle(color: muted, height: 1.45)),
        ],
      ),
    );
  }

  Widget _caseCard(PracticalCase item) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: line),
      ),
      child: ExpansionTile(
        leading: CircleAvatar(
          backgroundColor: item.icon == Icons.whatshot_rounded
              ? redTint
              : panelHigh,
          foregroundColor: item.icon == Icons.whatshot_rounded ? danger : blue,
          child: Icon(item.icon, size: 20),
        ),
        title: Text(
          item.title,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: ink,
            fontSize: 14,
          ),
        ),
        subtitle: Text(
          item.scene,
          style: const TextStyle(color: muted, fontSize: 11, height: 1.25),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          _caseText('Causa provável', item.cause),
          _caseText('Solução adequada', item.solution),
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: yellowTint,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Text(
              'Atenção: ${item.warning}',
              style: const TextStyle(
                color: ink,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _caseText(String label, String body) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: ink,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            body,
            style: const TextStyle(color: muted, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _introBanner(IconData icon, String label, String title, String body) =>
      TechHeader(icon: icon, label: label, title: title, subtitle: body);

  Widget _card(Widget child) => Card(
    margin: EdgeInsets.zero,
    elevation: 0,
    color: panel,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: line),
    ),
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );

  Widget _cardTitle(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: ink,
        ),
      ),
      const SizedBox(height: 3),
      Text(subtitle, style: const TextStyle(fontSize: 12, color: muted)),
    ],
  );

  Widget _field(
    TextEditingController controller,
    String label,
    IconData icon, {
    String? hint,
    TextInputType? keyboard,
    ValueChanged<String>? onChanged,
  }) => TextField(
    controller: controller,
    onChanged: onChanged,
    keyboardType: keyboard,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, size: 20),
    ),
  );

  Widget _dropdown<T>(
    String label,
    T selected,
    List<T> values,
    ValueChanged<T?> onChanged,
    String Function(T) labelBuilder,
  ) {
    return DropdownButtonFormField<T>(
      initialValue: selected,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.arrow_drop_down_circle_outlined, size: 20),
      ),
      items: values
          .map(
            (value) => DropdownMenuItem<T>(
              value: value,
              child: Text(labelBuilder(value)),
            ),
          )
          .toList(),
      onChanged: onChanged,
    );
  }

  Widget _powerFactorTag(double factor) {
    final isUnit = factor >= .99;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: isUnit ? greenTint : yellowTint,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        'FP ${numberPt(factor * 100, 0)}%',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: isUnit ? green : yellow,
        ),
      ),
    );
  }

  Widget _metric(String label, String value, IconData icon) => Container(
    width: 158,
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: pale,
      borderRadius: BorderRadius.circular(13),
      border: Border.all(color: line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: blue, size: 20),
        const SizedBox(height: 8),
        Text(
          value,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 11, color: muted)),
      ],
    ),
  );

  Widget _resultPill(String label, String value) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
    decoration: BoxDecoration(
      color: panel,
      borderRadius: BorderRadius.circular(9),
    ),
    child: RichText(
      text: TextSpan(
        style: const TextStyle(fontSize: 12, color: muted),
        children: [
          TextSpan(
            text: '$label  ',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          TextSpan(
            text: value,
            style: const TextStyle(color: ink, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    ),
  );

  Widget _miniHeading(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w800, color: ink),
    ),
  );

  Widget _checkLine(String text, IconData icon) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: green),
        const SizedBox(width: 7),
        Expanded(
          child: Text(text, style: const TextStyle(color: muted, height: 1.3)),
        ),
      ],
    ),
  );
}

/// Mostra se está tudo salvo. Só chama atenção quando há problema.
class _SaveBadge extends StatelessWidget {
  const _SaveBadge({required this.data, this.cloud, required this.onSettings});
  final AppData data;
  final CloudSync? cloud;
  final VoidCallback onSettings;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([data.state, cloud]),
    builder: (context, _) {
      final state = data.state.value, c = cloud;
      final (icon, color, text) = switch (state) {
        SaveState.saved when c != null && c.notices.isNotEmpty => (
          Icons.cloud_outlined,
          yellow,
          c.notices.first,
        ),
        SaveState.saved || SaveState.saving when c != null => (
          switch (c.status) {
            CloudStatus.synced => Icons.cloud_done_outlined,
            CloudStatus.signedOut ||
            CloudStatus.offline => Icons.cloud_off_outlined,
            CloudStatus.failed => Icons.error_outline,
            _ => Icons.cloud_sync_outlined,
          },
          switch (c.status) {
            CloudStatus.synced => green,
            CloudStatus.signedOut || CloudStatus.failed => yellow,
            _ => muted,
          },
          cloudStatusText(c),
        ),
        SaveState.saved => (
          Icons.save_outlined,
          green,
          'Tudo salvo neste aparelho.',
        ),
        SaveState.saving => (Icons.sync, muted, 'Salvando...'),
        SaveState.failed => (
          Icons.error_outline,
          danger,
          'Não consegui salvar. Confira o espaço do aparelho; toque para tentar de novo.',
        ),
        SaveState.conflict => (
          Icons.error_outline,
          danger,
          'O app está aberto em outra janela com mudanças mais novas. Feche esta e abra de novo para não perder nada.',
        ),
      };
      return IconButton(
        key: const ValueKey('save-state'),
        tooltip: text,
        onPressed: () {
          if (state == SaveState.failed) data.flush();
          if (c != null && (!c.signedIn || c.notices.isNotEmpty)) {
            return onSettings();
          }
          c?.sync(force: true);
          notify(context, text);
        },
        icon: Icon(icon, color: color, size: 21),
      );
    },
  );
}
