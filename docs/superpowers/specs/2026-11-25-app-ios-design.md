# App iOS (iPhone) do Calc3D: design

Data: 2026-11-25. Status: aguardando aprovação.

## Intenção e por quê

O dono usa o Calc3D no Mac para calcular o custo de peças impressas em 3D, montar orçamentos e consultar o
catálogo de modelos. Na rua ele nem sempre tem o computador, e precisa **de todas as funções da versão desktop**
no iPhone: calcular uma peça na hora, montar e enviar um orçamento ao cliente, ver o catálogo e o estoque de filamento.
Os dados precisam ser os mesmos nos dois aparelhos.

Referência funcional: **o app macOS** (README, seção "Telas"). Referência visual: o **design system** já usado em
`Sources/Calc3D/Views/Theme.swift` e `web/src/design-system.css` (neutro/minimalista, terracota `#C2410C` claro e
`#F2784B` escuro, claro/escuro/automático, raios 8/10/16, cartões com borda fina e sem sombra).

## Objetivos

- App nativo para iPhone (SwiftUI, iOS 17+) com **paridade funcional** com o Mac: Início, Calcular peça, Peças,
  Filamentos, Catálogo, Orçamentos (com PDF), Parâmetros fixos, Personalizar orçamento, modo claro/escuro.
- Mesmo design system, com os mesmos tokens de cor, raios e botões do Mac.
- **Sincronização automática entre Mac e iPhone** pela pasta compartilhada que o usuário já escolhe para o
  Catálogo (iCloud Drive, Dropbox, Drive), sem conta paga de desenvolvedor.
- Regras de negócio e testes existentes (`Calc3DCore`) continuam a fonte única do cálculo.

## Não objetivos

- iPad com layout próprio (roda como iPhone ampliado; um layout de iPad fica para depois).
- App Store/TestFlight na primeira versão (instala no iPhone do dono com Apple ID gratuito).
- CloudKit / iCloud nativo (exigiria conta paga e assinar o Mac com certificado; pode substituir o motor de
  sincronização depois, sem refazer as telas).
- Mudar as fórmulas de custo ou a aparência do Mac.

## Anti-objetivos (seria falha mesmo funcionando)

- Perder ou sobrescrever dados do Mac ou do iPhone por conflito de sincronização.
- O iPhone parecer um app diferente do Mac (outras cores, outro vocabulário).
- Quebrar o app do Mac, o `make test`, o `make dmg` ou as releases existentes.

## Restrições

- **Este Mac só tem as Command Line Tools; o Xcode completo é necessário** para compilar e testar o iOS (simulador e
  aparelho). Instalá-lo é pré-requisito da implementação, não do design.
- O projeto é SwiftPM puro, sem `.xcodeproj`. Um app iOS precisa de um projeto Xcode (ou gerado por XcodeGen)
  que dependa do pacote.
- O Mac é assinado ad-hoc e não é notarizado; não pode depender de entitlement de iCloud.
- Hoje os dados do Mac ficam em `UserDefaults` (JSON versionado) e as imagens em `Application Support/Calc3D/Images`.
- Código do Mac depende de AppKit em ponto de contato com o `ViewModels`, `ImageStore`, `ProposalPDFExporter`,
  `CatalogThumbnail`, `Slicer` e `Theme`.

## Abordagens consideradas

1. **App nativo SwiftUI reaproveitando o `Calc3DCore` (escolhida pelo dono).** Telas refeitas para toque; Catálogo
   completo com Arquivos, Quick Look e menu Compartilhar. Exige Xcode.
2. Web embrulhada com Capacitor: reaproveita a web, mas o Catálogo não existe lá, exigiria plugins nativos e
   parece um site. Descartada.
3. PWA no Safari: sem Xcode, mas sem pasta compartilhada fixa nem "abrir no fatiador", e o iOS pode apagar os
   dados. Não cumpre "todas as funções". Descartada.

Sincronização, escolhida pelo dono: **pela pasta compartilhada** (1b), em vez de iCloud/CloudKit (conta paga) ou de
backup manual.

## Arquitetura

### Pacotes e alvos

```
Calc3DCore        (existente, sem UI)          Mac + iPhone
Calc3DShared      (novo, sem AppKit/UIKit)     Mac + iPhone
  modelos de registro (peça, orçamento, perfil da empresa), view models, importação STL/3MF,
  estimativa de volume, motor de sincronização, abstração de imagem
Calc3D            (existente, macOS)           telas AppKit/SwiftUI do Mac
Calc3DiOS         (novo, projeto Xcode)        telas SwiftUI do iPhone
```

