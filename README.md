# Catraca

Venda de ingressos para eventos pequenos (shows em bar, workshops, meetups): vitrine, compra pela vitrine e por uma API de parceiros, gateway de pagamento simulado, check-in na porta, cancelamento de evento e painel do organizador.

> Agentes: a porta de entrada é o [AGENTS.md](AGENTS.md).

## Detalhes do projeto

**Propósito.** O organizador cria e publica eventos com lotação e preço; o participante cria a própria conta e compra pela vitrine; um parceiro externo compra pela API com uma chave. Cada compra nasce pendente, ocupa vaga e é respondida sem esperar o gateway, que confirma ou recusa depois. Na página de gestão de cada evento o organizador edita, publica, faz o check-in pelo código do ingresso, cancela (estornando confirmados e cancelando pendentes) e acompanha o painel. As regras R01 a R13 do [brief](docs/challenge.md) valem também quando as features se encontram: o que é vendido pela API conta no painel, no check-in e no cancelamento, e a lotação nunca é ultrapassada, nem sob compras simultâneas.

**Stack.**

- Ruby 3.4.13 e Rails 8.1 (monolito com views ERB e Hotwire, sem build de JavaScript).
- PostgreSQL 19.
- Solid Queue (jobs) rodando dentro do Puma, no mesmo banco da aplicação.
- Autenticação nativa do Rails 8 (`has_secure_password`, sessão em cookie assinado).
- Minitest, RuboCop (`rubocop-rails-omakase`) e Brakeman.
- Docker Compose com dois serviços: `db` (postgres:19) e `web` (Rails).

## Como rodar

**Pré-requisitos:** Linux ou macOS (no Windows, WSL) com Docker (Compose v2), Git e `bash`. Nenhum comando exige Ruby no host; Node.js e `curl` só são usados em verificações opcionais dos contratos. A porta 3000 precisa estar livre (ou use `WEB_PORT=<porta>`).

```bash
git clone https://github.com/ralphsbaesso/mba-ia-desafio-catacra.git
cd mba-ia-desafio-catacra
./bin/up       # constrói a imagem, sobe db e web, cria o banco, migra e roda a seed; volta com tudo saudável
./bin/down     # derruba tudo o que a subida iniciou (mantém os dados; --volumes apaga o banco)
./bin/gates    # RuboCop, Brakeman e toda a suíte de testes (não depende do produto no ar)
```

Outros comandos:

| Comando | O que faz |
|---|---|
| `./bin/test [caminhos]` | Roda os testes (todos ou os caminhos dados) no banco `catraca_test`. |
| `./bin/burst [rodadas]` | Com o produto no ar: rajada de 30 compras simultâneas pela API em um evento novo de lotação 5, por rodada (padrão 5). Exige exatamente 5 × `202` e 25 × `409` por rodada e os 5 ingressos confirmados; ao final cancela os eventos que criou. |
| `./bin/down --volumes` | Derruba e apaga o volume do Postgres. |

O produto sobe no modo padrão: gateway simulado com os atrasos reais do brief (2 a 5 s e 30 a 40 s), sem `.env` e sem nenhuma chave de pagamento.

## Endereços

| Nome | Endereço |
|---|---|
| Produto (`$WEB`) | `http://localhost:3000` |
| API de parceiros (`$API`) | `http://localhost:3000` (rotas sob `/api/partner`) |
| Health check | `http://localhost:3000/up` |

```bash
export WEB=http://localhost:3000 API=http://localhost:3000 KEY=catraca-partner-key-dev
curl -s -H "X-Api-Key: $KEY" "$API/api/partner/events"
```

Se a porta 3000 estiver ocupada, `WEB_PORT=<porta> ./bin/up` sobe o produto em `http://localhost:<porta>`, e `$WEB` e `$API` passam a usar essa porta.

**Id do evento** (`$E1`, `$E3`, `$E4`…): é o campo `id` da listagem `GET $API/api/partner/events`, aparece como "ID do evento" na página de gestão e é o último trecho da URL dessa página (`$WEB/organizer/events/evt_…`).

## Credenciais

Contas criadas pela seed (que roda a cada subida e pode rodar de novo sem erro):

| Perfil | E-mail | Senha |
|---|---|---|
| Organizador A | `organizador.a@catraca.test` | `catraca123` |
| Organizador B | `organizador.b@catraca.test` | `catraca123` |
| Participante da seed | `participante@catraca.test` | `catraca123` |

Chave de parceiro (cabeçalho `X-Api-Key`): `catraca-partner-key-dev`.

