# F04 — Compra, vagas e gateway: contrato

## Pré-requisitos

- Produto no ar com `./bin/up`, no modo padrão (`GATEWAY_DELAY_SCALE=1.0`). `WEB=${WEB:-http://localhost:${WEB_PORT:-3000}}`.
- Contas da seed (ver [ARQUITETURA](../ARQUITETURA.md)): organizador A e participante, senha `catraca123`.
- F01, F02 e F03 entregues.
- `RUN` abrevia `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner`.
- Evento de apoio: como organizador A, na interface, crie e publique **EV4** (lotação 2, R$ 100,00, data no mês seguinte). Guarde o id público:

```bash
EV=$(docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner 'puts Event.order(:created_at).last.public_id')
```

Os itens são executados em ordem; alguns dependem do estado deixado pelo anterior.

## Itens verificáveis

**I-F04-01 — Testes da feature.**
`./bin/test test/models/ticket_test.rb test/services test/jobs test/integration`
Esperado: 0 falhas, 0 erros.

**I-F04-02 — Concorrência no serviço, repetida.**
`for i in 1 2 3 4 5; do ./bin/test test/services/tickets/purchase_concurrency_test.rb || break; done`
Esperado: as 5 execuções passam; o teste dispara 30 compras simultâneas em evento de lotação 5 e afirma 5 sucessos, 25 `sold_out` e 5 vagas ocupadas.

**I-F04-03 — Visitante não compra; volta ao evento depois de entrar.**
Deslogado, abra `$WEB/events/$EV`: no lugar do formulário aparece **Entre ou crie uma conta para comprar**, com links de login e cadastro. Envie a compra pelo `curl -s -o /dev/null -w "%{http_code} %{redirect_url}\n" -X POST $WEB/events/$EV/purchases`. Depois, siga o link "Entrar" da página do evento e entre como participante da seed. Pela linha de comando, use o endereço do link como página do formulário: `web_post JAR "/session/new?return_to=%2Fevents%2F$EV" /session email_address=participante@catraca.test password=catraca123` (abrir `/session/new` sem `return_to` limpa o retorno guardado, de propósito).
Esperado: nenhum ingresso criado; pelo `curl`, resposta 302 para `/session/new` ou 422 por falta de token CSRF, nunca 2xx; depois do login pelo link, o participante volta para `$WEB/events/$EV`.

**I-F04-04 — Cartão inválido.**
Como participante da seed, em `$WEB/events/$EV`, compre com o cartão `123`.
Esperado: mensagem de cartão inválido; `$RUN 'puts Ticket.count'` não muda.

**I-F04-05 — Compra nasce pendente e confirma em até 5 s.**
Crie uma conta de participante nova pela interface e compre EV4 com `4000000000000001`.
Esperado: a resposta é imediata e leva a "Meus ingressos" (`$WEB/tickets`), que mostra o nome do evento, o status **pendente** e um código de 8 caracteres. Recarregando em até 5 segundos, o status é **confirmado**.

**I-F04-06 — "Meus ingressos" é só do dono.**
Entre como participante da seed e abra `$WEB/tickets`.
Esperado: o ingresso de I-F04-05 não aparece.

**I-F04-07 — Pendente ocupa vaga; cartão lento.**
Como participante da seed, compre EV4 com `4000000000000004`. Em seguida:
`$RUN "e = Event.find_by!(public_id: '$EV'); puts e.seats_occupied, e.seats_available, e.tickets.order(:created_at).last.status"`
Esperado, antes de 30 s da compra: `2`, `0`, `pending`.

**I-F04-08 — Ingressos esgotados.**
Antes de 30 s da compra de I-F04-07, recarregue `$WEB/events/$EV` como participante.
Esperado: o texto **Ingressos esgotados** aparece (no lugar do formulário ou como resposta à tentativa), e a vitrine `$WEB/` mostra **Ingressos esgotados** no item de EV4. Nenhum ingresso novo é criado.

**I-F04-09 — Recusa libera a vaga.**
Passados 45 s da compra de I-F04-07, repita o comando de I-F04-07.
Esperado: `1`, `1`, `declined`. "Meus ingressos" mostra o ingresso como **recusado**. A página do evento volta a oferecer a compra.