Movimento de código: `Models/`, `ViewModels/` e `Import/` (menos o que usa `NSWorkspace`/`Quick Look`) saem do alvo
do Mac para `Calc3DShared`. O que é de plataforma (painéis de arquivo, abrir em outro app, miniaturas, PDF,
cursor) vira protocolo no `Calc3DShared` com uma implementação em cada app. As imagens passam a ser `Data`/`CGImage`
no código compartilhado e `NSImage`/`UIImage` só nas telas.

### Design system no iOS

`Theme` ganha uma versão iOS com os mesmos valores hex (claro/escuro via `UIColor` dinâmico). Os mesmos estilos
(`PrimaryButtonStyle`, `SubtleLinkButtonStyle`, `card()`, `surface()`) existem no iOS, com área de toque mínima de 44 pt.
Tokens ficam em um único arquivo-fonte de valores para o Mac e o iPhone não divergirem.

### Navegação (iPhone)

Barra de abas com Início, Calcular, Peças, Orçamentos e **Mais** (Filamentos, Catálogo, Parâmetros fixos,
Personalizar orçamento, Aparência). Listas com detalhe em pilha; formulários em folhas; resultado de custo em
cartão fixo no fim do formulário de Calcular peça. Seleção múltipla de peças para gerar orçamento via modo
"Selecionar".

### Funções com equivalente no iPhone

| Mac | iPhone |
|---|---|
| Importar STL/3MF (painel de arquivo) | Seletor de documentos do iOS, mesmo leitor 3MF/STL |
| Foto da peça (arrastar) | Câmera ou Fotos |
| Catálogo: pasta, atualizar, enviar, baixar | Pasta escolhida no app Arquivos (bookmark com escopo de segurança), atualizar, enviar e salvar em Arquivos |
| Miniaturas pelo Quick Look | `QLThumbnailGenerator` do iOS, mais capa embutida no 3MF |
| Mostrar no Finder / Excluir (Lixeira) | Excluir move para "Apagados recentemente" quando a pasta permite, senão remove com confirmação |
| Abrir no Bambu Studio / Creality Print | Menu Compartilhar do arquivo (abre nos apps de fatiamento instalados) |
| PDF do orçamento (`NSSavePanel`) | PDF gerado no aparelho, enviado pelo menu Compartilhar |
| Atalhos de teclado | Não se aplica |
| Atualização do app pelo GitHub | Não se aplica (instalação pelo Xcode) |

## Sincronização pela pasta compartilhada

Escopo: peças, orçamentos, filamentos, parâmetros fixos, perfil da empresa e imagens (logo e fotos).

- Dentro da pasta do Catálogo, o app cria `Calc3D-Sync/` com: `parts/`, `quotes/`, `filaments/`, `images/` (um
  arquivo por registro, nome = UUID) e `settings.json`, `company.json`. O Catálogo ignora essa pasta.
- Cada registro ganha `updatedAt` e `deviceId`. **Última edição vence, por registro** (não por arquivo inteiro), então
  editar peças diferentes no Mac e no iPhone não conflita.
- Excluir grava uma lápide (`deleted: true`, `updatedAt`), para que a exclusão chegue ao outro aparelho. Lápides
  antigas (> 90 dias) são limpas.
- Gravação atômica (arquivo temporário e troca) com `NSFileCoordinator`, que o iCloud Drive e o Dropbox respeitam.
- Arquivos da nuvem ainda não baixados são pedidos e a sincronização reaparece quando chegam; a tela mostra
  "sincronizando…" e a data da última sincronização.
- Sincroniza ao abrir o app, ao voltar para o primeiro plano e depois de cada alteração (debounce curto). Não há
  sincronização em segundo plano na primeira versão.
- O que fica **só no aparelho** (não sincroniza): modo de aparência, a pasta escolhida, o `deviceId`.
- **Baixa de estoque de filamento** é gravada como valor absoluto do rolo (última edição vence). Duas baixas
  simultâneas em aparelhos diferentes podem perder uma; é um risco aceito na primeira versão e aparece no aviso
  do app.
- A primeira vez: se a pasta já tem `Calc3D-Sync/`, o app mescla com os dados locais por UUID (o mais recente de
  cada registro vence); se não, publica os dados locais. Antes da primeira mesclagem, o app grava um backup JSON
  local dos dados.