Valores válidos só para o ambiente local. Participantes novos se cadastram pela interface (`/registration/new`).

## Mapa dos artefatos

| Artefato | Caminho |
|---|---|
| PRD (features, provê/consome, grafo, waves, critérios de aceite e fora de escopo) | [docs/PRD.md](docs/PRD.md) |
| Enunciado do desafio | [docs/challenge.md](docs/challenge.md) |
| Arquitetura compartilhada | [docs/specs/ARQUITETURA.md](docs/specs/ARQUITETURA.md) |
| Arquivo de estado (status e relatório mais recente de cada feature) | [docs/state.json](docs/state.json) |
| Tasks (uma por feature) | [docs/tasks/](docs/tasks/) |
| Dúvidas e pontos em aberto | [docs/pontos-em-aberto.md](docs/pontos-em-aberto.md) |
| Índice da documentação | [docs/INDEX.md](docs/INDEX.md) |
| Guia dos agentes (comandos, regras e mapa) | [AGENTS.md](AGENTS.md) |

Uma pasta por feature, com spec, plano, contrato e relatórios de avaliação:

| ID | Feature | Spec | Plano | Contrato | Relatórios |
|---|---|---|---|---|---|
| F01 | Fundação e harness | [spec](docs/specs/F01-fundacao-harness/spec.md) | [plano](docs/specs/F01-fundacao-harness/plano.md) | [contrato](docs/specs/F01-fundacao-harness/contrato.md) | [relatorios/](docs/specs/F01-fundacao-harness/relatorios/) |
| F02 | Contas e acesso | [spec](docs/specs/F02-contas-acesso/spec.md) | [plano](docs/specs/F02-contas-acesso/plano.md) | [contrato](docs/specs/F02-contas-acesso/contrato.md) | [relatorios/](docs/specs/F02-contas-acesso/relatorios/) |
| F03 | Eventos e vitrine | [spec](docs/specs/F03-eventos-vitrine/spec.md) | [plano](docs/specs/F03-eventos-vitrine/plano.md) | [contrato](docs/specs/F03-eventos-vitrine/contrato.md) | [relatorios/](docs/specs/F03-eventos-vitrine/relatorios/) |
| F04 | Compra, vagas e gateway | [spec](docs/specs/F04-compra-gateway/spec.md) | [plano](docs/specs/F04-compra-gateway/plano.md) | [contrato](docs/specs/F04-compra-gateway/contrato.md) | [relatorios/](docs/specs/F04-compra-gateway/relatorios/) |
| F05 | API de parceiros | [spec](docs/specs/F05-api-parceiros/spec.md) | [plano](docs/specs/F05-api-parceiros/plano.md) | [contrato](docs/specs/F05-api-parceiros/contrato.md) | [relatorios/](docs/specs/F05-api-parceiros/relatorios/) |
| F06 | Check-in | [spec](docs/specs/F06-check-in/spec.md) | [plano](docs/specs/F06-check-in/plano.md) | [contrato](docs/specs/F06-check-in/contrato.md) | [relatorios/](docs/specs/F06-check-in/relatorios/) |
| F07 | Cancelamento de evento | [spec](docs/specs/F07-cancelamento/spec.md) | [plano](docs/specs/F07-cancelamento/plano.md) | [contrato](docs/specs/F07-cancelamento/contrato.md) | [relatorios/](docs/specs/F07-cancelamento/relatorios/) |
| F08 | Painel do evento | [spec](docs/specs/F08-painel/spec.md) | [plano](docs/specs/F08-painel/plano.md) | [contrato](docs/specs/F08-painel/contrato.md) | [relatorios/](docs/specs/F08-painel/relatorios/) |
| F09 | Integração e fluxo do avaliador | [spec](docs/specs/F09-integracao/spec.md) | [plano](docs/specs/F09-integracao/plano.md) | [contrato](docs/specs/F09-integracao/contrato.md) | [relatorios/](docs/specs/F09-integracao/relatorios/) |

O relatório mais recente de cada feature é o apontado em [docs/state.json](docs/state.json).

**Wave paralela (W5).** F05, F06, F07 e F08 foram implementadas ao mesmo tempo, cada uma em sua branch e seu worktree separados (com projeto Compose e porta próprios), e integradas à `main` por merge commit dos PRs:

