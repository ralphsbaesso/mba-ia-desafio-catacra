# F05 — API de parceiros: contrato

## Pré-requisitos

- Produto no ar com `./bin/up`, no modo padrão (no worktree da wave paralela, antes de qualquer comando: criar o arquivo `.env` com as linhas `COMPOSE_PROJECT_NAME=catraca-f05` e `WEB_PORT=3005`, que o Docker Compose lê em `up`, `exec`, `run` e `build`, e fazer `export WEB=http://localhost:3005`). F01 a F04 entregues; o contrato não depende de F06, F07 nem F08.
- Variáveis:

```bash
WEB=${WEB:-http://localhost:${WEB_PORT:-3000}}
API=${API:-$WEB}
KEY=catraca-partner-key-dev
RUN="docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner"
# cria um evento do organizador A e imprime o id público: novo_evento <lotação> <status>
novo_evento() { $RUN "e = User.find_by!(email_address: 'organizador.a@catraca.test').events.create!(name: 'F05 ' + SecureRandom.hex(3), venue: 'Bar', starts_at: 30.days.from_now, capacity: $1, price_cents: 10000, status: '$2', published_at: ('$2' == 'published' ? Time.current : nil)); puts e.public_id"; }
compra() { curl -s -w "\n%{http_code}\n" -X POST "$API/api/partner/events/$1/purchases" -H "X-Api-Key: $KEY" -H "Content-Type: application/json" -d "$2"; }
```

## Itens verificáveis

**I-F05-01 — Testes da feature.**
`./bin/test test/integration/api`
Esperado: 0 falhas, 0 erros.

**I-F05-02 — 401 nas três rotas.**
Para cada rota (`GET /api/partner/events`, `POST /api/partner/events/evt_x/purchases`, `GET /api/partner/tickets/tkt_x`), sem cabeçalho e com `-H "X-Api-Key: errada"`:
`curl -s -w " %{http_code}\n" [-X POST] [-H "X-Api-Key: errada"] "$API/<rota>"`
Esperado, nas 6 chamadas: `{"error":"unauthorized"} 401`.

**I-F05-03 — Rascunho fora, publicado dentro.**
`R=$(novo_evento 2 draft)`; `curl -s -H "X-Api-Key: $KEY" $API/api/partner/events | grep -c "$R"` → `0`. `compra $R '{"buyerEmail":"a@example.com","cardNumber":"4000000000000001"}'` → `{"error":"event_not_available"}` e `404`.
Publique-o (`$RUN "Event.find_by!(public_id: '$R').update!(status: 'published', published_at: Time.current)"` ou pela interface) e liste de novo.
Esperado: o evento aparece como objeto com exatamente as chaves `id`, `name`, `startsAt`, `priceCents`, `availableSeats`; `id` igual a `$R`, `priceCents` `10000`, `availableSeats` `2`, `startsAt` no formato `AAAA-MM-DDTHH:MM:SS-03:00`.

**I-F05-04 — Compra responde 202.**
`E=$(novo_evento 2 published)`; `compra $E '{"buyerEmail":"ana@example.com","cardNumber":"4000000000000001"}'`
Esperado: status `202`; corpo com exatamente `ticketId` (string iniciada por `tkt_`), `code` (8 caracteres) e `"status":"pending"`. Guarde `T1` = `ticketId`. A resposta chega em menos de 1 s.

**I-F05-05 — Consulta de ingresso e confirmação.**
`curl -s -H "X-Api-Key: $KEY" $API/api/partner/tickets/$T1`, logo após a compra e de novo 5 s depois.
Esperado: `200` com exatamente `ticketId`, `code`, `eventId` (igual a `$E`), `status` e `checkedIn`; `status` passa de `pending` a `confirmed` em até 5 s; `checkedIn` é `false`.

**I-F05-06 — Ocupa vaga; recusa libera; sold_out.**
`compra $E '{"buyerEmail":"b@example.com","cardNumber":"4000000000000004"}'` (guarde `T2`). Antes de 30 s: a listagem mostra `$E` com `availableSeats` `0`, e `compra $E '{"buyerEmail":"c@example.com","cardNumber":"4000000000000001"}'` responde `{"error":"sold_out"}` e `409`.
Passados 45 s: `T2` está `declined` e a listagem mostra `availableSeats` `1`.

