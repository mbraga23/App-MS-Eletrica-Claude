# MS Elétrica

Aplicativo em Flutter para Android e navegador local da **MS Elétrica & Tech**. Reúne o dimensionamento preliminar de circuitos, a montagem visual do quadro de distribuição, a conferência de Wallbox e os orçamentos em PDF.

**Versão 2.0.1** · Idioma português do Brasil · Valores em reais

| Início | Clientes | Orçamento | Wallbox | QDC |
| --- | --- | --- | --- | --- |
| ![Início](docs/inicio.png) | ![Clientes](docs/clientes.png) | ![Orçamento](docs/proposta.png) | ![Wallbox](docs/wallbox.png) | ![QDC](docs/qdc.png) |

As telas acima usam dados de demonstração.

## Como funciona

- **Clientes:** cadastro com situação (Primeiro contato, Só fiz orçamento, Falta fechar, Fechado, Concluído, Não fechou), busca e histórico.
- **Orçamento:** começa vazio. Cada item é lançado por quem usa e pode ficar guardado em **Meus itens**. Separa material de mão de obra, calcula Pix, débito e parcelas e mostra custo e sobra só na tela, nunca no PDF. Materiais do dimensionamento ou do quadro só entram quando a pessoa pede, e sem preço.
- **Wallbox:** conferência do circuito com as tabelas 36, 37, 40 e 42 da NBR 5410, itens de campo, ensaios e fotos. O que não foi medido sai como “não realizado”. Não é laudo.
- **Dimensionador e QDC:** continuam onde a pessoa parou.
- **Ajustes:** dados da empresa, taxas, condições e **backup**.

### Onde ficam os dados

Tudo é salvo sozinho **no próprio aparelho**: arquivos do app no Android, IndexedDB no navegador. Celular e computador não se sincronizam; para levar de um para o outro, use o backup em Ajustes. Desinstalar o app ou limpar os dados do navegador apaga tudo, então guarde backups fora do aparelho. O arquivo de backup contém dados de clientes: não o coloque neste repositório.

O identificador interno `br.com.mseletrica.eletrodimensiona2` e a porta 28418 vêm do nome antigo do app (EletroDimensiona). Não os altere: é por eles que o aparelho encontra os dados já salvos.

## Executar no computador

Ambiente testado com Flutter 3.44.4, Dart 3.12.2 e Node.js 24. Para compilar o aplicativo Android, instale também o SDK Android e o JDK compatível com o Gradle do projeto.

```sh
git clone https://github.com/mbraga23/App-MS-Eletrica-Claude.git
cd App-MS-Eletrica-Claude
flutter pub get
flutter build web --release --no-web-resources-cdn
node servidor.mjs
```

Abra [o app local](http://127.0.0.1:28418/). No Windows, também é possível abrir **Abrir MS Elétrica.cmd**. O atalho compila a versão web se ela ainda não existir. Depois de alterar o código, execute a compilação novamente.

O servidor atende apenas ao computador local. A compilação inicial pode baixar dependências. Depois dela, o servidor entrega os arquivos, as fontes e o mecanismo de renderização da própria máquina. A consulta de referências externas exige internet.

### Percentuais da empresa

O acréscimo sobre o material e a estimativa de deslocamento não ficam no código. O acréscimo pode ser preenchido em **Ajustes**. Para que já venham preenchidos na compilação, crie `config.local.json` na raiz do projeto; esse arquivo é ignorado pelo Git:

```json
{"MS_MARKUP": 0, "MS_TRAVEL": 0}
```

O atalho do Windows e `tool/android.ps1` usam o arquivo quando ele existe. Em outros casos, acrescente `--dart-define-from-file=config.local.json` ao comando de compilação.

## Android

```sh
flutter pub get
flutter build apk --release
```

O arquivo é gerado em `build/app/outputs/flutter-apk/app-release.apk`. O projeto usa a assinatura de desenvolvimento para testes. Para distribuir uma versão de produção, configure a assinatura de distribuição e mantenha as chaves fora do repositório.

Em pastas do Windows que contêm o caractere `&`, os scripts do Gradle podem interpretar parte do caminho como um comando. Nesse caso, use o PowerShell.

```powershell
.\tool\android.ps1
```

O script compila em uma pasta temporária e copia o APK para `output/MS-Eletrica-2.0.1.apk`. A saída mostra o diretório temporário utilizado.

## Verificação

```sh
flutter analyze
flutter test
```

Os testes incluem edição de circuitos, proteção, capacidade dos trilhos, desenho e conexão de fios, gravação e recuperação dos dados, backup, tabelas da norma, valores decimais, PDFs, campos inválidos e navegação entre as guias. Os documentos sintéticos gerados pelos testes ficam em `output/pdf/`.

## Escopo técnico

O dimensionamento e a ficha de recarga servem para **triagem e registro**. A montagem do QDC é ilustrativa. Os resultados exigem conferência do responsável técnico antes da execução. A ficha não autoriza energização.

Na tela de Wallbox, o cálculo considera potência ativa de entrada, fator de potência de deslocamento e alimentação em corrente alternada. No caso trifásico, considera carga equilibrada. A comparação usa a maior corrente entre a estimativa e a corrente de placa informada. A queda cobre somente o trecho lançado. Os limites do projeto, fatores de correção e parâmetros do condutor devem corresponder ao equipamento e ao método reais.

As verificações de corrente são parciais. O responsável deve confirmar, entre outros aspectos, proteção diferencial, aterramento, curto-circuito, atuação e seletividade, requisitos do fabricante e exigências aplicáveis da distribuidora e dos órgãos locais. Consulte a edição vigente das normas pertinentes no [catálogo ABNT](https://www.abntcatalogo.com.br/) e as [normas de conexão da Cemig](https://www.cemig.com.br/normas-tecnicas/normas-tecnicas-de-conexao/).

O guia de instalações elétricas da Schneider Electric descreve [recarga de veículos](https://www.electrical-installation.org/enwiki/EV_charging_-_electrical_installation_design), [coordenação de proteção](https://www.electrical-installation.org/enwiki/Practical_values_for_a_protective_scheme) e [queda de tensão](https://www.electrical-installation.org/enwiki/Calculation_of_voltage_drop_in_steady_load_conditions).

## Estrutura

| Caminho | Finalidade |
| --- | --- |
| `lib/main.dart` | Navegação e dimensionamento |
| `lib/qdc/` | Editor visual, peças, fios e trilhos |
| `lib/wallbox/` | Entradas, verificações e ficha de campo |
| `lib/client/`, `lib/budget/` | Cadastro, itens e proposta |
| `lib/data/` | Modelos, gravação no aparelho e backup |
| `lib/norm/` | Tabelas da NBR 5410 e queda de tensão |
| `lib/ui/`, `lib/settings/` | Visual e ajustes |
| `lib/export/` | Fontes incorporadas e saída dos PDFs |
| `lib/guide/` | Guia de consulta |
| `test/` | Testes automatizados |

As fontes Roboto e Chakra Petch são distribuídas com as licenças incluídas ([Roboto](fonts/roboto_license.txt), [Chakra Petch](fonts/chakrapetch-OFL.txt)). Os documentos de atendimento, chaves, configurações locais, caches e arquivos de compilação ficam fora do controle de versão.


A versão web inclui [Noto Sans](web/fallback/notosans/OFL.txt) e [Noto Sans Symbols](web/fallback/notosanssymbols/OFL.txt) para exibir caracteres adicionais sem buscar fontes da internet.
