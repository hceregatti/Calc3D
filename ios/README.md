# Calc3D para iPhone

Projeto Xcode gerado com XcodeGen a partir de `ios/project.yml` (o `.xcodeproj` nao e versionado).

## Gerar o projeto

```sh
export IOS_TEAM_ID=<id>   # Team ID do seu Apple ID (Xcode > Settings > Accounts)
make ios-project
open ios/Calc3DiOS.xcodeproj
```

Outros alvos: `make ios-build` (simulador) e `make ios-test`. O simulador vem de `IOS_SIM` (padrao `iPhone 17e`): `make ios-test IOS_SIM="iPhone 17"`.

`make ios-shared-test` roda a suite do `Calc3DShared` (mesmos fontes de `Tests/Calc3DSharedTests`) na runtime do iOS; so os 2 testes que leem arquivos do repositorio por `#filePath` ficam apenas no macOS.

## Rodar no iPhone (Apple ID gratuito)

1. Conecte o iPhone ao Mac e ative o Modo Desenvolvedor: Ajustes > Privacidade e Seguranca > Modo Desenvolvedor (o aparelho reinicia).
2. No Xcode, abra o projeto, selecione o alvo `Calc3DiOS` > Signing & Capabilities, marque "Automatically manage signing" e escolha seu Team (Apple ID pessoal).
3. Escolha o iPhone como destino e rode (Cmd+R).
4. No iPhone: Ajustes > Geral > VPN e Gerenciamento de Dispositivo > confie no perfil de desenvolvedor do seu Apple ID e abra o app de novo.
5. Com Apple ID gratuito o app expira em 7 dias; rode de novo pelo Xcode para renovar.

## Verificacao manual do spike (iCloud Drive)

1. No app, toque em "Escolher pasta" e escolha uma pasta do **iCloud Drive**.
2. "Gravar teste" no iPhone; no Mac confirme `~/Library/Mobile Documents/com~apple~CloudDocs/.../Calc3D-Sync/spike.json` e meça o atraso.
3. Regrave `spike.json` no Mac; no iPhone toque "Ler teste" (inclusive com o arquivo ainda nao baixado: o app informa o placeholder e inicia o download; leia de novo).
4. Mate e reabra o app e leia de novo, para validar o bookmark guardado.
5. Registre o resultado (funcionou/nao, atrasos, erros com dominio/codigo) em `docs/superpowers/specs/2026-11-25-ios-spike-resultado.md`.