**I-F05-07 — Corpo inválido responde 422.**
Com `$E`, cada corpo abaixo responde `{"error":"invalid_request"}` e `422`:
`{"buyerEmail":"ana@example.com","cardNumber":"123"}`, `{"buyerEmail":"ana@example.com"}`, `{"cardNumber":"4000000000000001"}`, `{"buyerEmail":"sem-arroba","cardNumber":"4000000000000001"}`, `{"buyerEmail":"ana@example.com","cardNumber":4000000000000001}`, `{"buyerEmail":123,"cardNumber":"4000000000000001"}`, `{"buyerEmail":["a@b.com"],"cardNumber":"4000000000000001"}`, `{"buyerEmail":{},"cardNumber":"4000000000000001"}`, `{"buyerEmail":"ana@example.com","cardNumber":true}`, `{isto nao e json`, `{"buyerEmail":"ana@example.com","cardNumber":"4000000000000009"` (truncado), `[1,2]` e corpo vazio. Nenhum responde `400` nem `500`.
Esperado adicional: `$RUN "puts Event.find_by!(public_id: '$E').tickets.count"` não muda, e `docker compose logs web | grep -c 4000000000000009` dá `0` (o corpo malformado não vai para o log).

**I-F05-08 — Ordem dos erros.**
- `compra evt_naoexiste '{"buyerEmail":"x","cardNumber":"1"}'` → `422 invalid_request` (corpo antes do evento).
- `compra evt_naoexiste '{"buyerEmail":"ana@example.com","cardNumber":"4000000000000001"}'` → `404 event_not_available`.
- `L=$(novo_evento 1 draft)`, criando nele um ingresso pendente via `$RUN "Event.find_by!(public_id: '$L').tickets.create!(buyer_email: 'z@example.com', channel: 'partner', price_cents: 10000, card_last4: '0003', public_id: 'tkt_' + SecureRandom.alphanumeric(10).downcase, code: SecureRandom.alphanumeric(8).upcase)"`; compra válida em `$L` → `404` (evento antes da vaga).
- A mesma compra inválida do primeiro caso, sem `X-Api-Key` → `401`.
- Corpo `{isto nao e json`, sem `X-Api-Key` → `401` (a chave vem antes da leitura do corpo).

**I-F05-09 — Ingresso inexistente.**
`curl -s -w " %{http_code}\n" -H "X-Api-Key: $KEY" $API/api/partner/tickets/tkt_naoexiste`
Esperado: `{"error":"ticket_not_found"} 404`.

**I-F05-10 — Rajada: 5 × 202 e 25 × 409, duas rodadas.**
Para cada rodada, `E4=$(novo_evento 5 published)` e:

```bash
seq 30 | xargs -P 30 -I{} curl -s -o /dev/null -w "%{http_code}\n" \
  -X POST "$API/api/partner/events/$E4/purchases" \
  -H "X-Api-Key: $KEY" -H "Content-Type: application/json" \
  -d '{"buyerEmail":"carga{}@example.com","cardNumber":"4000000000000001"}' | sort | uniq -c
```

Esperado, nas duas rodadas: exatamente `5 202` e `25 409`, nenhuma outra linha (nenhum `5xx`). Depois de 10 s: `$RUN "e = Event.find_by!(public_id: '$E4'); puts e.tickets.where(status: 'confirmed').count, e.seats_available"` → `5` e `0`.

**I-F05-11 — Ingresso da vitrine é consultável; compra da API não tem dono.**
Como participante da seed, compre `$E` (ou outro evento com vaga) na vitrine com `4000000000000001`. `TV=$($RUN "puts Ticket.where(channel: 'storefront').order(:created_at).last.public_id")`; `curl -s -H "X-Api-Key: $KEY" $API/api/partner/tickets/$TV`.
Esperado: `200` com os dados do ingresso da vitrine. `$RUN "puts Ticket.find_by!(public_id: '$T1').user_id.inspect, Ticket.find_by!(public_id: '$T1').channel"` → `nil` e `partner`; `T1` não aparece em `$WEB/tickets` de nenhum participante.

**I-F05-12 — Script de rajada.**
`./bin/burst; echo "exit=$?"`
Esperado: cinco rodadas, cada uma em evento novo, todas com `5 202` e `25 409`; `exit=0`.

**I-F05-13 — Cartão não vaza no log.**
Depois de I-F05-04, I-F05-10 e I-F05-12: `docker compose logs web | grep -c 4000000000000001`
Esperado: `0`.

## Mapeamento

| Critério | Itens |
|---|---|
| CA-F05-01 | I-F05-01, I-F05-02, I-F05-08 |
| CA-F05-02 | I-F05-03 |
| CA-F05-03 | I-F05-04, I-F05-06, I-F05-07, I-F05-08, I-F05-13 |
| CA-F05-04 | I-F05-05, I-F05-09 |
| CA-F05-05 | I-F05-10, I-F05-12 |
| CX-05 | I-F05-05, I-F05-06, I-F05-11 |
| CX-06 | I-F05-03 |
