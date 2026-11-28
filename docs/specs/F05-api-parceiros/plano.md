# F05 — API de parceiros: plano

Feature da wave paralela: branch `feature/F05-api-parceiros`, em worktree próprio, integrada por PR. Detalhes em [spec.md](spec.md).

1. **Base e autenticação.** As rotas já existem (F04). Initializer que remove o parser JSON do Rails; `Api::Partner::BaseController` com `wrap_parameters false`, `authenticate_partner!` e o tratamento de erro inesperado.
   *Verificar:* teste de integração: as três rotas respondem `401 {"error":"unauthorized"}` sem cabeçalho, com cabeçalho vazio e com chave errada.

2. **Listagem de eventos.** `EventsController#index` com o JSON da spec, sobre `Event.on_sale.with_seat_counts`.
   *Verificar:* teste de integração: só publicados; campos e tipos exatos; `startsAt` com offset `-03:00`; `availableSeats` desconta pendentes e confirmados; lista vazia responde `[]`.

3. **Compra.** `PurchasesController#create` lendo o corpo com `JSON.parse(request.raw_post)` e o id da rota com `request.path_parameters[:event_id]`, chamando `Tickets::Purchase` com `channel: "partner"` e traduzindo o resultado em status HTTP.
   *Verificar:* teste de integração: `202` com `ticketId`, `code`, `status: "pending"`; ingresso com `user_id` nulo e job agendado.

4. **Erros da compra e ordem.** Corpo inválido em todas as variações da spec, JSON malformado, evento indisponível, sem vaga.
   *Verificar:* teste de integração por caso, mais os casos de precedência: corpo inválido + evento inexistente → `422`; evento em rascunho + lotado → `404`; sem chave + corpo inválido → `401`; sem chave + JSON malformado → `401`; com chave + JSON malformado → `422` em JSON (ambos com `Content-Type: application/json`); `buyerEmail` e `cardNumber` de tipo não-string (`123`, `["a@b.com"]`, `{}`, `true`) → `422`; JSON malformado contendo `cardNumber` não deixa o número no log capturado.

5. **Consulta de ingresso.** `TicketsController#show`.
   *Verificar:* teste de integração: ingresso da API e ingresso da vitrine; `checkedIn` falso e verdadeiro; inexistente → `404 ticket_not_found`.

6. **Rajada.** Script `bin/burst [rodadas]` (padrão 5): em cada rodada cria e publica um evento novo de lotação 5 via `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner`, dispara o comando do brief e falha se o resultado não for 5 × `202` e 25 × `409` ou se aparecer qualquer `5xx`.
   *Verificar:* com `./bin/up`, 5 rodadas em eventos novos de lotação 5, todas com `5 202` e `25 409`, nenhuma com `500`.

7. **Gates e contrato.** `./bin/gates` verde; percorrer [contrato.md](contrato.md) com o produto no ar; abrir o PR.
