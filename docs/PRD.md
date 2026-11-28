# PRD — Catraca

Venda de ingressos para eventos pequenos (shows em bar, workshops, meetups). Este PRD traduz o brief de [challenge.md](challenge.md) em features conectadas. As regras do brief são citadas pelo identificador original, de R01 a R13.

Decisões técnicas compartilhadas por todas as features (stack, modelo de dados, rotas, nomes) ficam em [specs/ARQUITETURA.md](specs/ARQUITETURA.md).

## 1. Personas

| Persona | Como entra | O que faz |
|---|---|---|
| Visitante | sem login | vê a vitrine |
| Participante | cria a própria conta | compra ingressos e vê "Meus ingressos" |
| Organizador | conta vem da seed | cria e opera os próprios eventos |
| Parceiro | cabeçalho `X-Api-Key` | vende pela API de parceiros |

## 2. Features

| ID | Feature | Pasta |
|---|---|---|
| F01 | Fundação e harness | [specs/F01-fundacao-harness](specs/F01-fundacao-harness/) |
| F02 | Contas e acesso | [specs/F02-contas-acesso](specs/F02-contas-acesso/) |
| F03 | Eventos e vitrine | [specs/F03-eventos-vitrine](specs/F03-eventos-vitrine/) |
| F04 | Compra, vagas e gateway | [specs/F04-compra-gateway](specs/F04-compra-gateway/) |
| F05 | API de parceiros | [specs/F05-api-parceiros](specs/F05-api-parceiros/) |
| F06 | Check-in | [specs/F06-check-in](specs/F06-check-in/) |
| F07 | Cancelamento de evento | [specs/F07-cancelamento](specs/F07-cancelamento/) |
| F08 | Painel do evento | [specs/F08-painel](specs/F08-painel/) |
| F09 | Integração e fluxo do avaliador | [specs/F09-integracao](specs/F09-integracao/) |

### 2.1 Provê / Consome

| ID | Provê | Consome |
|---|---|---|
| F01 | Aplicação Rails em Docker com Postgres; comandos `bin/up`, `bin/down`, `bin/gates`; mecanismo de seed idempotente; `AGENTS.md`; layout base e página inicial | — |
| F02 | Modelo `User` com papéis `participant` e `organizer`; cadastro de participante, login e logout; `Current.user`; guardas `require_authentication` e `require_organizer`; contas da seed (organizadores A e B, participante) | F01: ambiente, seed, layout |
| F03 | Modelo `Event` com `status` (`draft`, `published`, `cancelled`), `public_id`, `capacity`, `price_cents`; escopo `Event.on_sale`; área do organizador com lista e página de gestão (com pontos de extensão para check-in, cancelamento e painel); vitrine e página pública do evento (com ponto de extensão para a compra) | F02: `require_organizer`, `Current.user`, contas da seed |
| F04 | Modelo `Ticket` com `status`, `code`, `public_id`, `price_cents`, `checked_in_at`; `Event#seats_occupied`, `Event#seats_available` e o escopo `Event.with_seat_counts`; operação `Tickets::Purchase`; gateway simulado e `GatewayResponseJob`; compra na vitrine; "Meus ingressos"; validação de lotação mínima na edição do evento; rotas da W5 pré-declaradas e construtores de teste compartilhados (`test/support/builders.rb`) | F02: participante autenticado. F03: `Event`, `Event.on_sale`, página pública do evento, formulário de edição |
| F05 | Rotas `GET /api/partner/events`, `POST /api/partner/events/{eventId}/purchases`, `GET /api/partner/tickets/{ticketId}`, autenticadas por `X-Api-Key`; script de rajada `bin/burst` | F03: `Event.on_sale`, `public_id`. F04: `Tickets::Purchase`, `Ticket`, `Event.with_seat_counts` |
| F06 | Operação `Tickets::CheckIn` e formulário de check-in na página de gestão | F03: página de gestão, `Event#cancelled?`. F04: `Ticket` (`code`, `status`, `checked_in_at`) |
| F07 | Operação `Events::Cancel` e ação de cancelar na página de gestão; transição dos ingressos para `refunded` e `cancelled` | F03: `Event`, página de gestão, bloqueio de edição por status. F04: `Ticket`, regra de que a resposta do gateway só altera ingresso `pending` |
| F08 | Consulta `Events::Dashboard` e bloco de painel na página de gestão | F03: página de gestão, `Event`. F04: `Ticket`, `seats_available` |
| F09 | Teste automatizado do fluxo do avaliador ponta a ponta; `bin/burst` consolidado (criado em F05); README final | F05, F06, F07, F08 integradas na `main` |

