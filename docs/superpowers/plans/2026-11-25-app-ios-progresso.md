# App iOS: ponto de retomada (atualizado em 2026-11-29)

Documento para continuar o trabalho depois de uma pausa. Leia de cima para baixo.

## Onde está tudo

- **Worktree:** `/Users/hceregatti/calc/.claude/worktrees/app-ios`, branch `feat/app-ios` (criado a partir de `chore/release-1.13.0`, commit `ec12604`). Nada foi enviado ao GitHub (sem push, sem PR).
- **Design aprovado:** `docs/superpowers/specs/2026-11-25-app-ios-design.md`
- **Plano:** `docs/superpowers/plans/2026-11-25-app-ios.md` (19 tarefas + a 4b acrescentada; a 9b está só descrita abaixo, ainda fora do plano).
- **Diário detalhado (ledger, não versionado):** `.superpowers/sdd/2026-11-25-app-ios/progress.md` dentro do worktree. Ao lado dele ficam os briefs, relatórios (`task-N-report.md`) e diffs de revisão. Esta pasta está no `.git/info/exclude` e **some se alguém rodar `git clean -fdx`**; este documento é a cópia segura do essencial.
- **Resultado do teste do iCloud Drive no iPhone:** `docs/superpowers/specs/2026-11-25-ios-spike-resultado.md` (funcionou).

## Como retomar

1. Abra uma sessão do Claude Code em `/Users/hceregatti/calc/.claude/worktrees/app-ios` (ou peça para entrar nesse worktree).
2. Peça: "continue o plano do app iOS a partir de `docs/superpowers/plans/2026-11-25-app-ios-progresso.md`, usando superpowers:subagent-driven-development".
3. A execução é por subagentes: um implementador por tarefa, depois um revisor, com ciclo de correção (máx. 5 rodadas). O ledger diz onde parou.
4. Verifique o ambiente: `xcodebuild -version` (Xcode 27.2), `which xcodegen`, `make test`, `swift build`.

## Ambiente (já configurado neste Mac)

- Xcode 27.2 ativo, runtime de simulador iOS 27.2, `xcodegen` 2.49 instalado, Apple ID adicionado no Xcode, iPhone do dono visto pelo Xcode, app de teste já rodou no iPhone com Apple ID gratuito.
- Simulador usado: `IOS_SIM ?= iPhone 17e` (no Makefile).
- Rodar testes do Mac/núcleo: `make test` (141 testes do Shared + 38 do Core na última execução). Build do iOS sem assinatura: `xcodebuild -project ios/Calc3DiOS.xcodeproj -scheme Calc3DiOS -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` (rodar `make ios-project` antes).
- Para abrir no Xcode: `ios/Calc3DiOS.xcodeproj` com o esquema **Calc3DiOS** (não abrir o `Package.swift` da raiz com destino iPhone: o alvo `Calc3D` do Mac usa AppKit e falha).
- Commits **sem** linha `Co-Authored-By` (preferência do dono). Versão: Info.plist, `web/package.json`, `windows/package.json` e tag `vX.Y.Z` (SemVer); a versão do app iOS ainda está fixa em 1.0 no `project.yml`.

## Estado das tarefas