**I-F04-10 — Tabela do gateway.**
`$RUN '%w[0001 0002 0003 0004 0009].each { |f| r = PaymentGateway::Simulated.response_for("400000000000" + f); puts [f, r.approved, r.delay.round(1)].join(" ") }'`
Esperado: `0001 true` e `0002 false` com atraso entre 2 e 5; `0003 true` e `0004 false` com atraso entre 30 e 40; `0009 false` com atraso entre 2 e 5.

**I-F04-11 — Código único.**
`$RUN 'puts Ticket.count == Ticket.distinct.count(:code), Ticket.pluck(:code).all? { |c| c.match?(/\A[A-Z0-9]{8}\z/) }'`
e `docker compose exec -T -e RAILS_LOG_LEVEL=warn web bin/rails runner 'puts ActiveRecord::Base.connection.indexes(:tickets).select(&:unique).map(&:columns).inspect'` (deve listar `code` e `public_id`).
Esperado: `true`, `true`; existe índice único em `code` e em `public_id`.

**I-F04-12 — Preço vigente na compra.**
Como organizador A, edite EV4: preço R$ 150,00 e lotação 3. Como participante, compre com `4000000000000001`. Depois:
`$RUN "puts Event.find_by!(public_id: '$EV').tickets.order(:created_at).pluck(:price_cents, :status).inspect"`
Esperado: os ingressos anteriores continuam com `10000`; o novo tem `15000`.

**I-F04-13 — Lotação mínima na edição.**
Com 2 vagas ocupadas em EV4 (confirme com o comando de I-F04-07), como organizador A edite a lotação para 1; depois para 5.
Esperado: lotação 1 é rejeitada com mensagem e o valor não muda; lotação 5 é aceita.

**I-F04-14 — Rascunho não aceita compra.**
Como organizador A, crie **EV4R** sem publicar e pegue o id (`$RUN 'puts Event.order(:created_at).last.public_id'`). Como participante, abra `$WEB/events/<id>`.
Esperado: 404, sem formulário de compra. Depois de publicar EV4R, a mesma URL mostra o formulário e as vagas disponíveis.

**I-F04-15 — Cartão não vaza.**
`docker compose logs web | grep -c 4000000000000001`
Esperado: `0`.

**I-F04-16 — Organizador não compra.**
Como organizador A, abra `$WEB/events/$EV`; depois envie a compra direto (`web_post` com `purchase[card_number]=4000000000000001`, que lê o token CSRF da página).
Esperado: a página mostra **Somente participantes podem comprar ingressos** no lugar do formulário; o envio direto redireciona para a página do evento com o mesmo alerta; `$RUN 'puts Ticket.count'` não muda.

**I-F04-17 — Compra e job são atômicos.**
`./bin/test test/services/tickets/purchase_test.rb -n /enfileirar/`
Esperado: 0 falhas; o teste força erro no enfileiramento do job e afirma que nenhum ingresso foi criado.

**I-F04-18 — Preparação da wave paralela.**
`docker compose exec -T web bin/rails routes | grep -cE 'check_ins|cancellation|api/partner'` e `ls test/support/builders.rb` e `./bin/test test/routing/routes_test.rb`.
Esperado: pelo menos 5 rotas (check-in, cancelamento e as três da API); o arquivo existe; o teste de roteamento passa com `0 failures, 0 errors`, conferindo `event_public_id` nas rotas aninhadas do organizador e da página pública e `event_id`/`ticket_id` na API.

## Mapeamento

| Critério | Itens |
|---|---|
| CA-F04-01 | I-F04-03, I-F04-05, I-F04-16, I-F04-17 |
| CA-F04-02 | I-F04-05, I-F04-07, I-F04-09, I-F04-10 |
| CA-F04-03 | I-F04-04, I-F04-01, I-F04-15 |
| CA-F04-04 | I-F04-07, I-F04-09 |
| CA-F04-05 | I-F04-08, I-F04-02 |
| CA-F04-06 | I-F04-05, I-F04-06, I-F04-11 |
| CA-F04-07 | I-F04-12 |
| CX-03 | I-F04-13, I-F04-14, I-F04-08 |
| CX-04 | I-F04-05, I-F04-06 |
| Preparação da W5 (sem critério no PRD) | I-F04-18 |