## 3. Grafo de dependências

```mermaid
graph LR
  F01 --> F02
  F02 --> F03
  F02 --> F04
  F03 --> F04
  F03 --> F05
  F04 --> F05
  F03 --> F06
  F04 --> F06
  F03 --> F07
  F04 --> F07
  F03 --> F08
  F04 --> F08
  F05 --> F09
  F06 --> F09
  F07 --> F09
  F08 --> F09
```

`A --> B` significa que B consome algo que A provê.

## 4. Waves

| Wave | Features | Modo |
|---|---|---|
| W1 | F01 | sequencial, na `main` |
| W2 | F02 | sequencial, na `main` |
| W3 | F03 | sequencial, na `main` |
| W4 | F04 | sequencial, na `main` |
| W5 | F05, F06, F07, F08 | **paralela**: uma branch e um worktree por feature, ao mesmo tempo, integradas por PRs |
| W6 | F09 | sequencial, na `main`, depois do último merge da W5 |

As quatro features da W5 dependem só de F03 e F04 e não dependem entre si. O que acontece quando elas se encontram (evento cancelado visto pela API, pelo check-in e pelo painel) é verificado em F09, na `main`.

Regras da W5:

- As quatro branches saem do mesmo commit da `main` e todas fazem o primeiro commit **antes** de qualquer uma fazer o último. Nenhum merge acontece antes de as quatro estarem aprovadas.
- A integração é por merge commit do PR, sem squash e sem rebase, para preservar as datas dos commits.
- Cada worktree sobe o próprio ambiente, com projeto Compose e porta próprios, definidos em um `.env` local ignorado pelo git: `COMPOSE_PROJECT_NAME=catraca-f05` e `WEB_PORT=3005` (F06 em 3006, F07 em 3007, F08 em 3008). O Docker Compose lê esse arquivo em todo comando; a `main` não tem `.env`.
- As branches não editam `config/routes.rb`, `test/test_helper.rb`, `test/support/builders.rb`, `docs/state.json` nem `docs/INDEX.md`. As rotas da W5 já vêm declaradas de F04; estado e índice são atualizados só na `main`, pelo orquestrador, depois do merge.

## 5. Critérios de aceite

Critérios `CA-Fxx-nn` são da própria feature. Critérios `CX-nn` atravessam features: comprovam que o que uma feature provê chega e funciona na que consome.

### F01 — Fundação e harness

- **CA-F01-01** Em um clone limpo, `./bin/up` deixa o produto respondendo em `http://localhost:3000`, com banco criado e seed carregada, sem nenhum outro passo.
- **CA-F01-02** `./bin/down` encerra tudo que a subida iniciou: nenhum container do projeto continua rodando e a porta 3000 deixa de responder.
- **CA-F01-03** Depois de derrubar, `./bin/up` sobe de novo sem erro, inclusive na seed.
- **CA-F01-04** `./bin/gates` roda lint, análise estática de segurança e testes automatizados e termina com código 0.
- **CA-F01-05** O `AGENTS.md` da raiz traz os comandos de subir, derrubar e gates, as regras do projeto e o mapa dos artefatos; o `CLAUDE.md` aponta para ele.
- **CA-F01-06** O produto sobe no modo padrão sem arquivo `.env` e sem nenhuma chave de pagamento.

### F02 — Contas e acesso