| Tarefa | Estado | Commits |
|---|---|---|
| 1 Projeto Xcode e spike iCloud | **Concluída** (código revisado; spike funcionou no iPhone) | `181c38a`, `912fb2d` |
| 2 Alvo `Calc3DShared` + registros | Concluída | `1eaf59c` |
| 3 Stores e imagens neutros | Concluída (1 rodada de correção) | `c84a329`, `34fe0b0` |
| 4 Importação STL/3MF + `PartCalculator` | Concluída | `1396cb6` |
| 4b Leitor de ZIP em Swift puro (acrescentada: `unzip` não existe no iOS) | Concluída (1 rodada) | `9c85203`, `8a9d58a` |
| 5 Tokens do design system | Concluída | `76d743b` |
| 6 Mesclagem por registro | Concluída (1 rodada) | `58a6994`, `57e6c21` |
| 7 Mesclagem campo a campo | Concluída (1 rodada) | `6c5f16e`, `aebc59c` |
| 8 `SyncFolder` | Concluída (1 rodada) | `9acc604`, `9e36905` |
| 9 `SyncEngine` | **Concluída** (2 rodadas de correção; revisão final limpa, 51 testes do motor) | `cf7e241`, `ed15cb3`, `b15ed63` |
| 9b Testes do `Calc3DShared` no simulador iOS | **Concluída** (`make ios-shared-test`, 146 testes no iOS) | `df805ba` |
| 10 Sincronização no app Mac | **Concluída** (falta a verificação manual com GUI: ligar a sync numa pasta, ver `parts/<uuid>.json` e a lápide) | `36a67de` |
| 14 PDF compartilhado | **Concluída** (PDF do Mac idêntico antes/depois) | `48e5af1` |
| 11 Esqueleto do app iPhone | **Concluída** | `3176d9e` |
| 12 Calcular peça (iPhone) | **Concluída** (teclado, câmera, fotos e seletor de arquivos precisam de teste no iPhone real) | `be6d606` |
| 13 Peças e Filamentos (iPhone) | Pendente | |
| 15 Orçamentos (iPhone) | Pendente | |
| 16 Catálogo (iPhone) | Pendente | |
| 17 Início, Parâmetros fixos e Personalizar | Pendente | |
| 18 Sincronização no iPhone | Pendente | |
| 19 Documentação, README e checklist de paridade | Pendente | |

Ordem a partir daqui: 13 → 15 → 16 → 17 → 18 → 19 (execução inline com superpowers:executing-plans; tela do iPhone abre direto numa aba com `-calc3d.initialTab N`).

### Tarefa 9: fechada

A revisão da rodada 2 terminou limpa: a edição feita depois de uma primeira sincronização de parâmetros/perfil pulada agora sobrevive (baseline guardada no metadata), backups nunca sobrescrevem outros, metadados antigos continuam abrindo. Limitações aceitas: um campo editado e depois devolvido ao valor da baseline conta como não editado (o valor local fica só no backup); um aparelho que já tenha metadata em estado pós-skip sem baseline cai na regra do valor remoto (a edição vai para o backup).

### Tarefa 9b (a acrescentar ao plano)

Objetivo: rodar a suíte `Tests/Calc3DSharedTests` na runtime do iOS, porque o esquema do pacote SwiftPM não roda testes no simulador. Acrescentar ao `ios/project.yml` um alvo de testes que compila esses testes contra o produto `Calc3DShared`, com as fixtures como recurso, e um alvo `make ios-shared-test`. Testes que leem arquivos do repositório por `#filePath` (CSS da web, varredura de `Process()`) ficam só no macOS (`#if os(macOS)`). Cada falha no iOS é um achado real (ZIP/Compression, JSON/booleanos, `NSFileCoordinator`). Descrição completa em `.superpowers/sdd/2026-11-25-app-ios/task-9b-brief.md`.

## Decisões (rulings) que as próximas tarefas precisam respeitar

