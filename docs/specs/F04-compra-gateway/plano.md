# F04 — Compra, vagas e gateway: plano

Cada etapa termina com os testes indicados passando. Detalhes em [spec.md](spec.md).

0. **Construtores de teste.** `test/support/builders.rb`, carregado pelo `test_helper`, com `create_organizer`, `create_participant`, `create_event(organizer: nil, status: "published", **attrs)` e `create_ticket(event:, status: "confirmed", **attrs)` (aceita `price_cents`, `checked_in_at`, `code`, `buyer_email`, `channel` e `user`); o login usa o `sign_in_as` do gerador de autenticação. `create_ticket` entra junto com o modelo, na etapa 1.
   *Verificar:* os testes de F02 e F03 continuam passando.

1. **Modelo `Ticket`.** Migração com as colunas da ARQUITETURA, índices únicos em `public_id` e `code`, índice em `(event_id, status)`, `CHECK` de `status` e de `channel`. `enum :status`. Associações em `Event` e `User`. Rótulos de status.
   *Verificar:* teste de modelo (validações, rótulos, unicidade no banco).

2. **Vagas.** `Event#seats_occupied`, `Event#seats_available` (zero se `cancelled`) e o escopo `Event.with_seat_counts`.
   *Verificar:* teste de modelo com ingressos em cada status; o escopo devolve os mesmos números com uma única consulta.

3. **Gateway simulado.** `PaymentGateway::Simulated.response_for` com a tabela e `GATEWAY_DELAY_SCALE`.
   *Verificar:* teste unitário por final de cartão, conferindo resultado e faixa do atraso com escala 1 e 0.

4. **Resposta do gateway.** `Ticket#apply_gateway_response!` (update condicional) e `GatewayResponseJob`.
   Job com `retry_on StandardError, attempts: 5` e linha de log por transição.
   *Verificar:* teste de job: pendente → confirmado/recusado; ingresso não pendente fica como está; id inexistente não levanta erro.

5. **`Tickets::Purchase`.** Validação na ordem da spec, bloqueio pessimista, geração de `public_id` e `code` com retry, cópia de `price_cents`, job enfileirado dentro da transação.
   *Verificar:* teste de operação cobrindo sucesso, os três erros e sua ordem, `buyer_email` e `card_number` que não são `String` (`123`, `["a@b.com"]`, `{}`, `true`) como `:invalid_request`, preço copiado, job agendado com o atraso certo, retry em colisão (stub do sorteio), e falha ao enfileirar (stub do `perform_later` levantando erro) desfazendo a compra: nenhum ingresso criado.

6. **Concorrência.** `purchase_concurrency_test.rb` com 30 threads em evento de lotação 5, três rodadas: checkout da conexão antes da barreira, `pool.size >= 31` afirmado e timeout explícito.
   *Verificar:* o teste passa 10 vezes seguidas (`for i in $(seq 10)`).

7. **Lotação mínima na edição.** Validação em `Event` e `with_lock` em `Organizer::EventsController#update`.
   *Verificar:* teste de integração: reduzir abaixo das ocupadas é rejeitado com mensagem; aumentar é aceito.

8. **Compra na vitrine.** Rota, `PurchasesController`, partial `events/_purchase` com o campo `purchase[card_number]`, vagas na vitrine via `with_seat_counts`, **Ingressos esgotados** na página do evento e no item da vitrine.
   *Verificar:* teste de integração: participante compra e é levado a "Meus ingressos"; visitante vai ao login; organizador é redirecionado com alerta; cartão inválido não cria ingresso; sem vaga aparece **Ingressos esgotados**; rascunho responde 404.

9. **"Meus ingressos".** Rota, `TicketsController#index`, link no layout.
   *Verificar:* teste de integração: lista evento, rótulo e código; não mostra ingresso de outro participante; visitante vai ao login.

10. **Configuração e preparação da W5.** `/card/i` em `filter_parameters`; rotas de F05, F06 e F07 pré-declaradas em `config/routes.rb`, com teste que inspeciona `Rails.application.routes.routes` (verbo, caminho com o nome do parâmetro e `controller#action`) de cada uma. Não usar `assert_routing` nem `assert_recognizes` para as rotas da W5: eles exigem o controller, que só nasce em F05, F06 e F07.
    *Verificar:* com `./bin/up`, compra com final `0001` fica confirmada em até 5 s; `docker compose logs web | grep 4000000000000001` não retorna nada; `bin/rails routes` lista `check_ins`, `cancellation` e as três rotas de `api/partner`.

11. **Gates e contrato.** `./bin/gates` verde; percorrer [contrato.md](contrato.md) com o produto no ar.