- **CA-F02-01** O visitante cria uma conta de participante com nome, e-mail e senha; e-mail repetido, e-mail mal formado e campos vazios são rejeitados com mensagem.
- **CA-F02-02** O participante entra com e-mail e senha, e sai; credencial errada é rejeitada sem revelar qual campo falhou.
- **CA-F02-03** A seed cria os organizadores A e B e um participante, e pode rodar de novo sem erro e sem duplicar contas.
- **CA-F02-04** Não existe cadastro de organizador pelo produto: toda conta criada pela interface é de participante, mesmo que a requisição envie outro papel.
- **CA-F02-05** (R13) Na área do organizador (`/organizer`), o visitante é levado ao login e o participante é barrado sem ver conteúdo; o organizador entra.
- **CX-01** (F01 → F02) Depois de `./bin/up` em ambiente limpo, as três credenciais da seed fazem login no produto; depois de `./bin/down` e `./bin/up`, continuam funcionando.

### F03 — Eventos e vitrine

- **CA-F03-01** (R01) O organizador cria evento com nome, data e hora de início, local, lotação e preço. Lotação menor que 1, preço menor ou igual a zero e data de início no passado são rejeitados, ao criar e ao editar.
- **CA-F03-02** (R02) Todo evento nasce rascunho e fica fora da vitrine; depois de publicado, aparece na vitrine com nome, data, local e preço.
- **CA-F03-03** (R04) Cada evento tem página de gestão com URL própria, onde o organizador edita e publica.
- **CA-F03-04** (R13) O organizador vê na lista só os próprios eventos; o endereço da página de gestão de evento de outro organizador responde 404 sem exibir nenhum dado do evento.
- **CA-F03-05** (R02) A página pública de um evento em rascunho responde 404.
- **CX-02** (F02 → F03) Com as contas da seed: o organizador cria e publica um evento; o participante e o visitante não acessam a lista nem a página de gestão desse evento (R13).

### F04 — Compra, vagas e gateway

- **CA-F04-01** (R06) O participante logado compra um ingresso na página do evento; a compra nasce `pending`, já ocupa vaga e a resposta chega sem esperar o gateway. O visitante que tenta comprar é levado ao login.
- **CA-F04-02** (R08) O gateway simulado segue a tabela do brief: final `0001` aprova e `0002` recusa entre 2 e 5 segundos; `0003` aprova e `0004` recusa entre 30 e 40 segundos; qualquer outro final recusa entre 2 e 5 segundos. Aprovado vira `confirmed`; recusado vira `declined`.
- **CA-F04-03** Número de cartão que não tenha exatamente 16 dígitos rejeita a compra antes de criar o ingresso.
- **CA-F04-04** (R05) Ingresso pendente e ingresso confirmado ocupam vaga; a recusa libera a vaga.
- **CA-F04-05** (R07) Sem vaga, a vitrine exibe **Ingressos esgotados** e nenhum ingresso é criado. Com compras simultâneas, as vagas ocupadas nunca passam da lotação.
- **CA-F04-06** (R09) Cada ingresso tem código único. "Meus ingressos" lista, só para o dono, o evento, o rótulo do status e o código de cada ingresso.
- **CA-F04-07** (R03) O ingresso guarda o preço vigente no momento da compra; mudar o preço do evento não altera ingressos já comprados.
- **CX-03** (F03 → F04) Evento em rascunho não aceita compra e evento publicado aceita (R02). Na edição do evento, reduzir a lotação abaixo das vagas ocupadas é rejeitado e aumentar é aceito (R03). A vitrine mostra as vagas disponíveis de R05.
- **CX-04** (F02 → F04) A compra fica vinculada ao participante logado: aparece em "Meus ingressos" dele e não aparece para outro participante. Uma conta nova, criada pela interface, consegue comprar.

### F05 — API de parceiros

