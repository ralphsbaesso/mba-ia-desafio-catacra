# F05 — API de parceiros: spec

## Objetivo

Expor as três rotas de contrato fixo da API de parceiros, autenticadas por `X-Api-Key`, reutilizando o domínio de F03 e F04 sem duplicar regra.

## Regras cobertas

R02 (só evento à venda na listagem), R05, R06, R07, R08, além do contrato fixo do brief.

## Consome

- F03: `Event.on_sale`, `Event#public_id`, `name`, `starts_at`, `price_cents`.
- F04: `Tickets::Purchase.call(..., channel: "partner")`, `Ticket` (`public_id`, `code`, `status`, `checked_in?`), `Event.with_seat_counts` e `Event#seats_available`; rotas de `api/partner` já declaradas em `config/routes.rb`; construtores de `test/support/builders.rb`.

## Provê

- `GET /api/partner/events`
- `POST /api/partner/events/{eventId}/purchases`
- `GET /api/partner/tickets/{ticketId}`
- `bin/burst [rodadas]`, o script de rajada que F09 consolida.

## Decisões técnicas

### Controllers

- `Api::Partner::BaseController < ActionController::API`: sem sessão, sem cookies, sem CSRF. Não herda de `ApplicationController`. Declara `wrap_parameters false`.
- `config/initializers/partner_api_json.rb` remove o parser JSON do Rails: `ActionDispatch::Request.parameter_parsers = ActionDispatch::Request.parameter_parsers.except(:json)`. Nenhuma outra rota consome JSON. Sem isso, o Rails interpretaria o corpo ao montar o log da requisição, antes dos filtros, e um JSON malformado viraria `400` antes da autenticação.
- `before_action :authenticate_partner!` é o primeiro filtro e lê apenas o cabeçalho. Chave ausente, vazia ou diferente → `401 {"error":"unauthorized"}`. Comparação com `ActiveSupport::SecurityUtils.secure_compare` contra `ENV.fetch("PARTNER_API_KEY")`.
- A autenticação roda antes de qualquer leitura do corpo: requisição sem chave e com corpo inválido ou malformado responde `401`, não `422`.
- O corpo da compra é lido à mão, depois da autenticação: `JSON.parse(request.raw_post)`. O controller nunca usa `params`: os ids da rota vêm de `request.path_parameters` (`:event_id`, `:ticket_id`). Qualquer falha de leitura (JSON malformado, corpo vazio, valor que não é objeto) vira `invalid_request`; o tratamento não loga a mensagem da exceção nem o corpo.
- Toda resposta é `application/json`. Erros têm sempre a forma `{"error":"<código>"}`.

### Formato JSON

Chaves em camelCase, montadas à mão (sem gem de serialização).

Evento:

```json
{ "id": "evt_8f2k1m0qzx", "name": "Jazz no Porão", "startsAt": "2026-12-05T21:00:00-03:00", "priceCents": 10000, "availableSeats": 2 }
```

- `id` é `public_id`; `startsAt` é `starts_at.in_time_zone.iso8601` (ISO 8601 com offset do fuso da aplicação, sem milissegundos); `priceCents` e `availableSeats` são inteiros.
- Lista ordenada por `starts_at` crescente. Lista vazia responde `200 []`.
- `availableSeats` vem de `Event.on_sale.with_seat_counts` (F04), a definição única de R05; a API não tem consulta própria de vagas. Essa relation não compõe com `.count` nem `.pluck`: carregue (`.to_a`/`.map`) e use `.size`.

Compra (`202`): `{ "ticketId": "tkt_...", "code": "K7Q2M9XA", "status": "pending" }`

Ingresso (`200`): `{ "ticketId": "tkt_...", "code": "K7Q2M9XA", "eventId": "evt_...", "status": "confirmed", "checkedIn": false }`

- `status` é o valor em inglês do modelo; `checkedIn` é `checked_in_at.present?`.
- A consulta busca em todos os ingressos, de qualquer canal de venda.

