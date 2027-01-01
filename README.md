# MS Elétrica

Aplicativo em Flutter para Android e navegador local da **MS Elétrica & Tech**. Reúne o dimensionamento preliminar de circuitos, a montagem visual do quadro de distribuição, a conferência de Wallbox e os orçamentos em PDF.

**Versão 2.4.0** · Idioma português do Brasil · Valores em reais

| Início | Clientes | Orçamento | Wallbox | QDC |
| --- | --- | --- | --- | --- |
| ![Início](docs/inicio.png) | ![Clientes](docs/clientes.png) | ![Orçamento](docs/proposta.png) | ![Wallbox](docs/wallbox.png) | ![QDC](docs/qdc.png) |

As telas acima usam dados de demonstração.

## Como funciona

- **Clientes:** cadastro com situação (Primeiro contato, Só fiz orçamento, Falta fechar, Fechado, Concluído, Não fechou), busca e histórico.
- **Itens:** cadastro de materiais e serviços, com custo, acréscimo e preço. Mudar um item vale para os próximos orçamentos, não para os que já existem.
- **Orçamento:** começa vazio. É só marcar os itens do cadastro e pôr a quantidade, ou lançar material e mão de obra na hora, com quantas linhas quiser (por cômodo, por exemplo). Separa material de mão de obra, calcula Pix, débito e parcelas e mostra custo e sobra só na tela, nunca no PDF. Depois do serviço, recebe o gasto real e as horas para mostrar a sobra de verdade. Materiais do dimensionamento ou do quadro só entram quando a pessoa pede, e sem preço.
- **Wallbox:** conferência do circuito com as tabelas 36, 37, 40 e 42 da NBR 5410, itens de campo, ensaios e fotos. O que não foi medido sai como “não realizado”. Não é laudo.
- **Dimensionador e QDC:** continuam onde a pessoa parou.
- **Ajustes:** conta da nuvem, dados da empresa, taxas, condições e **backup**.

### Onde ficam os dados

Tudo é salvo sozinho **no próprio aparelho**: arquivos do app no Android, IndexedDB no navegador. Quem entra na conta, em Ajustes, tem os mesmos clientes, itens, orçamentos, conferências, fotos e ajustes em todos os aparelhos. O dimensionamento e o quadro abertos continuam sendo de cada aparelho. Sem a conta, desinstalar o app ou limpar os dados do navegador apaga tudo, então guarde backups fora do aparelho. O arquivo de backup contém dados de clientes: não o coloque neste repositório.

O identificador interno `br.com.mseletrica.eletrodimensiona2` e a porta 28418 vêm do nome antigo do app (EletroDimensiona). Não os altere: é por eles que o aparelho encontra os dados já salvos.

### Nuvem

É opcional e usa um projeto do [Supabase](https://supabase.com/). `nuvem/001_base.sql` cria as tabelas, as regras de acesso e o histórico num projeto vazio. A conta é criada no painel do Supabase, em Authentication, e o banco aceita uma só.

- O aparelho é a cópia de trabalho. Sem internet nada para; o envio acontece quando ela volta.
- Mudanças em campos diferentes do mesmo registro se juntam. Se o mesmo campo mudou nos dois lados, o app guarda as duas versões e avisa.
- Apagar esconde o registro na nuvem, e cada alteração guarda a versão anterior em `interno.historico`.
- O esquema `analise` traz clientes e orçamentos prontos para consulta em SQL. Ele e o histórico não são expostos na internet.

### Claude, ChatGPT e Antigravity

Servidor MCP para uma IA consultar, cadastrar, alterar e apagar o que está na nuvem, em nome do dono da conta.

- `nuvem/002_claude.sql`: tudo o que a IA altera ou apaga guarda a versão anterior, que ela mesma sabe trazer de volta.
- `nuvem/003_outras_ias.sql`: o histórico diz qual IA mexeu.
- `nuvem/mcp/`: a função do Supabase (`mcp`, com `verify_jwt` desligado, porque ela mesma confere o acesso).
- `nuvem/autorizar.html`: a tela de autorização, em `http://127.0.0.1:28418/oauth/consent`. Precisa do app aberto neste computador e só aceita devolver o acesso a esses três.

No painel do Supabase, em Authentication: ligar o OAuth Server e o registro dinâmico de clientes, com Site URL `http://127.0.0.1:28418` e caminho de autorização `/oauth/consent`. No Claude, adicionar um conector personalizado com o endereço `https://<projeto>.supabase.co/functions/v1/mcp`.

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

### Percentuais da empresa e endereço da nuvem

O acréscimo sobre o material e a estimativa de deslocamento não ficam no código. O acréscimo pode ser preenchido em **Ajustes**. Para que já venham preenchidos na compilação, crie `config.local.json` na raiz do projeto; esse arquivo é ignorado pelo Git:

```json
{
  "MS_MARKUP": 0,
  "MS_TRAVEL": 0,
  "MS_CLOUD_URL": "https://SEU-PROJETO.supabase.co",
  "MS_CLOUD_KEY": "chave publicável do projeto"
}
```

Sem as duas últimas linhas, o app funciona só no aparelho. Use a chave publicável, nunca a secreta: o que entra na compilação pode ser lido por quem tiver o app.

O atalho do Windows e `tool/android.ps1` usam o arquivo quando ele existe. Em outros casos, acrescente `--dart-define-from-file=config.local.json` ao comando de compilação.

### Site

`node tool/site.mjs` gera em `build/site` a versão para hospedagem estática (Cloudflare Pages), com os cabeçalhos de segurança em `_headers`. O comando não publica nada. Essa versão é pública, então leva só o endereço e a chave publicável da nuvem, nunca os percentuais. Ela abre apenas a tela de entrada, mostra os dados depois do login e limpa o navegador ao sair da conta. A tela que autoriza assistentes (`/oauth/consent`) continua só no programa do PC.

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

O script compila em uma pasta temporária e copia o APK para `output/MS-Eletrica-2.4.0.apk`. A saída mostra o diretório temporário utilizado.

## Verificação

```sh
flutter analyze
flutter test
```

Os testes incluem edição de circuitos, proteção, capacidade dos trilhos, desenho e conexão de fios, gravação e recuperação dos dados, backup, sincronização entre dois aparelhos, tabelas da norma, valores decimais, PDFs, campos inválidos e navegação entre as guias. Os documentos sintéticos gerados pelos testes ficam em `output/pdf/`.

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
| `lib/cloud/`, `nuvem/` | Conta, sincronização e banco |
| `lib/norm/` | Tabelas da NBR 5410 e queda de tensão |
| `lib/ui/`, `lib/settings/` | Visual e ajustes |
| `lib/export/` | Fontes incorporadas e saída dos PDFs |
| `lib/guide/` | Guia de consulta |
| `test/` | Testes automatizados |

As fontes Roboto e Chakra Petch são distribuídas com as licenças incluídas ([Roboto](fonts/roboto_license.txt), [Chakra Petch](fonts/chakrapetch-OFL.txt)). Os documentos de atendimento, chaves, configurações locais, caches e arquivos de compilação ficam fora do controle de versão.


A versão web inclui [Noto Sans](web/fallback/notosans/OFL.txt) e [Noto Sans Symbols](web/fallback/notosanssymbols/OFL.txt) para exibir caracteres adicionais sem buscar fontes da internet.