- **CA-F05-01** Sem `X-Api-Key` ou com chave inválida, as três rotas respondem `401` com `{"error":"unauthorized"}`.
- **CA-F05-02** `GET /api/partner/events` responde `200` com a lista de eventos à venda, cada um com `id`, `name`, `startsAt`, `priceCents` e `availableSeats`.
- **CA-F05-03** `POST /api/partner/events/{eventId}/purchases` responde `202` com `ticketId`, `code` e `status: "pending"`. Os erros seguem a ordem: `422 invalid_request`, `404 event_not_available`, `409 sold_out`.
- **CA-F05-04** `GET /api/partner/tickets/{ticketId}` responde `200` com `ticketId`, `code`, `eventId`, `status` e `checkedIn`; ingresso inexistente responde `404` com `{"error":"ticket_not_found"}`.
- **CA-F05-05** (R07) Em duas rodadas, cada uma em um evento novo de lotação 5, 30 compras simultâneas pela API resultam em exatamente 5 respostas `202` e 25 respostas `409`.
- **CX-05** (F04 → F05) A compra pela API usa o mesmo fluxo da vitrine: ocupa vaga (R05), é confirmada ou recusada pelo gateway (R08) e não fica vinculada a conta de participante. Um ingresso comprado na vitrine é consultável pela API.
- **CX-06** (F03 → F05) Evento em rascunho fica fora da listagem da API e a compra nele responde `404`; depois de publicado, aparece com `priceCents` e `availableSeats` corretos (R02).

### F06 — Check-in

- **CA-F06-01** (R10) O check-in exibe a mensagem exata da primeira situação verdadeira, nesta ordem: **Ingresso inválido para este evento**, **Evento cancelado**, **Ingresso não confirmado**, **Ingresso já utilizado**, **Entrada liberada**.
- **CA-F06-02** A entrada liberada fica registrada no ingresso; dois check-ins simultâneos do mesmo código liberam a entrada uma única vez.
- **CA-F06-03** (R13) Só o organizador dono do evento faz check-in nele.
- **CX-07** (F04 → F06) Um ingresso comprado e confirmado pelo gateway resulta em **Entrada liberada**; um pendente ou recusado, em **Ingresso não confirmado**; o código de um ingresso de outro evento, em **Ingresso inválido para este evento**.
- **CX-08** (F03 → F06) Em um evento com `status` `cancelled`, o check-in de um código do evento resulta em **Evento cancelado**, e o formulário de check-in aparece na página de gestão do evento publicado.

### F07 — Cancelamento de evento

- **CA-F07-01** (R11) O organizador cancela um evento publicado. O cancelamento é irreversível: o evento não pode ser editado, republicado nem cancelado de novo. Evento em rascunho não pode ser cancelado.
- **CA-F07-02** (R11) Em até 10 segundos do cancelamento, os ingressos confirmados ficam `refunded` e os pendentes ficam `cancelled`; recusados continuam `declined`.
- **CA-F07-03** (R11) Resposta do gateway que chegue depois do cancelamento não muda o status de nenhum ingresso.
- **CA-F07-04** (R05) Em evento cancelado, as vagas disponíveis são zero e a vitrine não oferece compra.
- **CA-F07-05** (R13) Só o organizador dono do evento o cancela.
- **CX-09** (F04 → F07) Uma compra com cartão de resposta lenta, feita antes do cancelamento, fica `cancelled` e continua assim depois que o `GatewayResponseJob` dela executa.
- **CX-10** (F03 → F07) O evento cancelado sai da vitrine, a página pública dele deixa de oferecer compra e a página de gestão não permite editar nem publicar.

### F08 — Painel do evento

- **CA-F08-01** (R12) A página de gestão mostra Confirmados, Pendentes, Check-ins, Vagas disponíveis, Receita e Estornados, com as definições de R12.
- **CA-F08-02** (R12) A Receita soma o valor pago pelos ingressos confirmados; estornados, cancelados, recusados e pendentes não entram.
- **CA-F08-03** (R13) O painel só aparece para o organizador dono do evento.
- **CX-11** (F04 → F08) Depois de compras reais (uma confirmada, uma pendente e uma recusada), os números do painel batem com o estado dos ingressos, e a Receita usa o preço vigente em cada compra quando o preço muda entre elas (R03).
- **CX-12** (F03 → F08) O painel aparece na página de gestão do evento, e as Vagas disponíveis acompanham a lotação editada pelo organizador.

### F09 — Integração e fluxo do avaliador