### Compra e ordem dos erros

O controller lê `buyerEmail` e `cardNumber` do objeto JSON e chama `Tickets::Purchase.call(event_public_id: request.path_parameters[:event_id], buyer_email:, card_number:, channel: "partner")`. A ordem dos erros é a da operação (ver [F04](../F04-compra-gateway/spec.md)):

| Ordem | Situação | Resposta |
|---|---|---|
| 0 | chave ausente ou inválida | `401 unauthorized` |
| 1 | corpo inválido | `422 invalid_request` |
| 2 | evento inexistente, rascunho, cancelado ou id malformado (a operação carrega por `Event.on_sale.fetch_by_public_id!`; o `RecordNotFound` vira `:event_not_available`) | `404 event_not_available` |
| 3 | sem vaga | `409 sold_out` |

Corpo inválido inclui:

- JSON malformado (`JSON::ParserError` na leitura manual).
- Corpo vazio, corpo que não é objeto JSON, campo faltando ou nulo.
- `buyerEmail` mal formado ou que não seja **string** (`123`, `["a@b.com"]`, `{}`, `true`).
- `cardNumber` que não seja **string** de exatamente 16 dígitos (número JSON, array, objeto, booleano, com espaços ou com outro tamanho é inválido). A checagem de tipo é da operação (F04); nenhum desses casos gera `500`.

Um evento inexistente com corpo inválido responde `422` (corpo vem antes).

### Outros erros

- `GET /api/partner/tickets/{ticketId}` inexistente → `404 {"error":"ticket_not_found"}`. O ingresso é carregado só por `Ticket.fetch_by_public_id(request.path_parameters[:ticket_id])` (F04), que devolve `nil` sem consultar o banco para id malformado.
- Erro inesperado → `500 {"error":"internal_error"}`, sem stack trace.

### Concorrência

Nenhuma lógica nova: a garantia de R07 vem do bloqueio pessimista de `Tickets::Purchase`, e threads e pool de conexões já vêm dimensionados de F01. Esta feature só valida: 30 requisições simultâneas são atendidas sem nenhuma resposta `5xx` nem timeout, e os jobs do gateway confirmam os 5 ingressos em até 10 s.

## Arquivos principais

- `config/initializers/partner_api_json.rb`
- `app/controllers/api/partner/base_controller.rb`
- `app/controllers/api/partner/events_controller.rb`
- `app/controllers/api/partner/purchases_controller.rb`
- `app/controllers/api/partner/tickets_controller.rb`
- `test/integration/api/partner/*_test.rb`
- `bin/burst [rodadas]` (padrão 5; script de rajada em bash com `curl` e `docker compose exec`; cada rodada usa um evento novo de lotação 5; lê `WEB` e `PARTNER_API_KEY` do ambiente; F09 reutiliza)

A feature não edita `config/routes.rb`, `test/test_helper.rb` nem `test/support/builders.rb`; ajudantes de teste próprios ficam em `test/support/api_parceiros_helpers.rb`.

## Casos de borda

- Chave certa em cabeçalho com outra caixa (`x-api-key`): aceita (cabeçalhos HTTP não diferenciam caixa).
- `Content-Type` ausente ou diferente de JSON na compra: o corpo é lido como JSON do mesmo jeito; vale o conteúdo.
- O log da requisição não traz o número do cartão (filtro `/card/i` de F04, e o corpo não passa por `params`), inclusive quando o JSON é malformado e contém `cardNumber`.
- Campos extras no corpo são ignorados.
- Evento publicado, lotado: listado com `availableSeats: 0`.
- Compra da API nasce com `user_id` nulo e não aparece em "Meus ingressos" de ninguém, mesmo que o e-mail coincida com o de uma conta.

## Fora de escopo

Gestão de chaves, rate limit, paginação, versionamento da API, webhooks, rotas de cancelamento ou check-in pela API. O comportamento da API para evento cancelado por F07 é verificado em F09.