- O Mac ganha o mesmo motor de sincronização (e um item de menu/aba em Parâmetros fixos para ligar e ver o estado),
  a partir do mesmo código de `Calc3DShared`.

## Persistência no iPhone

Mesmo formato JSON versionado do Mac, guardado no `Application Support` do app (não `UserDefaults`, por causa do
tamanho), e imagens em `Application Support/Images`, redimensionadas como no Mac (produto 1200 px, logo 800 px).

## Testes e verificação

- Testes do `Calc3DCore` continuam passando; `make test` segue funcionando sem Xcode para o núcleo.
- Testes novos do `Calc3DShared` (sem UI): mesclagem de sincronização (última edição, lápides, primeira mesclagem,
  arquivo corrompido), serialização compatível com os registros atuais do Mac.
- Teste de unidade do iOS no simulador e uma verificação manual por aba do que o README descreve para o Mac.
- Compatibilidade de dados: os registros que hoje existem no Mac precisam abrir no app novo sem perda.

## O que fica para quem for construir

- Formato exato dos arquivos de sincronização e do `deviceId`.
- Geração do projeto Xcode (à mão ou XcodeGen) e a estrutura de pastas final.
- Como quebrar as telas do iPhone (componentes), desde que sigam o design system e a navegação acima.
- Ordem de entrega (sugestão: núcleo compartilhado → telas sem catálogo → catálogo → sincronização → PDF).
- Nome, ícone e identificador do app (`Bundle ID`).
- Ajustes de layout do iPhone que não mudem o conteúdo das telas.

## Decisões do dono

- Abordagem nativa SwiftUI reaproveitando o `Calc3DCore`; aceita instalar o Xcode.
- Paridade com todas as funções do Mac.
- Sincronização automática pela pasta compartilhada (1b), sem conta paga, **no iCloud Drive** (único serviço suportado na primeira versão; Dropbox/Drive podem funcionar, mas não são garantidos).

## Chamadas minhas (a confirmar na leitura)

- Distribuição inicial só no iPhone do dono, com Apple ID gratuito (o dono ainda não respondeu).
- **Registros e `updatedAt`:** peças (`ProposalRecord`), orçamentos (`QuoteRecord`) e filamentos (`Filament`) já têm
  `UUID` estável. O `updatedAt` e o `deviceId` entram em um invólucro de sincronização, sem mudar os tipos
  atuais, então os dados existentes abrem sem perda. Registros antigos entram com `updatedAt` = data da primeira
  sincronização. Se o mesmo UUID existir nos dois lados com conteúdo diferente nessa primeira mesclagem, **os dois
  são mantidos** (a cópia vira "nome (cópia)"), nunca se sobrescreve.
- Baixa de estoque ao aprovar um orçamento conta como edição do filamento (atualiza `updatedAt`).
- **`settings.json` e `company.json`**: mesclados **campo a campo**, cada campo com seu próprio `updatedAt`, para
  que editar a empresa num aparelho e os parâmetros no outro não se sobrescrevam.
- **Mac continua com `UserDefaults` como fonte de verdade** e espelha para `Calc3D-Sync/`; o iPhone idem com seus
  arquivos locais. Assim o Mac não regride.
- **Refatoração do Mac mínima:** extrair para `Calc3DShared` só o necessário, dentro do mesmo `Package.swift`
  (adicionando `.iOS(.v17)`), e o projeto Xcode do iPhone consome o pacote local. `make test`, `make dmg` e os
  workflows precisam continuar passando a cada passo.
- **Pasta de sincronização:** por padrão é a pasta do Catálogo, mas pode ser outra, escolhida separadamente em
  cada aparelho (o caminho do Mac e o bookmark do iPhone são locais). A sincronização funciona sem usar o Catálogo.
- **PDF:** mesmo conteúdo e mesma estrutura de página do Mac; o desenho é portado de AppKit para CoreGraphics/CoreText
  compartilhado, sem exigir idêntico ao pixel.
- Relógios: vale o horário do aparelho (sem relógio lógico). Lápides são mantidas 90 dias; um aparelho offline por
  mais tempo pode ressuscitar um registro apagado, e o app avisa nesse caso.
- **Primeiro passo da implementação:** um teste mínimo (spike) de ler e gravar na pasta compartilhada pelo iPhone com
  Apple ID gratuito, antes de construir telas; é o ponto de parada se não funcionar.
