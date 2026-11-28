# Índice da documentação

- [README](../README.md): como rodar, endereços, credenciais, mapa dos artefatos e decisões.
- [AGENTS.md](../AGENTS.md): porta de entrada dos agentes (comandos, regras e mapa).
- [Desafio](challenge.md): enunciado original, com o Fluxo do avaliador.
- [PRD](PRD.md): produto, features, provê/consome, grafo de dependências, waves, critérios de aceite e fora de escopo.
- [Arquitetura compartilhada](specs/ARQUITETURA.md): decisões que valem para todas as features.
- [Estado das features](state.json): status e relatório mais recente de cada feature.
- [Tasks](tasks/README.md): uma task por feature, em [`pending/`](tasks/pending/) e [`done/`](tasks/done/).
- [Pontos em aberto](pontos-em-aberto.md): resumo para revisão humana, desvios da spec e decisões tomadas na implementação, por feature.

## Features

Cada pasta tem `spec.md`, `plano.md`, `contrato.md` e `relatorios/` (relatórios de avaliação, imutáveis depois de commitados).

| ID | Feature | Spec | Plano | Contrato | Relatórios |
|---|---|---|---|---|---|
| F01 | Fundação e harness | [spec](specs/F01-fundacao-harness/spec.md) | [plano](specs/F01-fundacao-harness/plano.md) | [contrato](specs/F01-fundacao-harness/contrato.md) | [relatorios/](specs/F01-fundacao-harness/relatorios/) |
| F02 | Contas e acesso | [spec](specs/F02-contas-acesso/spec.md) | [plano](specs/F02-contas-acesso/plano.md) | [contrato](specs/F02-contas-acesso/contrato.md) | [relatorios/](specs/F02-contas-acesso/relatorios/) |
| F03 | Eventos e vitrine | [spec](specs/F03-eventos-vitrine/spec.md) | [plano](specs/F03-eventos-vitrine/plano.md) | [contrato](specs/F03-eventos-vitrine/contrato.md) | [relatorios/](specs/F03-eventos-vitrine/relatorios/) |
| F04 | Compra, vagas e gateway | [spec](specs/F04-compra-gateway/spec.md) | [plano](specs/F04-compra-gateway/plano.md) | [contrato](specs/F04-compra-gateway/contrato.md) | [relatorios/](specs/F04-compra-gateway/relatorios/) |
| F05 | API de parceiros | [spec](specs/F05-api-parceiros/spec.md) | [plano](specs/F05-api-parceiros/plano.md) | [contrato](specs/F05-api-parceiros/contrato.md) | [relatorios/](specs/F05-api-parceiros/relatorios/) |
| F06 | Check-in | [spec](specs/F06-check-in/spec.md) | [plano](specs/F06-check-in/plano.md) | [contrato](specs/F06-check-in/contrato.md) | [relatorios/](specs/F06-check-in/relatorios/) |
| F07 | Cancelamento de evento | [spec](specs/F07-cancelamento/spec.md) | [plano](specs/F07-cancelamento/plano.md) | [contrato](specs/F07-cancelamento/contrato.md) | [relatorios/](specs/F07-cancelamento/relatorios/) |
| F08 | Painel do evento | [spec](specs/F08-painel/spec.md) | [plano](specs/F08-painel/plano.md) | [contrato](specs/F08-painel/contrato.md) | [relatorios/](specs/F08-painel/relatorios/) |
| F09 | Integração e fluxo do avaliador | [spec](specs/F09-integracao/spec.md) | [plano](specs/F09-integracao/plano.md) | [contrato](specs/F09-integracao/contrato.md) | [relatorios/](specs/F09-integracao/relatorios/) |

## Wave paralela (W5)

F05, F06, F07 e F08 foram implementadas ao mesmo tempo, em branches e worktrees separados, e integradas por PRs: [#1 F06](https://github.com/ralphsbaesso/mba-ia-desafio-catacra/pull/1), [#2 F07](https://github.com/ralphsbaesso/mba-ia-desafio-catacra/pull/2), [#3 F08](https://github.com/ralphsbaesso/mba-ia-desafio-catacra/pull/3) e [#4 F05](https://github.com/ralphsbaesso/mba-ia-desafio-catacra/pull/4).