| PR | Feature | Branch |
|---|---|---|
| [#1](https://github.com/ralphsbaesso/mba-ia-desafio-catacra/pull/1) | F06 — Check-in | `feat/f06-check-in` |
| [#2](https://github.com/ralphsbaesso/mba-ia-desafio-catacra/pull/2) | F07 — Cancelamento de evento | `feat/f07-cancelamento` |
| [#3](https://github.com/ralphsbaesso/mba-ia-desafio-catacra/pull/3) | F08 — Painel do evento | `feat/f08-painel` |
| [#4](https://github.com/ralphsbaesso/mba-ia-desafio-catacra/pull/4) | F05 — API de parceiros | `feat/f05-api-parceiros` |

## Decisões

**Stack e por quê.** Rails 8 em monolito entrega com pouco código o que o brief pede (contas com sessão, formulários, páginas server-side, jobs) e mantém regra de negócio e telas no mesmo lugar, o que facilita para agentes acompanharem o efeito de uma mudança. PostgreSQL dá o bloqueio pessimista de linha (`SELECT ... FOR UPDATE`) e transações confiáveis, base de R07. O Solid Queue guarda a fila no mesmo Postgres e roda dentro do Puma, então o produto inteiro são dois containers (`db` e `web`), sem Redis nem processo de worker separado. Tudo em Docker Compose porque a máquina do avaliador só tem Docker, Git e Node.js.

**R07 sob concorrência.** A compra (`Tickets::Purchase`, a mesma operação na vitrine e na API) roda em transação com bloqueio pessimista da linha do evento (`SELECT ... FOR UPDATE`); dentro do bloqueio, reconta as vagas ocupadas (pendentes mais confirmados) e só então grava o ingresso. Compras do mesmo evento ficam serializadas e nunca passam da lotação; edição de lotação e cancelamento usam o mesmo bloqueio. Como foi provado: teste com 30 threads reais contra o Postgres (`test/services/tickets/purchase_concurrency_test.rb`), `./bin/burst` repetido contra o produto no ar em eventos novos e a rajada literal do passo 15 do Fluxo do avaliador; os relatórios de avaliação registram as medições. Detalhes em [docs/specs/ARQUITETURA.md](docs/specs/ARQUITETURA.md).

**Resposta assíncrona do gateway.** `PaymentGateway::Simulated` decide aprovação e atraso pelo final do cartão (sorteado na metade inferior de cada faixa do brief, para absorver a latência do Solid Queue). A compra enfileira `GatewayResponseJob.set(wait: atraso)` **dentro da mesma transação** que cria o ingresso pendente: como a fila está no mesmo banco, ingresso e job são gravados juntos ou nenhum dos dois, e a resposta HTTP sai na hora (`202` na API, redirecionamento para "Meus ingressos" na vitrine). Quando o job roda, a transição é condicional (`UPDATE ... WHERE status = 'pending'`): só um ingresso ainda pendente vira confirmado ou recusado, por isso uma resposta que chega depois do cancelamento não muda nada (R11). O job tem novas tentativas curtas, e uma tarefa recorrente recusa pendentes órfãos depois de 180 s, liberando a vaga. Nos testes, `GATEWAY_DELAY_SCALE=0` e o teste decide quando cada resposta chega executando o job daquele ingresso; o modo padrão usa os atrasos reais.

**Avaliação isolada do implementador.** Cada feature foi implementada por um agente a partir da task, da spec, do plano e do contrato, e avaliada por outro agente, de contexto novo (sem o histórico da implementação), que exercitou o contrato da feature contra o produto no ar no commit avaliado. O avaliador escreve um relatório novo em `docs/specs/<feature>/relatorios/AAAA-MM-DD-HHMM-<sha>.md` com data, commit, ferramenta, modelo e veredito por item com evidência; relatório commitado nunca é alterado (item reprovado gera correção e uma nova rodada, em arquivo novo), e `docs/state.json` aponta para o mais recente em commit separado. Além disso, um painel de QA de revisores somente-leitura revisou o código de cada feature antes do fechamento. Ao final, o Fluxo do avaliador inteiro foi automatizado (`test/integration/evaluator_flow_test.rb`, dentro de `./bin/gates`) e executado à mão contra a `main`, a partir de um clone limpo e com os tempos reais do gateway.

## Sobre este repositório

Este repositório é a entrega de um desafio de curso: MBA em Engenharia de Software com IA, módulo "Desenvolvimento em modo agente". O produto, as specs e os relatórios foram produzidos por agentes de código seguindo o enunciado em [docs/challenge.md](docs/challenge.md). A documentação completa está indexada em [docs/INDEX.md](docs/INDEX.md).