- **Desvio do spec:** o `CalculatorViewModel` do Mac **não** foi movido para `Calc3DShared`. O iPhone terá um `AppModel` próprio sobre os mesmos modelos, armazenamento e cálculo.
- **Vocabulário:** `QuoteRecord` = peça salva (aba Peças); `ProposalRecord` = orçamento. Pastas de sincronização: `parts/` e `quotes/`.
- **Contrato do `legacy`:** `legacy == true` = "este aparelho nunca publicou/mesclou o registro". O motor grava `legacy: false` em toda edição local e todo registro publicado; `SyncMerge.merge` sempre devolve `legacy: false`; conflito mantém os dois quando o conteúdo difere e pelo menos um lado é legacy.
- **Exclusões:** local apagado = id no metadata e ausente nos dados locais ⇒ lápide. Arquivo apenas "não baixado" **nunca** vira exclusão. Trava de exclusão em massa: ≥ 5 e > 50% (ou todos, se ≥ 3 conhecidos) viram aviso `massDeletionSuspected`, sem lápide; o chamador confirma com `allowMassDeletion: true`. Fluxo de confirmação (documentado em `sync`/`SyncReport`): re-executar com os **mesmos dados locais pré-sync** e o **mesmo metadata anterior**, sem persistir o primeiro relatório. Contrato do chamador: **persistir os dados antes do metadata**; se descartar o relatório, refazer com o metadata **anterior**.
- **Primeira sincronização de parâmetros/perfil:** sem histórico local, o valor remoto vence campos conflitantes; o valor local perdido vai para um backup (`backup-<data>.json` e `backup-<data>-fields.json`); baseline guardada quando a primeira sincronização é pulada.
- **Campos limpáveis:** o motor deve passar `FieldDocument.settingsClearableKeys` / `companyClearableKeys` (senão limpar o logo ou o filamento padrão nunca propaga).
- **Backup obrigatório antes da primeira sincronização;** se falhar, a sincronização aborta.
- **iCloud Drive é o único serviço suportado** na primeira versão.

## Pendências para as telas e para o produto

- **Telas de sincronização (T10 Mac e T18 iPhone) precisam mostrar com destaque:** arquivo corrompido que trava um item em todos os aparelhos; cópias de conflito do iCloud/Dropbox (`uuid 2.json`), que avisam para sempre e nunca são mescladas (precisa de uma ação para o usuário); fluxo de confirmação da exclusão em massa; avisos de estoque possivelmente divergente.
- **Observações de produto em aberto:** números de orçamento duplicados entre aparelhos offline; cópias de conflito mantêm o mesmo número; imagens apagadas localmente voltam da pasta (união, nunca apaga).
- `Catálogo` precisa **ignorar a pasta `Calc3D-Sync/`** (no Mac em T10 e no iPhone em T16).
- Quando o app iPhone existir: mover `FolderPicker`/`SpikeView` para "Mais ▸ Diagnóstico" (T11).
- Verificação manual do app Mac (`make app`, abrir, conferir peças/orçamentos/fotos com dados reais) foi pulada em T2, T3 e T4 por não haver interface nos subagentes; fazer na T10 ou no fechamento.

## Itens menores adiados (para o revisor final triar)

- T2: fixtures de compatibilidade foram geradas pelo próprio código (sem formato legado real); `@testable import` nos testes.
- T3: `moveItem`/`removeItem` com `try?`; falha de decode de um valor marca o envelope inteiro como corrompido; lock é por processo.
- T4/4b: header local do ZIP vs. nome central não conferido; CRC byte a byte lento em debug; um teste só afirma `ModelFileImportError.self`.
- T5: teste do CSS cobre só alguns tokens e só o modo claro.
- T7/T8: leitura de `readEnvelopes` sem deduplicar por id; guarda de "evicted" não é coordenada com o iCloud; `.tmp-*` órfão sem limpeza.
- T1: `Info.plist` gerado e commitado; versão 1.0 fixa; README sem `brew install xcodegen`.

## O que o dono precisa fazer / saber

- Nada obrigatório para a retomada, mas as telas do iPhone (T11 em diante) vão pedir testes no iPhone real. O app instalado com Apple ID gratuito **expira em 7 dias**: rode de novo pelo Xcode para renovar.
- Para o teste real da sincronização (T18), será preciso ter o app Mac com a sincronização ligada na **mesma pasta do iCloud Drive** do iPhone.
- Nenhuma release, tag ou push foi feito. O fechamento do trabalho (versão, PR, release) usa `superpowers:finishing-a-development-branch` e depende de decisão do dono.
