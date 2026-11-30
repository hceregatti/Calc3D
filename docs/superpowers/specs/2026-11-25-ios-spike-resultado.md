# Resultado do spike do iCloud Drive (iPhone real)

Data: 2026-11-25. Responsável pelo teste: o dono do projeto, no próprio iPhone, com Apple ID gratuito (Personal Team).

## Resultado

**Funcionou.** O dono relatou que o spike funcionou no iPhone: o app conseguiu acessar a pasta do iCloud Drive escolhida pelo seletor de pastas e ler/gravar o arquivo de teste.

## O que este resultado cobre e o que não cobre

- Cobre: a premissa central do projeto, de que um app com Apple ID gratuito, sem entitlement de iCloud, acessa uma pasta do iCloud Drive por bookmark com escopo de segurança e `NSFileCoordinator`.
- Não foi medido (o dono informou só "funcionou"): atraso de propagação entre Mac e iPhone, comportamento com arquivo ainda não baixado e validade do bookmark após reabrir o app. Esses pontos voltam a ser verificados no teste real da sincronização (Task 18, Step 5).

## Decisão

Seguir com o plano (Tasks 11 em diante liberadas).
