# App iOS: checklist de paridade com o Mac

Uma linha por tela e ação do README (seções "Telas", "Catálogo" e "Importar STL e 3MF").

- **Estado**: *feito* (igual ao Mac), *feito diferente* (mesmo resultado, jeito próprio do iPhone) ou *ausente*.
- **Testes automáticos**: cobertos por testes (`make test`, `make ios-shared-test`, `make ios-test`).
- **iPhone real**: preenchido por quem testar no aparelho. **Nada abaixo foi testado num iPhone real ainda**: o desenvolvimento
  foi verificado por testes automáticos e por capturas do simulador, que não aceita toques por linha de comando.
  Marque `ok` ou descreva o problema.

Última atualização do estado: 2026-11-29 (branch `feat/app-ios`).

| # | Tela / ação | Estado | Testes automáticos | iPhone real |
|---|---|---|---|---|
| **Início** | | | | |
| 1 | Atalhos (calcular peça, novo orçamento, peças, parâmetros) | feito | não (tela) | pendente |
| 2 | Números gerais (peças, orçamentos, aguardando, cálculo em andamento) | feito | parcial (`proposalsTotal`) | pendente |
| 3 | Peças e orçamentos recentes abrem o item | feito | não (tela) | pendente |
| **Calcular peça** | | | | |
| 4 | Campos: nome, peso, tempo, peças por mesa, preparação, pós-processamento, insumos, margem, desperdício | feito | `CalculateFlowTests` | pendente |
| 5 | Resultado: preço sugerido, indicadores, gráfico de composição (8 cores) | feito | `calculatorMatchesMacFormulaForSampleJob` | pendente |
| 6 | Filamento da biblioteca / padrão dos parâmetros | feito | `PartsAndFilamentsTests` | pendente |
| 7 | Foto da peça | feito diferente (biblioteca/câmera, sem arrastar) | `savePartAddsToHistoryWithPhoto` | pendente |
| 8 | Salvar peça | feito | `savePartAddsToHistoryWithPhoto` | pendente |
| 9 | Adicionar a orçamento (novo ou existente) | feito | `addingCalculationToProposalNumbersItAndSkipsHistory` | pendente |
| 10 | Copiar resumo da peça (⇧⌘C no Mac) | feito diferente (botão "Copiar resumo") | usa `QuoteSummary` (testado no núcleo) | pendente |
| 11 | Nova peça | feito | — | pendente |
| 12 | Atalhos de teclado ⌘1…⌘8, ⌘N | ausente por natureza (iPhone não tem) | — | n/a |
| **Peças** | | | | |
| 13 | Histórico com miniatura e busca | feito | `PartsAndFilamentsTests` | pendente |
| 14 | Detalhe com parâmetros originais; renomear | feito | `useQuoteAsBaseLoadsJobIntoCalculator` | pendente |
| 15 | Seleção de várias (⌘/⇧-clique no Mac) | feito diferente (modo "Selecionar") | `generateProposalFromSelectedParts…` | pendente |
| 16 | Gerar orçamento / adicionar a orçamento existente | feito | `addPartsToExistingProposal` | pendente |
| 17 | Usar como base; excluir com confirmação | feito | `useQuoteAsBase…` | pendente |
| **Filamentos** | | | | |
| 18 | Biblioteca: preço, cor, peso restante, "Acabando" | feito | `PartsAndFilamentsTests` | pendente |
| 19 | Ficha completa (identificação, rolo, impressão, compra, observações) | feito | não (tela) | pendente |
| 20 | Filamento padrão (sincroniza preço/peso dos parâmetros) | feito | `defaultFilamentSyncsSettings` | pendente |
| 21 | Buscar na web / abrir link de compra | feito | não (abre o navegador) | pendente |
| 22 | Duplicar; excluir (peças mantêm o preço) | feito | `duplicateFilament…`, `deleteFilamentKeepsExistingParts` | pendente |
| 23 | Histórico de consumo do rolo | feito | não (tela) | pendente |
| **Catálogo** | | | | |
| 24 | Escolher pasta (qualquer serviço) e lembrar | feito | `bookmarkRoundTripResolvesFolder`, `expiredBookmarkAsksForFolderAgain` | pendente |
| 25 | Lista com miniatura, busca, atualizar; arquivos não baixados avisam | feito | `notDownloadedFileIsListedWithWarning` | pendente |
| 26 | Enviar arquivo sem sobrescrever (nome 2) | feito | `uploadNeverOverwritesAndNumbersDuplicates` | pendente |
| 27 | Imagem: capa do 3MF, senão Quick Look | feito | `embeddedThumbnailIsNilForStl` (capa real: só no aparelho) | pendente |
| 28 | Detalhe: formato, pasta, mesas, peso, tempo, filamentos, impressora/bico/camada/perfil | feito | leitura coberta em `Calc3DSharedTests` | pendente |
| 29 | Custo e preço só com peso e tempo | feito | `detailShowsPriceOnlyWhenWeightAndTimeKnown` | pendente |
| 30 | Calcular; Salvar no histórico | feito | não (tela) | pendente |
| 31 | Baixar | feito diferente (salva em Arquivos) | — | pendente |
| 32 | Excluir | feito diferente (sem Lixeira; iCloud move para "Apagados recentemente") | — | pendente |
| 33 | Abrir no fatiador (cartões Bambu Studio / Creality Print) | feito diferente (menu Compartilhar de uma cópia) | — | pendente |
| 34 | Mostrar no Finder | ausente por natureza (iPhone não tem Finder) | — | n/a |
| 35 | Catálogo ignora a pasta `Calc3D-Sync/` | feito | `listIgnoresSyncFolder` | pendente |
| **Orçamentos** | | | | |
| 36 | Fila aguardando / vencidos / vendas com totais | feito | `statusBucketsMatchMac` | pendente |
| 37 | Novo orçamento com padrões da empresa e número sequencial | feito | `newProposalUsesCompanyDefaultsAndNextNumber` | pendente |
| 38 | Editor: cliente, itens com foto/quantidade/preço, frete, desconto, condições | feito | não (tela) | pendente |
| 39 | Calcular nova peça… dentro do orçamento | feito | não (tela) | pendente |
| 40 | Adicionar do histórico… (várias) | feito | não (tela) | pendente |
| 41 | Confirmar venda / desfazer / renovar validade | feito | `confirmSale…`, `renewRestartsValidity` | pendente |
| 42 | Baixa de estoque (uma vez), estorno, aviso de falta | feito | `confirmSaleDeductsFilamentStockOnce` | pendente |
| 43 | Descartar alterações pergunta antes | feito | `unsavedDraftAsksBeforeDiscard` | pendente |
| 44 | Gerar PDF | feito diferente (menu Compartilhar, sem painel de salvar) | `exportedPDFContainsCompanyName` | pendente |
| 45 | Copiar resumo do orçamento | feito (extra do iPhone) | `summaryListsItemsAndTotal` | pendente |
| **Parâmetros fixos** | | | | |
| 46 | Todos os campos e custo da hora de máquina | feito | `machineHourCostMatchesMac` | pendente |
| 47 | Salvar explícito e indicador de alterações | feito | `settingsChangeRequiresExplicitSave` | pendente |
| 48 | Restaurar padrões (mantém moeda e unidade) | feito | `resetSettingsKeepsCurrencyAndWeightUnit` | pendente |
| 49 | Backup dos dados (só web/Windows) | ausente por natureza (a sincronização e o backup da 1ª vez cobrem) | — | n/a |
| **Personalizar orçamento** | | | | |
| 50 | Logo, empresa, contatos, rodapé, fotos no PDF | feito | não (tela) | pendente |
| 51 | Cor do PDF (seletor e `#hex`) | feito | `companyColorRejectsInvalidHex` | pendente |
| 52 | Numeração e condições padrão; restaurar condições | feito | `nextProposalNumberIncrements`, `resetCompanyDefaultsOnlyTouchesConditions` | pendente |
| 53 | Pré-visualizar PDF de exemplo | feito diferente (abre o Compartilhar, não o Preview) | — | pendente |
| **Aparência** | | | | |
| 54 | Automático / Claro / Escuro, salvo no aparelho | feito | `appearancePersists` | pendente |
| 55 | Tema terracota igual ao Mac (claro e escuro) | feito | `ThemeTokensTests` + capturas do simulador | pendente |
| 56 | Cursor de mãozinha | ausente por natureza (iPhone não tem cursor) | — | n/a |
| **PDF** | | | | |
| 57 | Mesmo conteúdo, paginação e rodapé do Mac | feito (mesmo renderer) | `ProposalPDFTests` (macOS e iOS) + comparação visual | pendente |
| **Importação STL/3MF** | | | | |
| 58 | Importar na tela Calcular (3MF fatiado, 3MF sem fatiamento, STL) | feito | `invalidImportShowsMessageAndKeepsForm`, `ImportTests`, `ZipArchiveTests` | pendente |
| 59 | Estimativa de peso por volume com aviso | feito | `ImportTests` | pendente |
| 60 | Escolha de mesa (no Catálogo) | feito | não (tela) | pendente |
| **Sincronização (novo no iPhone)** | | | | |
| 61 | Mac → iPhone e iPhone → Mac (peças, orçamentos, filamentos, parâmetros, empresa, fotos) | feito | `SyncControllerTests`, `SyncEngineTests` | pendente |
| 62 | Exclusão propaga; exclusão em massa pede confirmação | feito | `deletionOnPhonePropagates`, `SyncEngineTests` | pendente |
| 63 | Falha mantém dados locais; bookmark expirado pede a pasta | feito | `syncFailureKeepsLocalData`, `expiredBookmarkSetsFailedStatus` | pendente |
| 64 | Sincroniza ao abrir, ao voltar e 2 s após cada gravação | feito | `debounceCoalescesRapidSaves` | pendente |

## Resumo

- **Ausente de verdade (volta ao dono): nenhum.** As 4 linhas "ausente por natureza" (12, 34, 49, 56) são coisas que o iPhone não tem
  (teclado físico, Finder, cursor) ou que só existem na web/Windows.
- **Feito diferente**: 7, 10, 15, 31, 32, 33, 44, 53 (jeitos próprios do iPhone, mesmo resultado).
- **Sem testar no iPhone real**: todas. Antes de dar a paridade por fechada, passe pelas linhas marcadas "pendente", em especial:
  teclado numérico com o resultado visível (4–5), câmera e seletor de fotos (7), escolha de pasta e leitura do iCloud Drive (24–27),
  Compartilhar do PDF (44) e **a sincronização nos dois aparelhos** (61–64: peça iPhone→Mac, orçamento Mac→iPhone, exclusão, edição
  concorrente do mesmo orçamento, logo e parâmetros editados em aparelhos diferentes, modo avião e volta).