- **CA-F09-01** Um teste automatizado percorre os passos 2 a 16 do Fluxo do avaliador e passa na `main` dentro de `./bin/gates`.
- **CA-F09-02** (R07) O script de rajada (`bin/burst`) repete o passo 15 em eventos novos, várias vezes, sempre com 5 respostas `202` e 25 `409`.
- **CA-F09-03** O README tem as seções Como rodar, Endereços, Credenciais, Mapa dos artefatos e Decisões.
- **CX-13** (F05 → F09, F07 → F09) O evento cancelado sai da listagem da API, a compra nele responde `404 event_not_available` e a consulta dos ingressos pela API mostra `refunded` e `cancelled` em até 10 segundos, inclusive depois da resposta tardia do gateway (R11).
- **CX-14** (F06 → F09, F07 → F09) Depois de um cancelamento feito pela página de gestão, o check-in de um código do evento resulta em **Evento cancelado** (R10, R11).
- **CX-15** (F08 → F09, F07 → F09) Depois do cancelamento, o painel mostra Confirmados 0, Pendentes 0, Vagas disponíveis 0, Receita R$ 0,00 e Estornados igual ao número de ingressos que estavam confirmados (R12).
- **CX-16** (F05 → F09) Compras feitas pela API contam na lotação, no painel, no check-in e no cancelamento exatamente como as da vitrine.
- **CX-17** (F06 → F09, F08 → F09) Um check-in liberado soma 1 em Check-ins do painel e mantém Confirmados (R12).

### 5.1 Dependência → critério cross-feature

| Dependência | Critério |
|---|---|
| F01 → F02 | CX-01 |
| F02 → F03 | CX-02 |
| F03 → F04 | CX-03 |
| F02 → F04 | CX-04 |
| F04 → F05 | CX-05 |
| F03 → F05 | CX-06 |
| F04 → F06 | CX-07 |
| F03 → F06 | CX-08 |
| F04 → F07 | CX-09 |
| F03 → F07 | CX-10 |
| F04 → F08 | CX-11 |
| F03 → F08 | CX-12 |
| F05 → F09 | CX-13, CX-16 |
| F06 → F09 | CX-14, CX-17 |
| F07 → F09 | CX-13, CX-14, CX-15 |
| F08 → F09 | CX-15, CX-17 |

### 5.2 Regra → critérios

| Regra | Critérios |
|---|---|
| R01 | CA-F03-01 |
| R02 | CA-F03-02, CA-F03-05, CX-03, CX-06 |
| R03 | CA-F04-07, CX-03, CX-11 |
| R04 | CA-F03-03 |
| R05 | CA-F04-04, CA-F07-04, CX-05 |
| R06 | CA-F04-01 |
| R07 | CA-F04-05, CA-F05-05, CA-F09-02 |
| R08 | CA-F04-02, CX-05 |
| R09 | CA-F04-06 |
| R10 | CA-F06-01, CX-14 |
| R11 | CA-F07-01, CA-F07-02, CA-F07-03, CX-13 |
| R12 | CA-F08-01, CA-F08-02, CX-15, CX-17 |
| R13 | CA-F02-05, CA-F03-04, CA-F06-03, CA-F07-05, CA-F08-03, CX-02 |

### 5.3 Onde cada critério cross-feature é coberto

Cada `CX` é mapeado no contrato da feature consumidora: CX-01 em F02; CX-02 em F03; CX-03 e CX-04 em F04; CX-05 e CX-06 em F05; CX-07 e CX-08 em F06; CX-09 e CX-10 em F07; CX-11 e CX-12 em F08; CX-13 a CX-17 em F09.

## 6. Fora de escopo

- Deploy e qualquer ambiente além do local.
- Gateway de pagamento real, e-mail e notificações.
- App mobile e qualidade visual.
- Cadastro de organizador pelo produto; recuperação de senha.
- Mais de um ingresso por compra, mapa de assentos, cancelamento ou transferência de ingresso pelo participante.
- Atualização em tempo real: recarregar a página basta.
- Tratamento de fuso horário além de um fuso fixo da aplicação.
- Gestão de chaves de parceiro pelo produto: existe uma única chave, vinda de configuração.
- Paginação, busca e filtros na vitrine e nas listagens.
